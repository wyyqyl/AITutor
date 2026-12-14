import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/ui/design.dart';

import 'identity_components.dart';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/settings/presentation/view_models/family_view_models.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:ai_tutor/features/auth/presentation/view_models/workspace_view_model.dart';

class WorkspaceSwitchControl extends ConsumerStatefulWidget {
  const WorkspaceSwitchControl({
    super.key,
    required this.session,
    this.compact = false,
    this.switchChild = false,
    this.child,
  });

  final IdentitySession session;
  final bool compact;
  final bool switchChild;
  final Widget? child;

  @override
  ConsumerState<WorkspaceSwitchControl> createState() =>
      _WorkspaceSwitchControlState();
}

class _WorkspaceSwitchControlState
    extends ConsumerState<WorkspaceSwitchControl> {
  bool _opening = false;

  Future<void> _switch() async {
    final session = widget.session;
    setState(() => _opening = true);
    try {
      bool? switched;
      if (session.workspaceIsParent == true || widget.switchChild) {
        switched = await showSelectableSheet<bool>(
          context: context,
          draggable: false,
          builder: (_) =>
              _PickChild(session: session, exclude: session.actor?.childId),
        );
      } else {
        final canUnlock = await ref
            .read(workspaceCommandsProvider(session))
            .canUnlock();
        if (!mounted) return;
        switched = canUnlock
            ? await showSelectableSheet<bool>(
                context: context,
                dismissible: false,
                builder: (_) => _PinDialog(session: session),
              )
            : false;
        if (switched == false) {
          await session.signOut(asChild: widget.switchChild);
        }
      }
      if (switched == true && mounted) {
        context.go(
          session.workspaceIsParent == true
              ? WorkspaceScreen.overview.path
              : WorkspaceScreen.today.path,
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(identityMessage(context, error))),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.session.actor == null) return const SizedBox.shrink();
    final copy = context.copy;
    if (widget.child != null) {
      return InkWell(onTap: _opening ? null : _switch, child: widget.child);
    }
    final label = widget.switchChild
        ? copy.childSwitch
        : widget.session.workspaceIsParent == true
        ? copy.workspaceToChild
        : copy.workspaceToParent;
    const icon = Icons.swap_horiz;
    if (widget.compact) {
      if (MediaQuery.sizeOf(context).width >=
          MediaQuery.textScalerOf(context).scale(350)) {
        return TextButton.icon(
          label: Text(label),
          icon: const Icon(icon),
          onPressed: _opening ? null : _switch,
        );
      }
      return IconButton(
        tooltip: label,
        icon: const Icon(icon),
        onPressed: _opening ? null : _switch,
      );
    }
    return ListTile(
      leading: const IconTile(icon),
      title: Text(label),

      enabled: !_opening,
      onTap: _opening ? null : _switch,
    );
  }
}

class WorkspaceAccountControls extends ConsumerWidget {
  const WorkspaceAccountControls({super.key, required this.session});

  final IdentitySession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = workspaceOptionsProvider(session);
    final options = ref.watch(provider);
    final copy = context.copy;
    return options.when(
      loading: () => const SizedBox.shrink(),
      error: (error, _) => IdentityLoadError(
        error: error,
        retry: () => ref.invalidate(provider),
      ),
      data: (value) => Column(
        children: [
          ListTile(
            leading: const IconTile(Icons.pin_outlined),
            title: Text(
              value.pinConfigured
                  ? copy.workspaceChangePin
                  : copy.workspaceSetPin,
            ),

            onTap: () async {
              final saved = await showSelectableSheet<bool>(
                context: context,
                dismissible: false,
                builder: (_) => _PinDialog(session: session, setup: true),
              );
              if (saved == true && context.mounted) {
                ref.invalidate(provider);
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(copy.workspacePinSaved)));
              }
            },
          ),
          if (value.canApprove)
            ListTile(
              leading: const IconTile(Icons.how_to_reg_outlined),
              title: Text(copy.workspaceRegistrations),

              onTap: () => showSelectableSheet<void>(
                context: context,
                dismissible: false,
                builder: (_) => _Registrations(session: session),
              ),
            ),
        ],
      ),
    );
  }
}

class _PickChild extends ConsumerStatefulWidget {
  const _PickChild({required this.session, this.exclude});

  final IdentitySession session;
  final String? exclude;

  @override
  ConsumerState<_PickChild> createState() => _PickChildState();
}

class _PickChildState extends ConsumerState<_PickChild> {
  String? _active;
  Object? _error;

  Future<void> _open(String id) async {
    setState(() {
      _active = id;
      _error = null;
    });
    try {
      await widget.session.switchToChild(id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _active = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    final provider = widget.session.workspaceIsParent == true
        ? familyChildrenProvider(widget.session)
        : workspaceChildrenProvider(widget.session);
    return PopScope(
      canPop: _active == null,
      child: SheetPanel(
        title: CloseSheetTitle(
          copy.workspaceChooseChild,
          enabled: _active == null,
        ),
        content: SelectionArea(
          child: ref
              .watch(provider)
              .when(
                loading: () => const LoadingSkeleton.rows(),
                error: (error, _) => IdentityLoadError(
                  error: error,
                  retry: () => ref.invalidate(provider),
                ),
                data: (all) {
                  final children = all.where(
                    (child) => child.enabled && child.id != widget.exclude,
                  );
                  return children.isEmpty
                      ? Text(copy.workspaceNoChildren)
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_error case final error?) _ActionError(error),
                            for (final child in children)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Wrap(
                                  spacing: 10,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(child.alias),
                                    Text(
                                      copy.identityGradeLabel(child.grade),
                                      style: context.type.bodySmall,
                                    ),
                                  ],
                                ),
                                trailing: _active == child.id
                                    ? const _BusyIndicator()
                                    : null,
                                onTap: _active == null
                                    ? () => _open(child.id)
                                    : null,
                              ),
                          ],
                        );
                },
              ),
        ),
      ),
    );
  }
}

class _PinDialog extends ConsumerStatefulWidget {
  const _PinDialog({required this.session, this.setup = false});

  final IdentitySession session;
  final bool setup;

  @override
  ConsumerState<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends ConsumerState<_PinDialog> {
  final _form = GlobalKey<FormState>();
  final _pin = TextEditingController();
  Object? _error;
  bool _busy = false;
  bool _visible = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.setup) {
        await ref
            .read(workspaceCommandsProvider(widget.session))
            .setPin(_pin.text);
      } else {
        await widget.session.unlockParent(_pin.text);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on IdentityFailure catch (error) {
      if (!mounted) return;
      if (error.code == 'AUTH_REQUIRED' ||
          (widget.setup && !widget.session.canManageChildren)) {
        Navigator.of(context).pop();
      } else {
        setState(() => _error = error);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) {
        _pin.clear();
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    return SheetPanel(
      title: Text(widget.setup ? copy.workspaceSetPin : copy.workspaceUnlock),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            if (widget.setup) Text(copy.workspacePinHelp),
            TextFormField(
              controller: _pin,
              autofocus: true,
              enabled: !_busy,
              obscureText: !_visible,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              onFieldSubmitted: (_) => _submit(),
              validator: (value) =>
                  value?.length == 6 ? null : copy.workspacePinLength,
              decoration: InputDecoration(
                labelText: copy.workspacePinLabel,
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _visible = !_visible),
                  tooltip: _visible
                      ? copy.identityHidePassword
                      : copy.identityShowPassword,
                  icon: Icon(
                    _visible
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
              ),
            ),
            if (_error case final error?) _ActionError(error),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        if (!widget.setup)
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            child: Text(copy.workspaceSignInInstead),
          ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: ActionLabel(
            widget.setup ? copy.workspaceSavePin : copy.workspaceUnlockAction,
            busy: _busy,
          ),
        ),
      ],
    );
  }
}

class _Registrations extends ConsumerStatefulWidget {
  const _Registrations({required this.session});

  final IdentitySession session;

  @override
  ConsumerState<_Registrations> createState() => _RegistrationsState();
}

class _RegistrationsState extends ConsumerState<_Registrations> {
  String? _approving;
  Object? _error;

  Future<void> _approve(String id) async {
    setState(() {
      _approving = id;
      _error = null;
    });
    try {
      await ref.read(workspaceCommandsProvider(widget.session)).approve(id);
      if (mounted) ref.invalidate(parentAccessRequestsProvider(widget.session));
    } on IdentityFailure catch (error) {
      if (!mounted) return;
      if (error.code == 'AUTH_REQUIRED' || !widget.session.canManageChildren) {
        Navigator.of(context).pop();
      } else {
        setState(() => _error = error);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _approving = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.copy;
    final provider = parentAccessRequestsProvider(widget.session);
    return SheetPanel(
      title: Text(copy.workspaceRegistrations),
      content: ref
          .watch(provider)
          .when(
            loading: () => const LoadingSkeleton.rows(),
            error: (error, _) => IdentityLoadError(
              error: error,
              retry: () => ref.invalidate(provider),
            ),
            data: (requests) => requests.isEmpty
                ? Text(copy.workspaceNoRegistrations)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_error case final error?) _ActionError(error),
                      for (final request in requests)
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(request.email),
                            TextButton(
                              onPressed: _approving == null
                                  ? () => _approve(request.id)
                                  : null,
                              child: _approving == request.id
                                  ? const _BusyIndicator()
                                  : Text(copy.workspaceApprove),
                            ),
                          ],
                        ),
                    ],
                  ),
          ),
      actions: [
        TextButton(
          onPressed: _approving == null
              ? () => Navigator.of(context).pop()
              : null,
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }
}

class _ActionError extends StatelessWidget {
  const _ActionError(this.error);

  final Object error;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      identityMessage(context, error),
      style: TextStyle(color: context.color.error),
    ),
  );
}

class _BusyIndicator extends StatelessWidget {
  const _BusyIndicator();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 16,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}
