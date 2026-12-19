import 'package:ai_tutor/core/ui/design.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';

class LibraryFilter {
  const LibraryFilter({
    this.subject,
    this.type,
    this.title = '',
    this.content = '',
  });
  final String? subject, type;
  final String title, content;
  bool get active =>
      subject != null || type != null || title.isNotEmpty || content.isNotEmpty;
  bool matches(HouseholdTask task) =>
      (subject == null || task.subject == subject) &&
      (type == null ||
          (task.kind == 'dictation'
                  ? 'dictation'
                  : task.examMinutes != null
                  ? 'exam'
                  : 'practice') ==
              type) &&
      task.title.toLowerCase().contains(title.trim().toLowerCase()) &&
      (content.trim().isEmpty ||
          [
            ...task.words,
            ...task.sentences.map((q) => q.prompt),
            ...task.questions.map((q) => q.prompt),
            ...task.passages.map((p) => p.text),
          ].join(' ').toLowerCase().contains(content.trim().toLowerCase()));
}

class LibraryFilterSheet extends StatefulWidget {
  const LibraryFilterSheet({super.key, required this.value});
  final LibraryFilter value;
  @override
  State<LibraryFilterSheet> createState() => _LibraryFilterSheetState();
}

class _LibraryFilterSheetState extends State<LibraryFilterSheet> {
  late String? _subject = widget.value.subject, _type = widget.value.type;
  late final _title = TextEditingController(text: widget.value.title),
      _content = TextEditingController(text: widget.value.content);
  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(c.taskFilters, style: context.type.titleLarge),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _subject = null;
                      _type = null;
                      _title.clear();
                      _content.clear();
                    });
                  },
                  child: Text(c.taskReset),
                ),
              ],
            ),
            Text(c.taskSubject, style: context.type.titleSmall),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final subject in subjectCodes)
                  FilterChip(
                    label: Text(subjectLabel(context, subject)),
                    selected: subject == _subject,
                    onSelected: (value) =>
                        setState(() => _subject = value ? subject : null),
                  ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final (type, label) in [
                  ('practice', c.practice),
                  ('dictation', c.dictation),
                  ('exam', c.exerciseExamPaper),
                ])
                  FilterChip(
                    label: Text(label),
                    selected: type == _type,
                    onSelected: (value) =>
                        setState(() => _type = value ? type : null),
                  ),
              ],
            ),
            TextField(
              controller: _title,
              decoration: InputDecoration(labelText: c.practiceSetTitle),
            ),
            TextField(
              controller: _content,
              decoration: InputDecoration(labelText: c.taskQuestionContent),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                LibraryFilter(
                  subject: _subject,
                  type: _type,
                  title: _title.text,
                  content: _content.text,
                ),
              ),
              child: Text(c.taskApply),
            ),
          ],
        ),
      ),
    );
  }
}
