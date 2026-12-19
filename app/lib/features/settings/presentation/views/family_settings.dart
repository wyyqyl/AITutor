import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/auth/presentation/views/identity_components.dart';
import 'package:ai_tutor/features/auth/presentation/view_models/workspace_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/family.dart';
import '../view_models/family_view_models.dart';
import '../view_models/privacy_view_model.dart';
import 'child_privacy.dart';

import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/navigation/paths.dart';
import 'package:ai_tutor/core/ui/workspace_content.dart';
import 'package:ai_tutor/features/progress/presentation/view_models/progress_view_models.dart';
import 'package:ai_tutor/features/progress/presentation/views/study_limits.dart';

const childAvatars = {
  'book': Icons.menu_book_outlined,
  'star': Icons.star_outline,
  'rocket': Icons.rocket_launch_outlined,
  'leaf': Icons.eco_outlined,
  'music': Icons.music_note_outlined,
  'puzzle': Icons.extension_outlined,
};

class ChildAvatar extends StatelessWidget {
  const ChildAvatar(this.avatar, {super.key, this.size = 40});
  final String avatar;
  final double size;

  @override
  Widget build(BuildContext context) =>
      IconTile(childAvatars[avatar] ?? Icons.school_outlined, size: size);
}

class ChildHeader extends StatelessWidget {
  const ChildHeader({
    super.key,
    required this.child,
    this.picker,
    this.showGrade = false,
  });
  final Child child;
  final bool showGrade;
  final Widget Function(Widget child)? picker;

  @override
  Widget build(BuildContext context) {
    final identity = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          ChildAvatar(child.avatar),
          Flexible(child: Text(child.alias, style: context.type.titleLarge)),
          if (picker != null) const Icon(Icons.expand_more, size: 18),
        ],
      ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      spacing: 12,
      children: [
        Flexible(flex: 4, child: picker?.call(identity) ?? identity),
        Flexible(
          flex: 2,
          child: Text(
            key: const ValueKey('child-today-date'),
            showGrade
                ? context.copy.identityGradeLabel(child.grade)
                : MaterialLocalizations.of(context).formatShortMonthDay(
                    DateTime.now().toUtc().add(const Duration(hours: 8)),
                  ),
            textAlign: TextAlign.end,
            style: context.type.titleMedium?.copyWith(
              color: context.color.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> showAddChild(BuildContext context, IdentitySession session) =>
    showWorkspaceDialog<void>(
      context: context,
      builder: (_) => _EditChildDialog(session: session),
    );

class ChildrenList extends ConsumerWidget {
  const ChildrenList({super.key, required this.session, this.canAdd = true});
  final IdentitySession session;
  final bool canAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = context.copy;
    final provider = familyChildrenProvider(session);
    final children = ref.watch(provider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          children: [
            Expanded(child: SectionTitle(copy.identityChildren)),
            if (canAdd)
              Flexible(
                child: TextButton.icon(
                  onPressed: () => showAddChild(context, session),
                  icon: const Icon(Icons.person_add_alt),
                  label: Text(copy.identityAddChild),
                ),
              ),
          ],
        ),
        if (children.error case final error?)
          IdentityLoadError(
            error: error,
            retry: () => ref.invalidate(provider),
          ),
        if (children.value case final children?)
          Panel(
            padding: children.isEmpty
                ? const EdgeInsets.all(10)
                : const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (children.isEmpty) Text(copy.identityNoProfiles),
                for (final child in children)
                  ListTile(
                    minTileHeight: 48,
                    minVerticalPadding: 4,
                    horizontalTitleGap: 8,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    leading: ChildAvatar(child.avatar),
                    title: Row(
                      spacing: 8,
                      children: [
                        Expanded(flex: 3, child: Text(child.alias)),
                        Flexible(
                          flex: 2,
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: Text(
                              [
                                copy.identityGradeLabel(child.grade),
                                if (!child.enabled) copy.childDisabled,
                              ].join(' · '),
                              textAlign: TextAlign.end,
                              style: context.type.bodySmall,
                            ),
                          ),
                        ),
                      ],
                    ),
                    onTap: () =>
                        context.go('$identityChildrenPath/${child.id}'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _EditChildDialog extends ConsumerStatefulWidget {
  const _EditChildDialog({required this.session, this.child});
  final IdentitySession session;
  final Child? child;
  @override
  ConsumerState<_EditChildDialog> createState() => _EditChildDialogState();
}

class _EditChildDialogState extends ConsumerState<_EditChildDialog> {
  final _form = GlobalKey<FormState>();
  late String _alias = widget.child?.alias ?? '';
  late int _grade = widget.child?.grade ?? 1;
  late String _avatar = widget.child?.avatar ?? 'book';

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    final provider = familySettingsViewModelProvider(widget.session);
    final state = ref.watch(provider);
    final child = widget.child;
    return SheetPanel(
      title: Text(child == null ? copy.identityAddChild : copy.childEdit),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              TextFormField(
                initialValue: _alias,
                maxLength: 48,
                enabled: !state.busy,
                decoration: InputDecoration(
                  labelText: copy.identityAlias,
                  counterText: '',
                ),
                validator: (value) => (value?.trim().isEmpty ?? true)
                    ? copy.identityAliasRequired
                    : null,
                onSaved: (value) => _alias = value!.trim(),
              ),
              DropdownButtonFormField<int>(
                initialValue: _grade,
                decoration: InputDecoration(labelText: copy.identityGrade),
                items: [
                  for (var grade = 1; grade <= 6; grade++)
                    DropdownMenuItem(
                      value: grade,
                      child: Text(copy.identityGradeLabel(grade)),
                    ),
                ],
                onChanged: state.busy ? null : (grade) => _grade = grade!,
              ),
              Text(copy.childAvatar, style: context.type.labelLarge),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final avatar in childAvatars.entries)
                    IconButton.filledTonal(
                      tooltip: copy.childAvatarName(avatar.key),
                      isSelected: _avatar == avatar.key,
                      icon: Icon(avatar.value),
                      style: _avatar == avatar.key
                          ? IconButton.styleFrom(
                              foregroundColor: context.color.onPrimary,
                              backgroundColor: context.color.primary,
                            )
                          : null,
                      onPressed: state.busy
                          ? null
                          : () => setState(() => _avatar = avatar.key),
                    ),
                ],
              ),
              if (state.error case final error?)
                Text(identityMessage(context, error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: state.busy ? null : () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: state.busy
              ? null
              : () async {
                  if (!_form.currentState!.validate()) return;
                  _form.currentState!.save();
                  final model = ref.read(provider.notifier);
                  final changed = child == null
                      ? await model.create(_alias, _grade, _avatar)
                      : await model.edit(
                          child.copyWith(
                            alias: _alias,
                            grade: _grade,
                            avatar: _avatar,
                          ),
                        );
                  if (changed != null && context.mounted) {
                    Navigator.pop(context);
                  }
                },
          child: ActionLabel(copy.identitySaveProfile, busy: state.busy),
        ),
      ],
    );
  }
}

class ChildSettings extends ConsumerStatefulWidget {
  const ChildSettings({
    super.key,
    required this.session,
    required this.childId,
  });
  final IdentitySession session;
  final String childId;
  @override
  ConsumerState<ChildSettings> createState() => _ChildSettingsState();
}

class _ChildSettingsState extends ConsumerState<ChildSettings> {
  String? _revoking;
  bool _changingAccess = false;

  ChildSettingsViewModel get _commands => ref.read(
    childSettingsViewModelProvider(widget.session, widget.childId).notifier,
  );

  Future<void> _revoke(PairedDevice device) async {
    final c = context.copy;
    final confirmed = await showConfirmationDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(c.identityRevoke),
        content: Text(c.identityRevokeDescription),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(c.identityRevoke),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _revoking = device.id);
    try {
      await _commands.revoke(device.id);
    } finally {
      if (mounted) setState(() => _revoking = null);
    }
  }

  Future<void> _setAccess(Child child) async {
    if (child.enabled) {
      final c = context.copy;
      final confirmed = await showConfirmationDialog(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(c.childDisableAction),
          content: Text(c.childDisableDescription),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(c.childDisable),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _changingAccess = true);
    try {
      await ref
          .read(familySettingsViewModelProvider(widget.session).notifier)
          .edit(child.copyWith(enabled: !child.enabled));
    } finally {
      if (mounted) setState(() => _changingAccess = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final id = widget.childId;
    final snapshot = ref.watch(childDetailsProvider(session, id));
    final state = ref.watch(childSettingsViewModelProvider(session, id));
    final editing = ref.watch(familySettingsViewModelProvider(session));
    final details = snapshot.value;
    final busy = state.busy || editing.busy;
    final child = details?.child;
    final limits = child == null
        ? null
        : ref.watch(studyLimitsViewModelProvider(session, id));
    final owner =
        ref.watch(workspaceOptionsProvider(session)).value?.isFamilyOwner ==
        true;
    final privacy = child == null || !owner
        ? null
        : ref.watch(privacyViewModelProvider(session, id));
    return IdentityPage(
      children: [
        if (snapshot.isLoading && !snapshot.hasValue && !snapshot.hasError)
          const LoadingSkeleton.profile(),
        if (snapshot.error case final error?)
          IdentityLoadError(error: error, retry: _commands.refresh),
        if (child != null) ...[
          _profile(child, busy),
          if (editing.error case final error?) _errorMessage(error),
          SplitPanels(
            threshold: MediaQuery.textScalerOf(context).scale(720),
            main: _devices(details!, state, busy),
            aside: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if ((limits?.isLoading == true &&
                        !limits!.hasValue &&
                        !limits.hasError) ||
                    (privacy?.isLoading == true &&
                        !privacy!.hasValue &&
                        !privacy.hasError))
                  const LoadingSkeleton.rows(rows: 1),
                StudyLimits(session: session, child: id, grade: child.grade),
                if (owner)
                  ChildPrivacy(
                    session: session,
                    child: id,
                    alias: child.alias,
                    onDeleted: () {
                      ref.invalidate(familyChildrenProvider(session));
                      context.go(identitySettingsPath);
                    },
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _profile(Child child, bool busy) {
    final c = context.copy;
    final identity = Row(
      spacing: 12,
      children: [
        ChildAvatar(child.avatar, size: 48),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              SectionTitle(child.alias),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    c.identityGradeLabel(child.grade),
                    style: context.type.bodyMedium,
                  ),
                  if (!child.enabled) MetadataBadge(c.childDisabled),
                ],
              ),
            ],
          ),
        ),
      ],
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        IconButton.filledTonal(
          tooltip: c.childEdit,
          onPressed: busy
              ? null
              : () => showWorkspaceDialog<void>(
                  context: context,
                  builder: (_) =>
                      _EditChildDialog(session: widget.session, child: child),
                ),
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: child.enabled ? c.childDisableAction : c.childEnableAction,
          onPressed: busy ? null : () => _setAccess(child),
          icon: _changingAccess
              ? const ActionSpinner(size: 20)
              : Icon(
                  child.enabled ? Icons.lock_outline : Icons.lock_open_outlined,
                ),
        ),
      ],
    );
    return Panel(
      tinted: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final minWidth = 164 + MediaQuery.textScalerOf(context).scale(100);
          return constraints.maxWidth >= minWidth
              ? Row(
                  spacing: 8,
                  children: [
                    Expanded(child: identity),
                    actions,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    identity,
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: actions,
                    ),
                  ],
                );
        },
      ),
    );
  }

  Widget _errorMessage(Object error) => Semantics(
    liveRegion: true,
    child: Text(
      identityMessage(context, error),
      style: TextStyle(color: context.color.error),
    ),
  );

  Widget _devices(ChildDetails details, ChildActionState state, bool busy) {
    final c = context.copy;
    final paired = details.devices.where((device) => !device.revoked).toList();
    final dates = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            SectionTitle(c.identityDevices),
            FilledButton.icon(
              onPressed: busy || !details.child.enabled
                  ? null
                  : _commands.createCode,
              icon: state.busy && _revoking == null
                  ? const ActionSpinner()
                  : const Icon(Icons.add_link),
              label: Text(c.identityIssueCode),
            ),
          ],
        ),
        if (state.error case final error?) _errorMessage(error),
        if (state.pairing case final pairing? when details.child.enabled)
          _PairingCard(key: ValueKey(pairing), pairing: pairing),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (paired.isEmpty)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  leading: const Icon(Icons.devices_outlined),
                  title: Text(c.identityNoDevices),
                ),
              for (final (index, device) in paired.indexed) ...[
                if (index > 0)
                  const Divider(height: 1, indent: 14, endIndent: 14),
                ListTile(
                  contentPadding: const EdgeInsetsDirectional.only(
                    start: 14,
                    end: 6,
                  ),
                  leading: Icon(
                    device.shared
                        ? Icons.devices_outlined
                        : Icons.phone_android_outlined,
                  ),
                  title: Text(
                    device.shared
                        ? c.childSharedDevice(
                            device.id.characters.take(8).toString(),
                          )
                        : c.identityDeviceLabel(
                            device.id.characters.take(8).toString(),
                          ),
                  ),
                  subtitle: Text(
                    c.identityDeviceAdded(
                      dates.formatShortDate(device.createdAt.toLocal()),
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: c.identityRevoke,
                    icon: _revoking == device.id
                        ? const ActionSpinner(size: 20)
                        : const Icon(Icons.link_off_outlined),
                    onPressed: busy ? null : () => _revoke(device),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PairingCard extends StatefulWidget {
  const _PairingCard({super.key, required this.pairing});
  final Pairing pairing;

  @override
  State<_PairingCard> createState() => _PairingCardState();
}

class _PairingCardState extends State<_PairingCard> {
  Timer? _timer;
  bool _expired = false, _copied = false;

  @override
  void initState() {
    super.initState();
    final remaining = widget.pairing.expiry.difference(DateTime.now());
    _expired = remaining <= Duration.zero;
    if (!_expired) {
      _timer = Timer(remaining, () => setState(() => _expired = true));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.copy;
    final pairing = widget.pairing;
    final expires = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(pairing.expiry.toLocal()));
    return Panel(
      tinted: true,
      child: _expired
          ? StatusLabel(c.identityCodeExpired, Icons.timer_off_outlined)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        c.identityPairingCode,
                        style: context.type.titleMedium,
                      ),
                    ),
                    IconButton(
                      onPressed: () async {
                        if (!DateTime.now().isBefore(pairing.expiry)) return;
                        await Clipboard.setData(
                          ClipboardData(text: pairing.code),
                        );
                        if (mounted) setState(() => _copied = true);
                      },
                      icon: Icon(_copied ? Icons.check : Icons.copy_outlined),
                      tooltip: _copied ? c.identityCopied : c.identityCopy,
                    ),
                  ],
                ),
                SelectableText(
                  pairing.code,
                  style: context.type.bodyLarge?.copyWith(
                    fontFamily: 'monospace',
                  ),
                ),
                Text(c.identityPairOnDevice),
                Text(
                  '${c.identityExpires} $expires',
                  style: context.type.bodySmall,
                ),
              ],
            ),
    );
  }
}
