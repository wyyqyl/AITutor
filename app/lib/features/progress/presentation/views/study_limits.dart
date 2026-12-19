import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../view_models/progress_view_models.dart';

import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/progress/data/models/progress_contract.dart';

class StudyLimits extends ConsumerWidget {
  const StudyLimits({
    super.key,
    required this.session,
    required this.child,
    required this.grade,
  });
  final IdentitySession session;
  final String child;
  final int grade;

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    FocusPolicy policy,
  ) async {
    final provider = studyLimitsViewModelProvider(session, child);
    final model = ref.read(provider.notifier);
    final saved = await showWorkspaceDialog<bool>(
      context: context,
      builder: (_) => PolicyEditor(
        policy: policy,
        grade: grade,
        save: (values, subjects, homeworkSolutions) =>
            model.save(policy.version, values, subjects, homeworkSolutions),
      ),
    );
    if (!context.mounted) return;
    ref.invalidate(provider);
    if (saved == true) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.copy.focusLimitsSaved)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = studyLimitsViewModelProvider(session, child);
    return ref
        .watch(provider)
        .when(
          loading: () => const SizedBox.shrink(),
          error: (error, _) => IdentityLoadError(
            error: error,
            retry: () => ref.invalidate(provider),
          ),
          data: (policy) {
            final values = policy.values, copy = context.copy;
            return Panel(
              padding: EdgeInsets.zero,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                leading: const Icon(Icons.timer_outlined),
                title: Text(copy.focusTitle),
                subtitle: Text(
                  copy.focusDailySummary(
                    values[LimitField.daily]!,
                    values[LimitField.turns]!,
                    values[LimitField.redirects]!,
                  ),
                ),
                onTap: () => _edit(context, ref, policy),
              ),
            );
          },
        );
  }
}

class PolicyEditor extends StatefulWidget {
  const PolicyEditor({
    super.key,
    required this.policy,
    required this.grade,
    required this.save,
  });
  final FocusPolicy policy;
  final int grade;
  final Future<void> Function(Map<LimitField, int>, List<String>, bool) save;
  @override
  State<PolicyEditor> createState() => _PolicyEditorState();
}

class _PolicyEditorState extends State<PolicyEditor> {
  final _form = GlobalKey<FormState>();
  late final _values = Map.of(widget.policy.values);
  late final _subjects = widget.policy.subjects.toSet();
  late bool _homeworkSolutions = widget.policy.limits.homeworkSolutions;
  bool _busy = false, _conflict = false;
  Object? _error;
  Future<void> _save() async {
    final form = _form.currentState!;
    if (!form.validate()) return;
    form.save();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.save(_values, _subjects.toList(), _homeworkSolutions);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error;
          _conflict =
              error is IdentityFailure && error.code == 'VERSION_CONFLICT';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    return SheetPanel(
      title: Text(copy.focusTitle),
      content: SizedBox(
        width: 500,
        child: Form(
          key: _form,
          child: LayoutBuilder(
            builder: (context, c) {
              final wide =
                  c.maxWidth >= 410 &&
                  MediaQuery.textScalerOf(context).scale(14) < 21;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 16,
                    children: [
                      for (final (field, label) in [
                        (LimitField.daily, copy.focusDaily),
                        (LimitField.turns, copy.focusSessionTurns),
                        (LimitField.redirects, copy.focusMaxRedirects),
                        widget.grade <= 2
                            ? (LimitField.younger, copy.focusYounger)
                            : (LimitField.older, copy.focusOlder),
                        (LimitField.voice, copy.focusVoice),
                        (LimitField.explore, copy.focusExplore),
                      ])
                        SizedBox(
                          width: wide ? (c.maxWidth - 12) / 2 : c.maxWidth,
                          child: TextFormField(
                            initialValue: '${_values[field]}',
                            enabled: !_busy,
                            decoration: InputDecoration(
                              labelText: label,
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.always,
                            ),
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onSaved: (s) => _values[field] = int.parse(s!),
                            validator: (s) {
                              final n = int.tryParse(s ?? ''),
                                  low = field.isCount ? 1 : 0,
                                  high = field.isCount ? 100 : 1440;
                              return n == null || n < low || n > high
                                  ? copy.focusRange(low, high)
                                  : null;
                            },
                          ),
                        ),
                    ],
                  ),
                  Text(copy.focusSubjects, style: context.type.titleMedium),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final subject in subjectCodes)
                        FilterChip(
                          label: Text(subjectLabel(context, subject)),
                          selected: _subjects.contains(subject),
                          onSelected: _busy
                              ? null
                              : (checked) => setState(() {
                                  if (checked) {
                                    _subjects.add(subject);
                                  } else {
                                    _subjects.remove(subject);
                                  }
                                }),
                        ),
                    ],
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _homeworkSolutions,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _homeworkSolutions = value),
                    title: Text(copy.tutorAllowSolutions),
                  ),
                  if (_error != null)
                    Text(
                      identityMessage(context, _error!),
                      style: TextStyle(color: context.color.error),
                    ),
                ],
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: _busy || _conflict ? null : _save,
          child: ActionLabel(copy.progressSave, busy: _busy),
        ),
      ],
    );
  }
}
