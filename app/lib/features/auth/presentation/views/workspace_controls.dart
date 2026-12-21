import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:ai_tutor/features/settings/presentation/views/family_access_page.dart';
import 'package:ai_tutor/features/settings/presentation/view_models/family_access_view_model.dart';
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
        switched = await showWorkspaceDialog<bool>(
          context: context,
          builder: (_) =>
              _PickChild(session: session, exclude: session.actor?.childId),
        );
      } else {
        final canUnlock = await ref
            .read(workspaceCommandsProvider(session))
            .canUnlock();
        if (!mounted) return;
        switched = canUnlock
            ? await showWorkspaceDialog<bool>(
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
              final saved = await showWorkspaceDialog<bool>(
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
          if (ref.watch(workspaceCommandsProvider(session)).passwordLinkEmail
              case final email?)
            ListTile(
              leading: const IconTile(Icons.password_outlined),
              title: Text(copy.identityAddPassword),
              onTap: () async {
                final added = await showWorkspaceDialog<bool>(
                  context: context,
                  dismissible: false,
                  builder: (_) => _AddPassword(session: session, email: email),
                );
                if (added == true && context.mounted) {
                  ref.invalidate(provider);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(copy.identityPasswordLinked)),
                  );
                }
              },
            ),
          if (value.canApprove)
            ListTile(
              leading: const IconTile(Icons.how_to_reg_outlined),
              title: Text(copy.workspaceRegistrations),
              onTap: () => showWorkspaceDialog<void>(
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

class _AddPassword extends HookConsumerWidget {
  const _AddPassword({required this.session, required this.email});
  final IdentitySession session;
  final String email;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = context.copy;
    final password = useTextEditingController();
    final confirm = useTextEditingController();
    final busy = useState(false);
    final error = useState<String?>(null);
    Future<void> save() async {
      if (busy.value) return;
      if (password.text.isEmpty || password.text != confirm.text) {
        error.value = copy.identityPasswordMismatch;
        return;
      }
      busy.value = true;
      error.value = null;
      try {
        await ref
            .read(workspaceCommandsProvider(session))
            .addPassword(password.text);
        if (context.mounted) Navigator.pop(context, true);
      } catch (failure) {
        if (context.mounted) {
          error.value = identityMessage(context, failure);
          busy.value = false;
        }
      }
    }

    return PopScope(
      canPop: !busy.value,
      child: SheetPanel(
        title: CloseSheetTitle(copy.identityAddPassword, enabled: !busy.value),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(email),
            for (final field in [password, confirm])
              TextField(
                enabled: !busy.value,
                controller: field,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                textInputAction: field == password
                    ? TextInputAction.next
                    : TextInputAction.done,
                onSubmitted: field == password ? null : (_) => save(),
                decoration: InputDecoration(
                  labelText: field == password
                      ? copy.identityPassword
                      : copy.identityConfirmPassword,
                ),
              ),
            if (error.value case final message?)
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: TextStyle(color: context.color.error),
                ),
              ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: busy.value ? null : save,
            child: ActionLabel(copy.identityAddPassword, busy: busy.value),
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
    final pending = ref.watch(provider);
    final accessProvider = familyAccessViewModelProvider(widget.session);
    final access = ref.watch(accessProvider);
    final profiles = ref.watch(familyChildrenProvider(widget.session));
    final children = profiles.value;
    final invited = access.value?.invitations.map((i) => i.email).toSet() ?? {};
    return SheetPanel(
      title: Text(copy.workspaceRegistrations),
      content: pending.when(
        skipLoadingOnRefresh: false,
        loading: () => const LoadingSkeleton.rows(),
        error: (error, _) => IdentityLoadError(
          error: error,
          retry: () => ref.invalidate(provider),
        ),
        data: (requests) => requests.isEmpty
            ? Text(copy.workspaceNoRegistrations)
            : Column(
                spacing: 12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error case final error?) _ActionError(error),
                  if (profiles.hasError || access.hasError)
                    IdentityLoadError(
                      error: profiles.error ?? access.error!,
                      retry: () {
                        ref.invalidate(accessProvider);
                        ref.invalidate(familyChildrenProvider(widget.session));
                      },
                    )
                  else if (children != null && children.isEmpty)
                    Text(copy.familyAddChildFirst),
                  for (final request in requests)
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 8,
                        children: [
                          Text(request.email, style: context.type.titleMedium),
                          Text(
                            MaterialLocalizations.of(
                              context,
                            ).formatMediumDate(request.requestedAt.toLocal()),
                          ),
                          if (invited.contains(request.email.toLowerCase()))
                            Text(copy.workspaceInvited)
                          else
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                FilledButton.tonal(
                                  onPressed:
                                      _approving != null ||
                                          children == null ||
                                          children.isEmpty ||
                                          !access.hasValue ||
                                          access.isLoading
                                      ? null
                                      : () => showParentAccessEditor(
                                          context,
                                          ref.read(accessProvider.notifier),
                                          children,
                                          email: request.email,
                                        ),
                                  child: Text(copy.workspaceInvite),
                                ),
                                OutlinedButton(
                                  onPressed: _approving == null
                                      ? () => _approve(request.id)
                                      : null,
                                  child: ActionLabel(
                                    copy.workspaceApprove,
                                    busy: _approving == request.id,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _approving != null || pending.isLoading
              ? null
              : () {
                  setState(() => _error = null);
                  ref.invalidate(provider);
                  ref.invalidate(accessProvider);
                },
          icon: const Icon(Icons.refresh),
          label: Text(copy.workspaceRefresh),
        ),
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
