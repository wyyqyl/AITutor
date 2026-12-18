import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/tutor/presentation/view_models/tutor_chat_view_model.dart';

import 'tutor_chat_files.dart';
import 'tutor_chat_history.dart';
import 'tutor_chat_messages.dart';

class TutorChatPage extends HookConsumerWidget {
  const TutorChatPage({super.key, required this.session, required this.child});
  final IdentitySession session;
  final String child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = tutorChatViewModelProvider(session, child);
    final view = ref.watch(provider);
    final model = ref.read(provider.notifier);
    final input = useTextEditingController(text: view.draft.text);
    final focus = useFocusNode();
    final scroll = useScrollController();
    final opened = useRef(<String>{});
    final jump = useState(false);
    final chat = view.conversation;
    final c = context.copy;
    final language = c.localeName.startsWith('zh') ? 'zh-HK' : 'en';
    useEffect(() {
      model.setVisible(true);
      return () => model.setVisible(false);
    }, [model]);
    void end({bool animate = true}) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || !scroll.hasClients) return;
        final target = scroll.position.maxScrollExtent;
        if (animate && !MediaQuery.disableAnimationsOf(context)) {
          unawaited(
            scroll.animateTo(
              target,
              duration: const Duration(milliseconds: 170),
              curve: Curves.easeOut,
            ),
          );
        } else {
          scroll.jumpTo(target);
        }
        jump.value = false;
      });
    }

    ref.listen(provider.select((value) => value.draft.text), (_, text) {
      if (input.text != text) {
        input.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
    });
    ref.listen(
      provider.select(
        (value) => (
          value.selected,
          value.conversation?.turns.lastOrNull,
          value.pendingText,
        ),
      ),
      (previous, next) {
        final changedChat = previous?.$1 != next.$1;
        if (changedChat) {
          final id = next.$1;
          if (id != null && opened.value.add(id)) end(animate: false);
          return;
        }
        final newMessage =
            next.$2 != previous?.$2 ||
            (next.$3 != null && next.$3 != previous?.$3);
        if (next.$3 != null ||
            !scroll.hasClients ||
            scroll.position.extentAfter < 96) {
          if (newMessage) end();
        } else if (newMessage) {
          jump.value = true;
        }
      },
    );
    void fill(String text) {
      model.edit(text);
      focus.requestFocus();
    }

    Future<void> pick(TutorPick action) async {
      focus.unfocus();
      await model.pick(action);
    }

    final welcome = _TutorWelcome(
      pick: view.busy ? null : pick,
      fill: view.busy ? null : fill,
    );
    return LayoutBuilder(
      builder: (context, size) {
        final inline = size.maxWidth >= tutorHistoryBreakpoint;
        final inset = size.maxWidth < compactWidth ? 16.0 : 24.0;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (inline && view.historyPanel) ...[
              SizedBox(
                width: size.maxWidth >= 1120 ? 300 : 280,
                child: TutorChatHistory(
                  session: session,
                  child: child,
                  dismiss: () => model.showHistory(false),
                ),
              ),
              VerticalDivider(width: 1, color: context.color.outlineVariant),
            ],
            Expanded(
              key: const ValueKey('tutor-chat-detail'),
              child: Listener(
                onPointerDown: (_) => model.interact(),
                child: Column(
                  children: [
                    if (inline)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: context.color.outlineVariant,
                            ),
                          ),
                        ),
                        child: SizedBox(
                          height: 56,
                          width: double.infinity,
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: inset),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                chat == null
                                    ? c.tutorChatNew
                                    : tutorConversationTitle(
                                        context,
                                        chat.summary,
                                      ),
                                style: context.type.titleMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: Stack(
                        children: [
                          Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 860),
                              child: SelectionArea(
                                child: CustomScrollView(
                                  key: PageStorageKey((
                                    'tutor-messages',
                                    child,
                                    view.selected,
                                  )),
                                  controller: scroll,
                                  slivers: [
                                    if (view.restoring)
                                      SliverPadding(
                                        padding: EdgeInsets.all(inset),
                                        sliver: const SliverToBoxAdapter(
                                          child: LoadingSkeleton.rows(),
                                        ),
                                      )
                                    else if (view.loadError != null)
                                      SliverPadding(
                                        padding: EdgeInsets.all(inset),
                                        sliver: SliverToBoxAdapter(
                                          child: IdentityLoadError(
                                            error: view.loadError!,
                                            retry: view.selected == null
                                                ? model.reload
                                                : model.refreshConversation,
                                          ),
                                        ),
                                      )
                                    else if (chat == null &&
                                        view.pendingText == null)
                                      SliverLayoutBuilder(
                                        builder: (_, constraints) =>
                                            SliverToBoxAdapter(
                                              child: ConstrainedBox(
                                                constraints: BoxConstraints(
                                                  minHeight: constraints
                                                      .viewportMainAxisExtent,
                                                ),
                                                child: Center(
                                                  child: Padding(
                                                    padding:
                                                        EdgeInsets.fromLTRB(
                                                          inset,
                                                          20,
                                                          inset,
                                                          26,
                                                        ),
                                                    child: welcome,
                                                  ),
                                                ),
                                              ),
                                            ),
                                      )
                                    else
                                      SliverPadding(
                                        padding: EdgeInsets.all(inset),
                                        sliver: SliverToBoxAdapter(
                                          child: TutorChatMessages(
                                            conversation: chat,
                                            pendingText: view.pendingText,
                                            busy: view.busy,
                                            preview: model.preview,
                                            sendAction: model.turn,
                                            recover: model.recover,
                                            focusAction: model.focusCommand,
                                            fill: fill,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (jump.value)
                            PositionedDirectional(
                              bottom: 6,
                              end: inset,
                              child: FloatingActionButton.small(
                                heroTag: null,
                                tooltip: c.tutorChatJumpToLatest,
                                onPressed: end,
                                child: const Icon(Icons.arrow_downward),
                              ),
                            ),
                        ],
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: context.color.outlineVariant),
                        ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          inset - 4,
                          8,
                          inset - 4,
                          10,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 860),
                          child: _Composer(
                            view: view,
                            model: model,
                            controller: input,
                            focus: focus,
                            language: language,
                            pick: pick,
                            attachmentHeight: math.min(
                              164,
                              size.maxHeight * .24,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

List<(TutorPick, IconData, String)> _actions(BuildContext context) => [
  (TutorPick.camera, Icons.photo_camera_outlined, context.copy.tutorChatCamera),
  (TutorPick.photo, Icons.image_outlined, context.copy.tutorChatPhoto),
  (TutorPick.file, Icons.attach_file_outlined, context.copy.tutorChatFile),
];

bool get _camera =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

class _TutorWelcome extends StatelessWidget {
  const _TutorWelcome({required this.pick, required this.fill});
  final ValueChanged<TutorPick>? pick;
  final ValueChanged<String>? fill;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 572),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(
            child: CircleAvatar(radius: 40, backgroundImage: readingArt),
          ),
          const SizedBox(height: 14),
          Text(
            c.tutorChatWelcome,
            textAlign: TextAlign.center,
            style: context.type.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            c.tutorChatWelcomeHint,
            textAlign: TextAlign.center,
            style: context.type.bodyMedium?.copyWith(
              color: context.color.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, size) {
              final stacked =
                  size.maxWidth < 328 ||
                  MediaQuery.textScalerOf(context).scale(14) > 20;
              final actions = [
                for (final (action, icon, label) in _actions(context))
                  Tooltip(
                    message: action == TutorPick.camera && !_camera
                        ? c.tutorChatCameraUnavailable
                        : label,
                    child: OutlinedButton(
                      onPressed:
                          pick == null ||
                              (action == TutorPick.camera && !_camera)
                          ? null
                          : () => pick!(action),
                      style: OutlinedButton.styleFrom(
                        minimumSize: Size(48, stacked ? 48 : 86),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        side: BorderSide(color: context.color.outlineVariant),
                        backgroundColor: context.color.surface,
                      ),
                      child: stacked
                          ? Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              spacing: 8,
                              children: [
                                Icon(icon, size: 20),
                                Flexible(
                                  child: Text(
                                    label,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 8,
                              children: [
                                Icon(icon, size: 24),
                                Text(label, textAlign: TextAlign.center),
                              ],
                            ),
                    ),
                  ),
              ];
              return stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 6,
                      children: actions,
                    )
                  : Row(
                      spacing: 8,
                      children: [
                        for (final action in actions) Expanded(child: action),
                      ],
                    );
            },
          ),
          const SizedBox(height: 20),
          Text(
            c.tutorChatTryAsking,
            style: context.type.labelMedium?.copyWith(
              color: context.color.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          for (final label in [
            c.tutorChatExplainPrompt,
            c.tutorChatStepsPrompt,
            c.tutorChatCheckPrompt,
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: context.color.surface,
                borderRadius: BorderRadius.circular(8),
                child: ListTile(
                  minTileHeight: 48,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  title: Text(label, style: context.type.bodyMedium),
                  trailing: const Icon(Icons.north_east, size: 17),
                  onTap: fill == null ? null : () => fill!(label),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.view,
    required this.model,
    required this.controller,
    required this.focus,
    required this.language,
    required this.pick,
    required this.attachmentHeight,
  });
  final TutorChatState view;
  final TutorChatViewModel model;
  final TextEditingController controller;
  final FocusNode focus;
  final String language;
  final ValueChanged<TutorPick> pick;
  final double attachmentHeight;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final draft = view.draft;
    final lesson = view.conversation?.lesson;
    final available = !view.busy && !view.restoring && view.loadError == null;
    final canType =
        lesson == null ||
        lesson.controls.contains('ask') ||
        lesson.controls.contains('answer');
    final canSend =
        available &&
        canType &&
        (draft.files.isEmpty
            ? draft.text.trim().isNotEmpty
            : draft.files.any((file) => file.uploaded == null)) &&
        (lesson?.status ?? 'ready') == 'ready';
    final preparing = draft.files.any((file) => file.uploaded?.active == true);
    final needsQuestion = draft.files.any((file) => file.review != null);
    final notice = draft.notice;

    Future<void> send() async {
      if (!canSend) return;
      focus.unfocus();
      await model.send(language);
    }

    String fileStatus(TutorDraftFile file) {
      if (file.error != null) return c.tutorChatFileFailed;
      if (file.review != null) return c.tutorChatOpenQuestion;
      if (file.uploaded?.active == true) return c.tutorChatPreparing;
      return file.local.mime.startsWith('image/')
          ? c.tutorChatPendingDraft
          : c.tutorChatPendingFile;
    }

    void openFile(TutorDraftFile file) {
      final mime = file.local.mime;
      if (file.review case final review?) {
        final id = draft.capture!.id!;
        showSelectableSheet<void>(
          context: context,
          builder: (_) => TutorQuestionPicker(
            review: review,
            note: draft.text.trim(),
            load: (page) => model.preview(id, review.material.id, page),
            confirm: (page, question) =>
                unawaited(model.confirmFile(language, review, page, question)),
          ),
        );
      } else if (mime.startsWith('image/')) {
        showTutorFile(
          context,
          name: file.local.name,
          pages: 1,
          image: file.local.bytes,
        );
      }
    }

    return Material(
      color: context.color.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: context.color.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (draft.files.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(44, attachmentHeight),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(3, 3, 3, 0),
                  child: LayoutBuilder(
                    builder: (context, size) {
                      final width = size.maxWidth >= 570
                          ? (size.maxWidth - 6) / 2
                          : size.maxWidth;
                      return Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        children: [
                          PopupMenuButton<String>(
                            enabled: available && draft.capture?.id == null,
                            tooltip: c.hwSubject,
                            initialValue: model.worksheetSubject(language),
                            onSelected: model.chooseSubject,
                            itemBuilder: (_) => [
                              for (final code in subjectCodes)
                                PopupMenuItem(
                                  value: code,
                                  child: Text(subjectLabel(context, code)),
                                ),
                            ],
                            child: Chip(
                              label: Text(
                                '${c.hwSubject} · ${subjectLabel(context, model.worksheetSubject(language))}',
                              ),
                              avatar: Icon(
                                draft.capture?.id == null
                                    ? Icons.expand_more
                                    : Icons.lock_outline,
                                size: 18,
                              ),
                            ),
                          ),
                          for (final file in draft.files)
                            SizedBox(
                              width: width,
                              child: TutorFileTile(
                                name: file.local.name,
                                mime: file.local.mime,
                                bytes: file.local.mime.startsWith('image/')
                                    ? file.local.bytes
                                    : null,
                                status: fileStatus(file),
                                onRemove: available
                                    ? () => model.removeFile(file)
                                    : null,
                                onOpen:
                                    available &&
                                        (file.review != null ||
                                            file.local.mime.startsWith(
                                              'image/',
                                            ))
                                    ? () => openFile(file)
                                    : null,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            if (draft.error case final error?)
              Padding(
                padding: const EdgeInsets.fromLTRB(9, 4, 8, 0),
                child: Semantics(
                  liveRegion: true,
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      Text(
                        switch (error) {
                          IdentityFailure(code: 'TUTOR_CAMERA_UNAVAILABLE') =>
                            c.tutorChatCameraUnavailable,
                          IdentityFailure(code: 'TUTOR_REPLY_PENDING') =>
                            c.tutorPending,
                          _ => identityMessage(context, error),
                        },
                        style: context.type.bodySmall?.copyWith(
                          color: context.color.error,
                        ),
                      ),
                      if (model.canRetry)
                        TextButton(
                          onPressed: available ? model.retry : null,
                          child: Text(c.retry),
                        ),
                    ],
                  ),
                ),
              )
            else if (notice != null ||
                preparing ||
                needsQuestion ||
                (view.busy && draft.files.isNotEmpty) ||
                (draft.capture != null && draft.capture?.active != true))
              Padding(
                padding: const EdgeInsets.fromLTRB(9, 6, 8, 2),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    notice?.text ??
                        (switch (draft.capture) {
                          final capture? when !capture.active => c.focusReason(
                            capture.reason,
                          ),
                          _ when needsQuestion => c.tutorChatConfirmQuestion,
                          _ when preparing => c.tutorChatPreparing,
                          _ => c.matUploadBusy,
                        }),
                    style: context.type.bodySmall,
                  ),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                PopupMenuButton<TutorPick>(
                  tooltip: view.selected == null
                      ? c.tutorChatAttach
                      : c.tutorChatNewAttachment,
                  enabled: available,
                  icon: const Icon(Icons.add),
                  onSelected: pick,
                  itemBuilder: (_) => [
                    for (final (action, icon, label) in _actions(context))
                      PopupMenuItem(
                        enabled: action != TutorPick.camera || _camera,
                        value: action,
                        child: Tooltip(
                          message: action == TutorPick.camera && !_camera
                              ? c.tutorChatCameraUnavailable
                              : label,
                          child: Row(
                            spacing: 10,
                            children: [
                              Icon(icon, size: 20),
                              Flexible(child: Text(label)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                Expanded(
                  child: TextField(
                    key: const ValueKey('tutor-chat-composer'),
                    controller: controller,
                    focusNode: focus,
                    enabled: (available || view.refreshing) && canType,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: view.selected == null ? 1200 : 500,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: model.edit,
                    decoration: InputDecoration(
                      hintText: c.tutorChatDraft,
                      counterText: '',
                      filled: false,
                      border: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                IconButton.filled(
                  tooltip: c.tutorChatSend,
                  onPressed: canSend ? send : null,
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: view.busy && view.pendingText != null
                      ? const ActionSpinner()
                      : const Icon(Icons.arrow_upward),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
