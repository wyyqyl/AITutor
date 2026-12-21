import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/ui/workspace_content.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/family.dart';
import '../view_models/family_access_view_model.dart';
import '../view_models/family_view_models.dart';
import 'family_settings.dart';

Future<void> showParentAccessEditor(
  BuildContext context,
  FamilyAccessViewModel model,
  List<Child> children, {
  String? member,
  String? email,
  List<String> selected = const [],
}) async {
  final link = await showWorkspaceDialog<Uri>(
    context: context,
    dismissible: false,
    builder: (_) => _ParentAccessEditor(
      children: children,
      email: email,
      selected: selected,
      editing: member != null,
      save: (address, grants) async {
        if (member == null) return model.invite(address, grants);
        await model.updateGrants(member, grants);
        return null;
      },
    ),
  );
  if (context.mounted && link != null) {
    await showWorkspaceDialog<void>(
      context: context,
      builder: (_) => _ShareInvite(link: link),
    );
  }
}

class FamilyAccessPage extends ConsumerStatefulWidget {
  const FamilyAccessPage({super.key, required this.session});
  final IdentitySession session;

  @override
  ConsumerState<FamilyAccessPage> createState() => _FamilyAccessPageState();
}

class _FamilyAccessPageState extends ConsumerState<FamilyAccessPage> {
  String? _removing;

  Future<void> _remove({
    required String id,
    required String title,
    required String message,
    required Future<void> Function() action,
  }) async {
    final confirmed = await showConfirmationDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(title),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _removing = id);
    try {
      await action();
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(identityMessage(context, error))),
        );
      }
    } finally {
      if (mounted) setState(() => _removing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    final provider = familyAccessViewModelProvider(widget.session);
    final childrenProvider = familyChildrenProvider(widget.session);
    final access = ref.watch(provider);
    final profiles = ref.watch(childrenProvider);
    final children = profiles.value ?? const <Child>[];
    final names = {for (final child in children) child.id: child.alias};
    final model = ref.read(provider.notifier);
    final error = access.error ?? profiles.error;
    final busy = _removing != null || access.isLoading || profiles.isLoading;
    String scope(List<String> ids) =>
        ids.map((id) => names[id]).nonNulls.join(' · ');

    return IdentityPage(
      children: [
        if (access.isLoading && !access.hasValue && !access.hasError)
          const LoadingSkeleton.rows(rows: 2),
        if (error != null)
          IdentityLoadError(
            error: error,
            retry: () {
              if (access.hasError) ref.invalidate(provider);
              if (profiles.hasError) ref.invalidate(childrenProvider);
            },
          ),
        if (access.value case final family?) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              SectionTitle(
                family.parents.isEmpty && family.invitations.isNotEmpty
                    ? copy.familyPending
                    : copy.familyParents,
              ),
              FilledButton.tonalIcon(
                onPressed: busy || children.isEmpty
                    ? null
                    : () => showParentAccessEditor(context, model, children),
                icon: const Icon(Icons.person_add_alt),
                label: Text(copy.familyInvite),
              ),
            ],
          ),
          if (profiles.hasValue && children.isEmpty)
            Text(copy.familyAddChildFirst)
          else if (family.parents.isEmpty && family.invitations.isEmpty)
            Text(copy.familyNoParents),
          for (final parent in family.parents)
            _AccessTile(
              email: parent.email,
              details: scope(parent.children),
              icon: Icons.person_outline,
              removing: _removing == parent.id,
              onEdit: busy || children.isEmpty
                  ? null
                  : () => showParentAccessEditor(
                      context,
                      model,
                      children,
                      member: parent.id,
                      email: parent.email,
                      selected: parent.children,
                    ),
              onRemove: busy
                  ? null
                  : () => _remove(
                      id: parent.id,
                      title: copy.familyRevoke,
                      message: copy.familyRevokeConfirm,
                      action: () => model.revoke(parent.id),
                    ),
              editLabel: copy.familyEdit,
              removeLabel: copy.familyRevoke,
            ),
          if (family.parents.isNotEmpty && family.invitations.isNotEmpty)
            SectionTitle(copy.familyPending),
          for (final invitation in family.invitations)
            _AccessTile(
              email: invitation.email,
              details: [
                scope(invitation.children),
                copy.familyExpires(
                  MaterialLocalizations.of(context)
                      .formatMediumDate(invitation.expiresAt.toLocal()),
                ),
              ].where((label) => label.isNotEmpty).join(' · '),
              icon: Icons.mail_outline,
              removing: _removing == invitation.id,
              onEdit: busy || children.isEmpty
                  ? null
                  : () => showParentAccessEditor(
                      context,
                      model,
                      children,
                      email: invitation.email,
                      selected: invitation.children,
                    ),
              onRemove: busy
                  ? null
                  : () => _remove(
                      id: invitation.id,
                      title: copy.familyCancelInvite,
                      message: copy.familyCancelConfirm,
                      action: () => model.cancel(invitation.id),
                    ),
              editLabel: copy.familyReplaceInvite,
              removeLabel: copy.familyCancelInvite,
            ),
        ],
      ],
    );
  }
}

class _AccessTile extends StatelessWidget {
  const _AccessTile({
    required this.email,
    required this.details,
    required this.icon,
    required this.onEdit,
    required this.onRemove,
    required this.editLabel,
    required this.removeLabel,
    required this.removing,
  });

  final String email, details, editLabel, removeLabel;
  final IconData icon;
  final VoidCallback? onEdit, onRemove;
  final bool removing;

  @override
  Widget build(BuildContext context) => Panel(
    child: OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      overflowAlignment: OverflowBarAlignment.end,
      spacing: 12,
      overflowSpacing: 8,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            IconTile(icon),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(email, style: context.type.titleMedium),
                  if (details.isNotEmpty) Text(details),
                ],
              ),
            ),
          ],
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(onPressed: onEdit, child: Text(editLabel)),
            IconButton(
              tooltip: removeLabel,
              onPressed: onRemove,
              icon: removing
                  ? const ActionSpinner(size: 20)
                  : Icon(
                      icon == Icons.mail_outline
                          ? Icons.close
                          : Icons.person_remove_outlined,
                    ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _ParentAccessEditor extends StatefulWidget {
  const _ParentAccessEditor({
    required this.children,
    required this.email,
    required this.selected,
    required this.editing,
    required this.save,
  });

  final List<Child> children;
  final String? email;
  final List<String> selected;
  final bool editing;
  final Future<Uri?> Function(String email, Set<String> selected) save;

  @override
  State<_ParentAccessEditor> createState() => _ParentAccessEditorState();
}

class _ParentAccessEditorState extends State<_ParentAccessEditor> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email);
  late final _selected = widget.selected.toSet();
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final link = await widget.save(_email.text.trim(), _selected);
      if (mounted) Navigator.pop(context, link);
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    final replacing = widget.selected.isNotEmpty && !widget.editing;
    return PopScope(
      canPop: !_busy,
      child: SheetPanel(
        title: CloseSheetTitle(
          widget.editing
              ? copy.familyEdit
              : replacing
              ? copy.familyReplaceInvite
              : copy.familyInvite,
          enabled: !_busy,
        ),
        content: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              if (widget.email != null)
                Text(widget.email!)
              else
                TextFormField(
                  controller: _email,
                  enabled: !_busy,
                  decoration: InputDecoration(
                    labelText: copy.identityEmail,
                    counterText: '',
                  ),
                  keyboardType: TextInputType.emailAddress,
                  maxLength: 320,
                  validator: (value) =>
                      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                          .hasMatch(value?.trim() ?? '')
                      ? null
                      : copy.familyInvalidEmail,
                ),
              if (replacing) Text(copy.familyReplaceNotice),
              SectionTitle(copy.familyChooseChildren),
              for (final child in widget.children)
                CheckboxListTile(
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: Text(child.alias),
                  secondary: ChildAvatar(child.avatar),
                  value: _selected.contains(child.id),
                  onChanged: _busy
                      ? null
                      : (value) => setState(() {
                          if (value == true) {
                            _selected.add(child.id);
                          } else {
                            _selected.remove(child.id);
                          }
                        }),
                ),
              if (_error case final error?)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    identityMessage(context, error),
                    style: TextStyle(color: context.color.error),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: _busy || _selected.isEmpty ? null : _save,
            child: ActionLabel(
              widget.editing ? copy.planSave : copy.familyCreateLink,
              busy: _busy,
            ),
          ),
        ],
      ),
    );
  }
}

class _ShareInvite extends StatefulWidget {
  const _ShareInvite({required this.link});
  final Uri link;

  @override
  State<_ShareInvite> createState() => _ShareInviteState();
}

class _ShareInviteState extends State<_ShareInvite> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    final link = widget.link.toString();
    return SheetPanel(
      title: CloseSheetTitle(copy.familyShare),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [Text(copy.familyShareHelp), SelectableText(link)],
      ),
      actions: [
        FilledButton.icon(
          icon: Icon(_copied ? Icons.check : Icons.copy),
          label: Text(_copied ? copy.familyCopied : copy.familyCopyLink),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: link));
            if (mounted) setState(() => _copied = true);
          },
        ),
      ],
    );
  }
}
