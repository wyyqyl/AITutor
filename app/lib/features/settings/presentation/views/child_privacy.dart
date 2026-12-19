import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/save_download.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/privacy_dto.dart';
import '../view_models/privacy_view_model.dart';

class ChildPrivacy extends ConsumerWidget {
  const ChildPrivacy({
    super.key,
    required this.session,
    required this.child,
    required this.alias,
    required this.onDeleted,
  });

  final IdentitySession session;
  final String child, alias;
  final VoidCallback onDeleted;

  Future<void> _delete(BuildContext context, PrivacyViewModel model) async {
    var confirmation = '';
    final confirmed = await showConfirmationDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          scrollable: true,
          title: Text(context.copy.privacyDelete),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(context.copy.privacyDeleteDescription(alias)),
              TextField(
                decoration: InputDecoration(
                  labelText: context.copy.privacyNameField,
                ),
                onChanged: (value) =>
                    setState(() => confirmation = value.trim()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: context.color.error,
                foregroundColor: context.color.onError,
              ),
              onPressed: confirmation == alias
                  ? () => Navigator.pop(context, true)
                  : null,
              child: Text(context.copy.privacyDelete),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true &&
        context.mounted &&
        await model.deleteChild(confirmation) &&
        context.mounted) {
      onDeleted();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.copy;
    final provider = privacyViewModelProvider(session, child);
    final model = ref.read(provider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        SectionTitle(c.privacyTitle),
        ref
            .watch(provider)
            .when(
              loading: () => const SizedBox.shrink(),
              error: (error, _) =>
                  IdentityLoadError(error: error, retry: model.refresh),
              data: (status) => Panel(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (status.preferences.automaticCleanup)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        leading: const Icon(Icons.history_outlined),
                        title: Text(c.privacyRetention),
                        subtitle: Text(
                          c.privacyRetentionSummary(
                            status.preferences.captureDays,
                            status.preferences.transcriptDays,
                          ),
                        ),
                        onTap: status.busy
                            ? null
                            : () async {
                                final value =
                                    await showWorkspaceDialog<
                                      RetentionPreferences
                                    >(
                                      context: context,
                                      builder: (_) => _RetentionDialog(
                                        value: status.preferences,
                                      ),
                                    );
                                if (context.mounted && value != null) {
                                  await model.save(value);
                                }
                              },
                      ),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                      ),
                      leading: const Icon(Icons.download_outlined),
                      title: Text(c.privacyExport),
                      subtitle: canSaveDownload ? null : Text(c.privacyUseWeb),
                      onTap: status.busy || !canSaveDownload
                          ? null
                          : model.exportRecords,
                    ),
                    if (status.export case final bundle?)
                      for (final file in bundle.files)
                        ListTile(
                          contentPadding: const EdgeInsetsDirectional.only(
                            start: 14,
                            end: 6,
                          ),
                          leading: const Icon(Icons.insert_drive_file_outlined),
                          title: Text(file.name),
                          trailing: IconButton(
                            onPressed: status.busy
                                ? null
                                : () => model.exportFile(file),
                            tooltip: c.privacyDownloadFile(file.name),
                            icon: const Icon(Icons.download_outlined),
                          ),
                        ),
                    const Divider(height: 1, indent: 14, endIndent: 14),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                      ),
                      leading: const Icon(Icons.delete_outline),
                      title: Text(c.privacyDelete),
                      iconColor: context.color.error,
                      textColor: context.color.error,
                      onTap: status.busy ? null : () => _delete(context, model),
                    ),
                    if (status.error case final error?)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            identityMessage(context, error),
                            style: TextStyle(color: context.color.error),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _RetentionDialog extends StatefulWidget {
  const _RetentionDialog({required this.value});
  final RetentionPreferences value;

  @override
  State<_RetentionDialog> createState() => _RetentionDialogState();
}

class _RetentionDialogState extends State<_RetentionDialog> {
  final _form = GlobalKey<FormState>();
  late int _capture = widget.value.captureDays;
  late int _transcript = widget.value.transcriptDays;

  Widget _days(String label, int initial, ValueChanged<int> update) =>
      TextFormField(
        initialValue: initial.toString(),
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3),
        ],
        decoration: InputDecoration(labelText: label),
        validator: (value) {
          final days = int.tryParse(value ?? '');
          return days == null || days < 1 || days > 365
              ? context.copy.privacyDaysRange
              : null;
        },
        onSaved: (value) => update(int.parse(value!)),
      );

  @override
  Widget build(BuildContext context) => SheetPanel(
    title: Text(context.copy.privacyRetention),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            _days(
              context.copy.privacyCaptureDays,
              _capture,
              (days) => _capture = days,
            ),
            _days(
              context.copy.privacyTutorDays,
              _transcript,
              (days) => _transcript = days,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
      ),
      FilledButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          _form.currentState!.save();
          Navigator.pop(
            context,
            widget.value.copyWith(
              captureDays: _capture,
              transcriptDays: _transcript,
            ),
          );
        },
        child: Text(context.copy.planSave),
      ),
    ],
  );
}
