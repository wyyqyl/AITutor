import 'dart:convert';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';
import '../view_models/task_view_models.dart';

int dictationEntryLimit(String subject) => subject == 'english' ? 160 : 48;

String? dictationLengthError(
  BuildContext context,
  List<String> words,
  String subject,
) {
  final limit = dictationEntryLimit(subject);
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

class DictationLanguageField extends StatelessWidget {
  const DictationLanguageField({
    super.key,
    required this.subject,
    required this.onChanged,
  });

  final String subject;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 10,
    children: [
      Text(context.copy.language, style: context.type.titleSmall),
      Expanded(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 6,
          children: [
            for (final value in ['chinese', 'english'])
              Flexible(
                child: ChoiceChip(
                  label: Text(
                    subjectLabel(context, value),
                    textAlign: TextAlign.center,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  labelPadding: EdgeInsets.zero,
                  showCheckmark: false,
                  selected: value == subject,
                  onSelected: onChanged == null
                      ? null
                      : (chosen) {
                          if (chosen) onChanged!(value);
                        },
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

Future<List<String>?> readPhotoWords(
  TaskCommands commands,
  ImageSource source, {
  required String subject,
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
  return commands.readWords(
    DictationReferenceRequest(
      subject: subject,
      words: words,
      attachments: [DraftAttachment(mime: mime, data: base64Encode(bytes))],
      referencesAreNonPersonal: true,
    ),
  );
}
