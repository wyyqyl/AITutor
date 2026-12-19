import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/tasks/data/repositories/stroke_repository.dart';
import 'package:ai_tutor/features/tasks/presentation/views/stroke_order_panel.dart';

import '../view_models/character_lookup_view_model.dart';

class CharacterLookupPage extends ConsumerWidget {
  const CharacterLookupPage({
    super.key,
    required this.session,
    required this.child,
  });
  final IdentitySession session;
  final String child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = characterLookupViewModelProvider(session, child);
    final view = ref.watch(provider);
    void retry() => ref.invalidate(provider);
    return view.when(
      loading: () => const LoadingSkeleton.rows(),
      error: (error, _) => IdentityLoadError(error: error, retry: retry),
      data: (focus) => focus.active
          ? _CharacterSearch(model: ref.read(provider.notifier))
          : Panel(
              child: Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(context.copy.focusReason(focus.reason)),
                  OutlinedButton(
                    onPressed: retry,
                    child: Text(context.copy.retry),
                  ),
                ],
              ),
            ),
    );
  }
}

class _CharacterSearch extends HookConsumerWidget {
  const _CharacterSearch({required this.model});
  final CharacterLookupViewModel model;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.copy;
    final speech = ref.watch(lookupSpeechProvider);
    final input = useTextEditingController();
    final language = useState('yue');
    final listening = useState(false);
    final busy = useState(false);
    final message = useState<String?>(null);
    final matches = useState(<CharacterMatch>[]);
    final selected = useState<String?>(null);
    useEffect(() => speech.cancel, [speech]);

    Future<void> search({bool speak = false}) async {
      if (busy.value) return;
      FocusScope.of(context).unfocus();
      message.value = null;
      matches.value = [];
      busy.value = true;
      try {
        if (speak) {
          final locale = language.value == 'yue' ? 'zh-HK' : 'zh-CN';
          final available = await speech.available(locale);
          if (!context.mounted) return;
          if (!available) {
            message.value = c.exerciseSpeechUnavailable;
            return;
          }
          final permit = await model.reserveLookupVoice();
          if (!context.mounted) return;
          final remaining = permit.expiresAt
              .difference(DateTime.now())
              .inMilliseconds;
          if (remaining <= 0) {
            message.value = c.tutorVoiceWait;
            return;
          }
          listening.value = true;
          final text = await speech.listen(
            locale,
            remaining.clamp(1, permit.seconds * 1000),
          );
          if (!context.mounted) return;
          listening.value = false;
          if (text.trim().isEmpty) {
            message.value = c.exerciseNoSpeech;
            return;
          }
          input.text = String.fromCharCodes(text.trim().runes.take(32));
        }
        final result = await model.findCharacters(
          input.text.trim(),
          language.value,
        );
        if (!context.mounted) return;
        matches.value = result;
        if (result.isEmpty) message.value = c.tutorCharacterEmpty;
      } catch (error) {
        if (context.mounted) {
          message.value = switch (error) {
            IdentityFailure(code: 'VOICE_LIMIT') => c.tutorVoiceLimit,
            IdentityFailure(code: 'VERSION_CONFLICT') => c.tutorVoiceWait,
            IdentityFailure() => identityMessage(context, error),
            _ => speak ? c.exerciseSpeechUnavailable : c.identityFailed,
          };
        }
      } finally {
        if (context.mounted) {
          listening.value = false;
          busy.value = false;
        }
      }
    }

    return Listener(
      onPointerDown: (_) => model.interact(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (selected.value case final character?) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => selected.value = null,
                icon: const Icon(Icons.arrow_back),
                label: Text(c.tutorCharacterMore),
              ),
            ),
            StrokeOrderPanel(
              word: character,
              character: character,
              showLoading: true,
              pronounce: model.pronounce,
              allowRecall: true,
            ),
          ] else ...[
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      c.findCharacter,
                      style: context.type.headlineSmall,
                    ),
                  ),
                  TextField(
                    controller: input,
                    enabled: !busy.value,
                    maxLength: 32,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => search(),
                    onChanged: (_) {
                      matches.value = [];
                      message.value = null;
                    },
                    decoration: InputDecoration(
                      labelText: c.tutorCharacterInput,
                      counterText: '',
                      suffixIcon: IconButton.filledTonal(
                        tooltip: c.tutorCharacterFind,
                        onPressed: busy.value ? null : () => search(),
                        icon: const Icon(Icons.search),
                      ),
                    ),
                  ),
                  const Divider(),
                  Text(
                    c.tutorCharacterHint,
                    style: context.type.bodyMedium?.copyWith(
                      color: context.color.onSurfaceVariant,
                    ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final (code, label) in [
                            ('yue', c.dictationCantoneseReading),
                            ('cmn', c.dictationMandarinReading),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: language.value == code,
                              onSelected: busy.value
                                  ? null
                                  : (_) {
                                      language.value = code;
                                      matches.value = [];
                                      message.value = null;
                                    },
                            ),
                        ],
                      ),
                      FilledButton.icon(
                        onPressed: listening.value
                            ? speech.stop
                            : busy.value
                            ? null
                            : () => search(speak: true),
                        icon: Icon(
                          listening.value ? Icons.stop : Icons.mic_none,
                        ),
                        label: Text(
                          listening.value
                              ? c.exerciseStopSpeech
                              : c.exerciseSpeak,
                        ),
                      ),
                    ],
                  ),
                  if (busy.value && !listening.value)
                    const LinearProgressIndicator(),
                  if (message.value case final text?)
                    Semantics(liveRegion: true, child: Text(text)),
                ],
              ),
            ),
            for (final match in matches.value)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                tileColor: context.color.surfaceContainer,
                leading: Text(
                  match.character,
                  style: chineseDictationStyle(context.type.headlineLarge),
                ),
                title: Text(match.example ?? match.character),
                subtitle: Text(match.reading),
                onTap: () => selected.value = match.character,
                trailing: match.reading.isEmpty
                    ? null
                    : IconButton(
                        tooltip: c.dictationPlayReading(match.reading),
                        icon: const Icon(Icons.volume_up_outlined),
                        onPressed: () async {
                          final played = await model.pronounce(
                            match.character,
                            language.value,
                            match.reading,
                          );
                          if (context.mounted && !played) {
                            message.value = c.dictationReadingUnavailable;
                          }
                        },
                      ),
              ),
          ],
        ],
      ),
    );
  }
}
