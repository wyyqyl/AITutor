import 'dart:async';
import 'dart:typed_data';

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/materials/data/models/material_contract.dart';
import 'package:ai_tutor/features/materials/data/repositories/material_repository.dart';
import 'package:ai_tutor/features/materials/data/services/material_file_picker.dart';
import 'package:ai_tutor/features/tutor/data/models/tutor_contract.dart';
import 'package:ai_tutor/features/tutor/data/repositories/tutor_repository.dart';

part 'tutor_chat_view_model.freezed.dart';
part 'tutor_chat_view_model.g.dart';

@riverpod
Future<List<TutorHistoryEntry>> tutorHistory(
  Ref ref,
  IdentitySession session,
  String child,
) => session.request(
  ref.watch(tutorRepositoryProvider.future),
  (repo) => repo.tutorHistory(child),
);

enum TutorPick { camera, photo, file }

@Freezed(toStringOverride: false)
abstract class TutorDraftFile with _$TutorDraftFile {
  const factory TutorDraftFile({
    required MaterialFile local,
    SchoolMaterial? uploaded,
    SchoolReview? review,
    Object? error,
  }) = _TutorDraftFile;
}

@Freezed(toStringOverride: false)
abstract class TutorDraft with _$TutorDraft {
  const factory TutorDraft({
    @Default('') String text,
    String? subject,
    @Default([]) List<TutorDraftFile> files,
    HomeworkState? capture,
    LessonFeedback? notice,
    Object? error,
  }) = _TutorDraft;
}

@Freezed(toStringOverride: false)
abstract class TutorChatState with _$TutorChatState {
  const TutorChatState._();
  const factory TutorChatState({
    @Default({}) Map<String?, TutorDraft> drafts,
    @Default([]) List<TutorConversationSummary> history,
    TutorConversation? conversation,
    String? selected,
    String? pendingText,
    @Default(true) bool restoring,
    @Default(false) bool busy,
    @Default(false) bool refreshing,
    @Default(false) bool historyLoading,
    @Default(false) bool hasMore,
    @Default(true) bool historyPanel,
    Object? historyError,
    Object? loadError,
  }) = _TutorChatState;

  TutorDraft get draft => drafts[selected] ?? const TutorDraft();

  bool get examBlocked =>
      loadError is IdentityFailure &&
      (loadError as IdentityFailure).code == 'EXAM_TUTOR_UNAVAILABLE';
}

@Riverpod(keepAlive: true)
class TutorChatViewModel extends _$TutorChatViewModel {
  static const _maxFiles = 4;
  static const _totalBytes = 25 * 1024 * 1024;
  final _retry = <String?, Future<void> Function()>{};
  Timer? _timer;
  DateTime _lastInput = DateTime.now();
  bool _visible = false;
  bool _recheck = false;
  HomeworkState? _otherFocus;
  TutorConversationSummary? _cursor;

  @override
  TutorChatState build(IdentitySession session, String child) {
    final actor = session.actor;
    void onIdentity() {
      if (session.actor != actor) ref.invalidateSelf();
    }

    session.addListener(onIdentity);
    ref.onDispose(() {
      session.removeListener(onIdentity);
      _timer?.cancel();
      _retry.clear();
    });
    if (actor?.childId == child && actor?.isParent == false) {
      unawaited(
        Future<void>.microtask(() async {
          if (ref.mounted) await _restore();
        }),
      );
    }
    return const TutorChatState();
  }

  Future<T> _tutor<T>(Future<T> Function(TutorRepository) work) async {
    try {
      return await session.request(
        ref.read(tutorRepositoryProvider.future),
        work,
      );
    } on IdentityFailure catch (error) {
      if (ref.mounted && error.code == 'EXAM_TUTOR_UNAVAILABLE') {
        _retry.clear();
        state = TutorChatState(restoring: false, loadError: error);
      }
      rethrow;
    }
  }

  Future<T> _material<T>(Future<T> Function(MaterialRepository) work) =>
      session.request(ref.read(materialRepositoryProvider.future), work);

  void showHistory(bool show) => state = state.copyWith(historyPanel: show);

  void setVisible(bool visible) {
    if (!ref.mounted) return;
    _visible = visible;
    _timer?.cancel();
    if (visible) {
      interact();
      if (_recheck) {
        _recheck = false;
        Future<void>.microtask(() async {
          if (ref.mounted && _visible) await reload();
        });
      }
      _timer = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
    } else {
      _recheck = true;
      // Recheck exam access before redisplaying a retained conversation.
      Future<void>.microtask(() {
        if (ref.mounted && !_visible) {
          state = state.copyWith(restoring: true, history: const []);
        }
      });
    }
  }

  void interact() => _lastInput = DateTime.now();

  void _saveDraft(TutorDraft draft) =>
      state = state.copyWith(drafts: {...state.drafts, state.selected: draft});

  void edit(String text) {
    interact();
    _retry.remove(state.selected);
    _saveDraft(state.draft.copyWith(text: text, error: null));
  }

  void chooseSubject(String subject) {
    if (state.draft.capture?.id != null) return;
    _retry.remove(state.selected);
    _saveDraft(state.draft.copyWith(subject: subject, error: null));
  }

  void removeFile(TutorDraftFile file) {
    _retry.remove(state.selected);
    _saveDraft(
      state.draft.copyWith(
        files: state.draft.files
            .where((value) => !identical(value, file))
            .toList(),
        error: null,
      ),
    );
  }

  Future<void> _restore() async {
    try {
      final active = await _tutor((r) => r.activeTutorLesson(child));
      if (!ref.mounted) return;
      if (state.selected case final id?) {
        await _load(id);
      } else if (active?.mode == 'homework' && active?.focus.id != null) {
        try {
          await _load(active!.focus.id!);
        } on IdentityFailure catch (error) {
          if (error.code != 'NOT_FOUND') rethrow;
        }
      } else {
        _otherFocus = active?.focus;
      }
    } catch (error) {
      if (ref.mounted) state = state.copyWith(loadError: error);
    } finally {
      if (ref.mounted) state = state.copyWith(restoring: false);
    }
    if (ref.mounted && state.loadError == null) await loadHistory();
  }

  Future<void> reload() async {
    state = state.copyWith(restoring: true, loadError: null);
    await _restore();
  }

  Future<void> loadHistory({bool more = false}) async {
    if (state.historyLoading || state.examBlocked) return;
    state = state.copyWith(historyLoading: true, historyError: null);
    try {
      final page = await _tutor(
        (r) => r.conversations(child, before: more ? _cursor : null),
      );
      if (!ref.mounted || state.examBlocked) return;
      _cursor = page.lastOrNull;
      final history = {
        if (more)
          for (final row in state.history) row.id: row,
        for (final row in page) row.id: row,
      };
      state = state.copyWith(
        history: history.values.toList(),
        hasMore: page.length == tutorConversationPageSize,
      );
    } catch (error) {
      if (ref.mounted) state = state.copyWith(historyError: error);
    } finally {
      if (ref.mounted) state = state.copyWith(historyLoading: false);
    }
  }

  Future<void> _load(String id) async {
    final chat = await _tutor((r) => r.conversation(child, id));
    if (!ref.mounted) return;
    state = state.copyWith(conversation: chat, selected: id, loadError: null);
  }

  Future<void> select(String? id) async {
    if (id == state.selected || state.examBlocked) return;
    await _run(() async {
      final lesson = state.conversation?.lesson;
      if (lesson?.status == 'pending' && lesson!.focus.active) {
        _otherFocus = lesson.focus;
      } else if (state.conversation != null || state.draft.capture != null) {
        await park();
      }
      if (!ref.mounted) return;
      if (id case final existing?) {
        await _load(existing);
      } else {
        state = state.copyWith(
          conversation: null,
          selected: null,
          loadError: null,
        );
      }
    });
  }

  Future<void> resetDraft() => _run(() async {
    if (state.draft.capture case final capture? when capture.id != null) {
      await _tutor((r) => r.homeworkCommand(child, capture, 'finish'));
    }
    if (ref.mounted) _saveDraft(const TutorDraft());
  });

  Future<void> park() async {
    final focus =
        state.conversation?.lesson.focus ?? state.draft.capture ?? _otherFocus;
    if (focus?.active != true) return;
    final paused = await _tutor(
      (r) => r.homeworkCommand(child, focus!, 'pause'),
    );
    if (!ref.mounted) return;
    if (state.conversation case final chat?) {
      state = state.copyWith(
        conversation: chat.copyWith(
          lesson: chat.lesson.copyWith(focus: paused),
        ),
      );
    } else if (state.draft.capture != null) {
      _saveDraft(state.draft.copyWith(capture: paused));
    } else {
      _otherFocus = null;
    }
  }

  Future<void> pick(TutorPick action) => _run(() async {
    final picker = ref.read(materialFilePickerProvider);
    final files = state.draft.files;
    final bytes =
        _totalBytes -
        files.fold<int>(0, (total, item) => total + item.local.bytes.length);
    final count = _maxFiles - files.length;
    if (count <= 0) throw const IdentityFailure('UPLOAD_LIMIT');
    final List<MaterialFile> selected;
    if (action == TutorPick.camera) {
      final MaterialFile? photo;
      try {
        photo = await picker.captureExerciseSource(limit: bytes);
      } on IdentityFailure {
        rethrow;
      } catch (_) {
        throw const IdentityFailure('TUTOR_CAMERA_UNAVAILABLE');
      }
      selected = [?photo];
    } else {
      selected = await picker.chooseTutorSources(
        count,
        bytes,
        photos: action == TutorPick.photo,
      );
    }
    if (!ref.mounted || selected.isEmpty) return;
    // A different worksheet needs a new, separately authorized learning objective.
    if (state.selected != null) {
      await park();
      if (!ref.mounted) return;
      state = state.copyWith(conversation: null, selected: null);
      final draft = state.draft;
      final pending = draft.files.length + selected.length;
      final total = [
        ...draft.files.map((f) => f.local),
        ...selected,
      ].fold(0, (sum, file) => sum + file.bytes.length);
      if (pending > _maxFiles || total > _totalBytes) {
        throw const IdentityFailure('UPLOAD_LIMIT');
      }
    }
    final draft = state.draft;
    _saveDraft(
      draft.copyWith(
        files: [
          ...draft.files,
          for (final file in selected) TutorDraftFile(local: file),
        ],
      ),
    );
  });

  String _subject(String text, String language) {
    final value = text.toLowerCase();
    if (RegExp(
      r'數學|分數|加法|減法|加減|[0-9]\s*[+＋−×÷/=-]|\b(math|fraction|add|solve|multiply)\b',
    ).hasMatch(value)) {
      return 'math';
    }
    if (RegExp(r'\b(english|grammar|verb|tense|plural|spelling)\b|英文|英語')
        .hasMatch(value)) {
      return 'english';
    }
    if (RegExp(
      r'\b(science|evaporation|water cycle|plants|solid|liquid)\b|常識|蒸發|科學',
    ).hasMatch(value)) {
      return 'science';
    }
    if (RegExp(r'[\u3400-\u9fff]').hasMatch(value)) return 'chinese';
    return value.isNotEmpty && language == 'zh-HK' ? 'chinese' : 'other';
  }

  Future<void> send(String language) {
    final draft = state.draft;
    final text = draft.text.trim();
    if (text.isEmpty && draft.files.isEmpty) return Future.value();
    if (state.selected != null) return turnText(text);
    return _run(() async {
      if (_otherFocus case final other? when other.active) {
        final previous = await _tutor((r) => r.tutorLesson(child, other.id!));
        if (!ref.mounted) return;
        if (previous.status == 'pending') {
          throw const IdentityFailure('TUTOR_REPLY_PENDING');
        }
        _otherFocus = previous.focus;
        if (_otherFocus!.active) await park();
      }
      if (!ref.mounted) return;
      if (draft.files.isNotEmpty) {
        await _upload(language);
      } else {
        state = state.copyWith(pendingText: text);
        final lesson = await _tutor(
          (r) => r.startTutorLesson(
            child,
            mode: 'homework',
            subject: _subject(text, language),
            language: language,
            question: text,
          ),
        );
        if (ref.mounted) await _accept(lesson);
      }
    }, retryable: true);
  }

  String worksheetSubject(String language) =>
      state.draft.subject ?? _subject(state.draft.text.trim(), language);

  Future<void> _upload(String language) async {
    final draft = state.draft;
    final subject = worksheetSubject(language);
    var focus = draft.capture;
    if (focus?.id == null) {
      focus = await _tutor(
        (r) => r.startHomework(child, subject, 'understand'),
      );
    }
    if (focus != null && focus.id != null && !_live(focus)) {
      final previous = focus;
      focus = await _tutor((r) => r.homeworkCommand(child, previous, 'resume'));
    }
    if (!ref.mounted) return;
    _saveDraft(state.draft.copyWith(capture: focus, subject: subject));
    if (focus?.active != true) return;
    final id = focus!.id!;
    for (final (index, item) in state.draft.files.indexed) {
      if (item.uploaded != null) continue;
      try {
        final uploaded = await _material(
          (r) => r.submitCapture(
            child,
            id,
            'photo',
            item.local.bytes,
            mime: item.local.mime,
            name: item.local.name,
          ),
        );
        if (!ref.mounted) return;
        _updateFile(index, item.copyWith(uploaded: uploaded, error: null));
      } catch (error) {
        if (ref.mounted) _updateFile(index, item.copyWith(error: error));
        rethrow;
      }
    }
    await _readUploads(id);
  }

  void _updateFile(int index, TutorDraftFile file) {
    final draft = state.draft;
    final files = [...draft.files]..[index] = file;
    _saveDraft(draft.copyWith(files: files));
  }

  Future<void> _readUploads(String id) async {
    for (final (index, item) in state.draft.files.indexed) {
      if (item.uploaded == null || item.review != null) continue;
      final review = await _material(
        (r) => r.readCapture(child, id, item.uploaded!.id),
      );
      if (!ref.mounted) return;
      if (!review.material.active) {
        _updateFile(
          index,
          item.copyWith(
            uploaded: review.material,
            review: review.material.state == 'review' ? review : null,
            error: review.material.state == 'review'
                ? null
                : const IdentityFailure('UNSUPPORTED_FILE'),
          ),
        );
      }
    }
  }

  Future<void> confirmFile(
    String language,
    SchoolReview review,
    int page,
    String question,
  ) => _run(() async {
    if (state.draft.capture case final capture? when !_live(capture)) {
      await _upload(language);
      if (!ref.mounted || state.draft.capture?.active != true) return;
    }
    final draft = state.draft;
    final id = draft.capture!.id!;
    final index = draft.files.indexWhere(
      (f) => f.uploaded?.id == review.material.id,
    );
    if (index < 0) return;
    final file = draft.files[index];
    final current = file.review!;
    if (current.material.confirmed == null ||
        !current.pages.any((p) => p.number == page && p.text == question)) {
      final confirmed = await _material(
        (r) => r.confirmCapture(child, id, current, question, page: page),
      );
      if (!ref.mounted) return;
      _updateFile(
        index,
        file.copyWith(
          uploaded: confirmed,
          review: current.copyWith(
            material: confirmed,
            pages: [
              for (final p in current.pages)
                p.copyWith(text: p.number == page ? question : ''),
            ],
          ),
        ),
      );
    }
    if (!ref.mounted) return;
    state = state.copyWith(pendingText: question);
    final lesson = await _tutor(
      (r) => r.startTutorLesson(
        child,
        mode: 'homework',
        subject: draft.subject!,
        language: language,
        session: id,
        capture: review.material.id,
      ),
    );
    if (ref.mounted) await _accept(lesson);
  }, retryable: true);

  Future<void> _accept(TutorLesson lesson) async {
    if (lesson.version == null || lesson.focus.id == null) {
      _saveDraft(
        state.draft.copyWith(notice: lesson.feedback, capture: lesson.focus),
      );
      return;
    }
    final drafts = {...state.drafts}..remove(state.selected);
    state = state.copyWith(drafts: drafts, selected: lesson.focus.id);
    try {
      await _load(lesson.focus.id!);
    } catch (error) {
      if (ref.mounted) state = state.copyWith(loadError: error);
    }
    if (ref.mounted) unawaited(loadHistory());
  }

  Future<void> turnText(String text) {
    final lesson = state.conversation?.lesson;
    if (lesson == null || text.isEmpty) return Future.value();
    final choice = lesson.question?.choices
        .where((c) => c.label == text)
        .firstOrNull;
    final answer =
        lesson.controls.contains('answer') &&
        (lesson.stage == 'transfer' ||
            choice != null ||
            (['number', 'fraction'].contains(lesson.question?.format.name) &&
                RegExp(r'^[\s+−\-0-9.,/]+$').hasMatch(text)));
    return turn(
      answer ? 'answer' : 'ask',
      value: choice?.id ?? text,
      shown: text,
    );
  }

  Future<void> turn(String command, {String? value, String? shown}) => _run(
    () async {
      final chat = state.conversation!;
      final lesson = chat.lesson;
      if (!lesson.controls.contains(command)) return;
      state = state.copyWith(pendingText: shown);
      final updated = await _tutor(
        (r) => r.tutorTurn(child, lesson, command, value),
      );
      if (!ref.mounted) return;
      final accepted = (updated.version ?? 0) > (lesson.version ?? 0);
      if (shown != null && accepted) _saveDraft(state.draft.copyWith(text: ''));
      if (accepted) {
        // Keep the receipt even if fetching the transcript fails after acceptance.
        state = state.copyWith(conversation: chat.copyWith(lesson: updated));
        try {
          await _load(chat.summary.id);
        } catch (error) {
          if (ref.mounted) state = state.copyWith(loadError: error);
        }
        if (ref.mounted) unawaited(loadHistory());
      } else {
        state = state.copyWith(conversation: chat.copyWith(lesson: updated));
        if (updated.feedback case final notice?) {
          _saveDraft(state.draft.copyWith(notice: notice));
        }
      }
    },
    retryable: true,
  );

  Future<void> recover() => _run(() async {
    final id = state.selected!;
    await _tutor((r) => r.recoverTutorTurn(child, id));
    if (ref.mounted) await _load(id);
    if (ref.mounted) unawaited(loadHistory());
  }, retryable: true);

  Future<void> refreshConversation({bool background = false}) => _run(() async {
    if (state.selected case final id?) await _load(id);
  }, background: background);

  Future<void> focusCommand(String action, {bool background = false}) =>
      _run(() async {
        final chat = state.conversation!;
        final focus = chat.lesson.focus;
        final updated = await _tutor(
          (r) => r.homeworkCommand(child, focus, action),
        );
        if (!ref.mounted) return;
        state = state.copyWith(
          conversation: chat.copyWith(
            lesson: chat.lesson.copyWith(focus: updated),
          ),
        );
        if (updated.active || action != 'resume') await _load(chat.summary.id);
      }, background: background);

  Future<Uint8List> preview(String sessionId, String id, int page) =>
      _material((r) => r.homeworkPreview(child, sessionId, id, page: page));

  Future<void> retry() async {
    if (_retry[state.selected] case final action?) {
      await _run(action, retryable: true);
    }
  }

  bool get canRetry => _retry.containsKey(state.selected);

  Future<void> _run(
    Future<void> Function() action, {
    bool retryable = false,
    bool background = false,
  }) async {
    if (state.busy || state.restoring) return;
    final key = state.selected;
    if (!background) {
      interact();
      _retry.remove(key);
      _saveDraft(state.draft.copyWith(error: null, notice: null));
    }
    state = state.copyWith(busy: true, refreshing: background);
    try {
      await action();
    } catch (error) {
      if (ref.mounted && !state.examBlocked) {
        if (retryable && key == state.selected) _retry[key] = action;
        _saveDraft(state.draft.copyWith(error: error));
      }
    } finally {
      if (ref.mounted) {
        state = state.copyWith(
          busy: false,
          refreshing: false,
          pendingText: null,
        );
      }
    }
  }

  bool _live(HomeworkState focus) =>
      focus.active && DateTime.parse(focus.leaseUntil!).isAfter(DateTime.now());

  Future<void> _tick() async {
    if (!_visible ||
        !ref.mounted ||
        state.busy ||
        state.restoring ||
        state.draft.error != null) {
      return;
    }
    final lesson = state.conversation?.lesson;
    final focus = lesson?.focus ?? state.draft.capture;
    if (focus == null || !focus.active) return;
    if (lesson != null && (lesson.status == 'pending' || !_live(focus))) {
      await refreshConversation(background: true);
      return;
    }
    final idle = DateTime.now().difference(_lastInput).inSeconds >= 60;
    final lease = DateTime.parse(focus.leaseUntil!).difference(DateTime.now());
    if (lease.inSeconds <= 12) {
      if (lesson != null) {
        await focusCommand(idle ? 'pause' : 'heartbeat', background: true);
      } else {
        await _run(() async {
          final updated = await _tutor(
            (r) =>
                r.homeworkCommand(child, focus, idle ? 'pause' : 'heartbeat'),
          );
          if (ref.mounted) _saveDraft(state.draft.copyWith(capture: updated));
        }, background: true);
      }
    } else if (lesson == null &&
        state.draft.files.any((f) => f.uploaded?.active == true)) {
      // Poll only work the child explicitly submitted.
      await _run(() => _readUploads(focus.id!), background: true);
    }
  }
}
