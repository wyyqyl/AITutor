import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:material_ui/material_ui.dart';

class PracticeSetError extends StatelessWidget {
  const PracticeSetError({super.key, required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final message = switch (error) {
      IdentityFailure(code: 'PRACTICE_AI_UNAVAILABLE') =>
        c.practiceAiUnavailable,
      IdentityFailure(code: 'EXERCISE_ATTACHMENT_LIMIT') =>
        c.exerciseAttachmentLimit,
      IdentityFailure(code: 'EXERCISE_ATTACHMENT_INVALID') =>
        c.exerciseAttachmentInvalid,
      IdentityFailure(code: 'PRACTICE_TOPIC_UNAVAILABLE') =>
        c.practiceTopicUnavailable,
      IdentityFailure(code: 'PRACTICE_BRIEF_PRIVATE') =>
        c.practiceDraftPrivateError,
      IdentityFailure(code: 'PRACTICE_ANSWER_REVEALED') =>
        c.practiceAnswerRevealed,
      IdentityFailure(code: 'DRAFT_RETRY_CLOSED') => c.draftRetryClosed,
      IdentityFailure(code: 'PRACTICE_DRAFT_BUSY') => c.practiceDraftBusy,
      IdentityFailure(code: 'PRACTICE_DRAFT_FAILED') => c.practiceDraftFailed,
      IdentityFailure(code: 'PRACTICE_SOURCE_UNAVAILABLE') =>
        c.practiceSourceUnavailable,
      IdentityFailure(code: 'PRACTICE_INVALID_QUESTIONS') =>
        c.practiceCheckFields,
      IdentityFailure(code: 'PRACTICE_SKILL_PRIVATE') => c.exerciseSkillPrivate,
      IdentityFailure(code: 'SPEECH_UNAVAILABLE') =>
        c.dictationAzureUnavailable,
      IdentityFailure(code: 'DICTATION_AUDIO_REQUIRED') =>
        c.dictationAudioMissing,
      IdentityFailure(code: 'DICTATION_REFERENCE_EMPTY') =>
        c.dictationReferenceEmpty,
      IdentityFailure(code: 'DICTATION_MIXED_LANGUAGE') =>
        c.dictationMixedLanguage,
      IdentityFailure(code: 'DICTATION_REFERENCE_LANGUAGE_MISMATCH') =>
        c.dictationReferenceLanguageMismatch,
      IdentityFailure(code: 'DICTATION_WORD_LIMIT') => c.dictationWordLimit,
      IdentityFailure(code: 'DICTATION_WORD_INVALID') => c.dictationWordInvalid,
      IdentityFailure(code: 'DICTATION_READ_FAILED') => c.dictationReadFailed,
      _ => identityMessage(context, error),
    };
    return Semantics(
      liveRegion: true,
      child: Text(message, style: TextStyle(color: context.color.error)),
    );
  }
}
