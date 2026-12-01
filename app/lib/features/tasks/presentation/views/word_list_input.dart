import 'dart:convert';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/task_view_models.dart';
import 'dictation_photo_crop.dart';

int dictationEntryLimit(String subject) => subject == 'english' ? 160 : 48;

enum DictationLanguage { chinese, english, mixed }

final _chinese = RegExp(r'[\u3400-\u9fff]');
final _english = RegExp(
  r'[A-Za-z\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u024f\u1e00-\u1eff\ufb00-\ufb06\uff21-\uff3a\uff41-\uff5a]',
);

DictationLanguage? detectDictationLanguage(List<String> words) {
  final text = words.join('\n');
  final chinese = _chinese.hasMatch(text);
  final english = _english.hasMatch(text);
  return switch ((chinese, english)) {
    (true, true) => DictationLanguage.mixed,
    (true, false) => DictationLanguage.chinese,
    (false, true) => DictationLanguage.english,
    _ => null,
  };
}

String? dictationInputError(
  BuildContext context,
  List<String> words,
  DictationLanguage? language,
) {
  if (words.isEmpty) return null;
  if (language == DictationLanguage.mixed) {
    return context.copy.dictationMixedLanguage;
  }
  if (language == null) return context.copy.dictationWordInvalid;
  final limit = dictationEntryLimit(language.name);
  for (final (index, word) in words.indexed) {
    final count = word.trim().runes.length;
    if (count > limit) {
      return context.copy.dictationEntryTooLong(index + 1, count, limit);
    }
  }
  return null;
}

List<String> wordLines(String text) => text
    .split(RegExp(r'\r\n|[\r\n]'))
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();

class DictationLanguageLabel extends StatelessWidget {
  const DictationLanguageLabel({super.key, required this.language});

  final DictationLanguage? language;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 10,
    children: [
      Text(context.copy.language, style: context.type.titleSmall),
      const Spacer(),
      Flexible(
        child: Text(switch (language) {
          DictationLanguage.chinese => subjectLabel(context, 'chinese'),
          DictationLanguage.english => subjectLabel(context, 'english'),
          _ => context.copy.exerciseAutomatic,
        }, textAlign: TextAlign.end),
      ),
    ],
  );
}

Future<List<String>?> readPhotoWords(
  BuildContext context,
  TaskCommands commands,
  ImageSource source, {
  required List<String> words,
}) async {
  final file = await ImagePicker().pickImage(source: source);
  if (file == null) return null;
  if (await file.length() > 8 * 1024 * 1024) {
    throw const IdentityFailure('FILE_TOO_LARGE');
  }
  final bytes = await file.readAsBytes();
  if (bytes.length < 8) throw const IdentityFailure('UNSUPPORTED_FILE');
  final mime = (bytes[0], bytes[1]) == (0x89, 0x50)
      ? 'image/png'
      : 'image/jpeg';
  if (!context.mounted) return null;
  final cropped = await showDictationPhotoCrop(context, (
    name: file.name,
    mime: mime,
    bytes: bytes,
  ));
  if (cropped == null || !context.mounted) return null;
  return commands.readWords(
    DictationReferenceRequest(
      words: words,
      attachments: [
        DraftAttachment(mime: cropped.mime, data: base64Encode(cropped.bytes)),
      ],
      referencesAreNonPersonal: true,
    ),
  );
}
