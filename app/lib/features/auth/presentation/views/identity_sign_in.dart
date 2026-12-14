import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:ai_tutor/core/navigation/paths.dart';
import 'package:ai_tutor/core/ui/design.dart';

import 'identity_components.dart';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/auth/presentation/view_models/sign_in_view_model.dart';

class IdentitySignIn extends HookConsumerWidget {
  const IdentitySignIn({
    super.key,
    required this.session,
    required this.startAsChild,
    this.invitation,
  });
  final IdentitySession session;
  final bool startAsChild;
  final String? invitation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useListenable(session);
    final provider = signInViewModelProvider(session, startAsChild);
    ref.listen(provider, (before, after) {
      if (after.invitationAccepted && before?.invitationAccepted != true) {
        context.go(identitySignInPath);
      }
    });
    return _EntryForm(
      session: session,
      state: ref.watch(provider),
      model: ref.read(provider.notifier),
      email: useTextEditingController(),
      password: useTextEditingController(),
      code: useTextEditingController(),
      showPassword: useState(false),
      registering: useState(false),
      invitation: invitation,
    );
  }
}

class _EntryForm extends StatelessWidget {
  const _EntryForm({
    required this.session,
    required this.state,
    required this.model,
    required this._email,
    required this._password,
    required this._code,
    required this.showPassword,
    required this.registering,
    this.invitation,
  });

  final IdentitySession session;
  final SignInState state;
  final SignInViewModel model;
  final TextEditingController _email, _password, _code;
  final ValueNotifier<bool> showPassword, registering;
  final String? invitation;

  bool get _enabled => session.connected && state.idle;

  void _selectEntryRole(EntryRole role) {
    if (state.role == role) return;
    _email.clear();
    _changeForm(role);
  }

  void _changeForm(EntryRole role, {bool create = false}) {
    _endEditing();
    registering.value = create;
    showPassword.value = false;
    _password.clear();
    _code.clear();
    model.choose(role);
  }

  void _endEditing() {
    FocusManager.instance.primaryFocus?.unfocus();
    TextInput.finishAutofillContext(shouldSave: false);
  }

  Future<void> _signIn() {
    final email = _email.text.trim(), password = _password.text;
    _endEditing();
    showPassword.value = false;
    _password.clear();
    return model.signIn(email, password, invitation: invitation);
  }

  Future<void> _pair() {
    final code = _code.text.trim();
    _endEditing();
    _code.clear();
    return model.pair(code);
  }

  Future<void> _createAccount(BuildContext context) async {
    _endEditing();
    showPassword.value = false;
    if (await model.createAccount(_email.text.trim(), _password.text) &&
        context.mounted) {
      _password.clear();
      registering.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final form = Padding(
      padding: EdgeInsets.all(wide ? 40 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: 14,
        children: [
          if (state.busy && !session.connected)
            const LoadingSkeleton.form()
          else if (invitation != null && session.actor != null)
            ..._signedInInvitation(context)
          else
            ..._entry(context),
          if (!session.connected && !state.busy)
            OutlinedButton(
              onPressed: model.connect,
              child: Text(context.copy.retry),
            ),
        ],
      ),
    );
    const illustration = Image(
      image: readingArt,
      fit: BoxFit.cover,
      alignment: Alignment(0, .12),
      excludeFromSemantics: true,
    );
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: Colors.transparent,
        title: const TutorBrand(),
        actions: const [IdentityDisplayActions(), SizedBox(width: 8)],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(14, 10, 14, wide ? 56 : 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 1040 : 464),
              child: Material(
                color: context.color.surface,
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: context.color.outlineVariant),
                  borderRadius: BorderRadius.circular(24),
                ),
                clipBehavior: Clip.antiAlias,
                child: wide
                    ? Stack(
                        children: [
                          const Positioned.fill(
                            right: 460,
                            child: illustration,
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: SizedBox(
                              width: 460,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 580,
                                ),
                                child: Center(child: form),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const AspectRatio(
                            aspectRatio: 2.45,
                            child: illustration,
                          ),
                          form,
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _signedInInvitation(BuildContext context) => [
    Text(context.copy.familyInviteHeading, style: context.type.headlineSmall),
    Text(context.copy.familyInviteSwitchAccount),
    FilledButton(
      onPressed: () => session.signOut(),
      child: Text(context.copy.identitySignOut),
    ),
    TextButton(
      onPressed: () => context.go(identitySignInPath),
      child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
    ),
  ];

  Widget _errorMessage(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      identityMessage(context, IdentityFailure(state.failure!)),
      style: TextStyle(color: context.color.error),
    ),
  );

  List<Widget> _entry(BuildContext context) {
    final copy = context.copy;
    final parent = state.role == EntryRole.parent;
    final create = parent && registering.value;
    final showRoleIcons = MediaQuery.textScalerOf(context).scale(14) < 24;
    return [
      if (invitation == null)
        SegmentedButton<EntryRole>(
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            side: WidgetStatePropertyAll(
              BorderSide(color: context.color.outlineVariant),
            ),
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? context.color.primary
                  : context.color.surface,
            ),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? context.color.onPrimary
                  : context.color.onSurfaceVariant,
            ),
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          segments: [
            ButtonSegment(
              value: EntryRole.parent,
              label: Text(copy.identityParentRole),
              icon: showRoleIcons ? const Icon(Icons.person_outline) : null,
            ),
            ButtonSegment(
              value: EntryRole.child,
              label: Text(copy.identityChildRole),
              icon: showRoleIcons ? const Icon(Icons.school_outlined) : null,
            ),
          ],
          selected: {state.role},
          onSelectionChanged: !state.idle
              ? null
              : (selected) => _selectEntryRole(selected.single),
        ),
      Semantics(
        header: true,
        child: Text(
          create
              ? copy.identityCreateAccount
              : invitation != null
              ? copy.familyInviteHeading
              : parent
              ? copy.identityParentHeading
              : copy.identityChildHeading,
          style: context.type.headlineMedium,
        ),
      ),
      if (invitation != null) Text(copy.familyInviteMatchAccount),
      if (state.failure != null) _errorMessage(context),
      if (state.notice case final notice?)
        Semantics(
          liveRegion: true,
          child: Text(switch (notice) {
            SignInNotice.resetSent => copy.identityResetReady,
            SignInNotice.verifyEmail => copy.identityVerifyNewAccount,
          }),
        ),
      if (parent) ...[
        if (!create) ...[
          _googleButton(context),
          LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * 0.65,
                    ),
                    child: Text(
                      copy.identityOrEmail,
                      style: context.type.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const Expanded(child: Divider()),
              ],
            ),
          ),
        ],
        _field(
          copy.identityEmail,
          _email,
          type: TextInputType.emailAddress,
          inputAction: TextInputAction.next,
        ),
        _field(
          copy.identityPassword,
          _password,
          secret: true,
          obscured: !showPassword.value,
          onSubmit: create ? () => _createAccount(context) : _signIn,
          suffix: IconButton(
            tooltip: showPassword.value
                ? copy.identityHidePassword
                : copy.identityShowPassword,
            onPressed: !_enabled
                ? null
                : () => showPassword.value = !showPassword.value,
            icon: Icon(
              showPassword.value
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
          ),
        ),
      ] else
        _field(
          copy.identityPairingCode,
          _code,
          secret: true,
          helper: copy.identityPairingHelp,
          onSubmit: _pair,
        ),
      FilledButton(
        onPressed: !_enabled
            ? null
            : create
            ? () => _createAccount(context)
            : parent
            ? _signIn
            : _pair,
        child: ActionLabel(
          create
              ? copy.identityCreateAccount
              : parent
              ? copy.identityParentSignIn
              : copy.identityPairDevice,
          busy:
              state.action == EntryAction.signIn ||
              state.action == EntryAction.register,
        ),
      ),
      if (create)
        TextButton(
          onPressed: _enabled ? () => _changeForm(EntryRole.parent) : null,
          child: Text(copy.identityParentSignIn),
        )
      else if (parent)
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            TextButton(
              onPressed: _enabled
                  ? () => _changeForm(EntryRole.parent, create: true)
                  : null,
              child: Text(copy.identityCreateAccount),
            ),
            TextButton(
              onPressed: !_enabled
                  ? null
                  : () => model.resetPassword(_email.text.trim()),
              child: ActionLabel(
                copy.identityForgotPassword,
                busy: state.action == EntryAction.resetPassword,
              ),
            ),
          ],
        ),
    ];
  }

  Widget _googleButton(BuildContext context) {
    final waiting = state.googlePending;
    final label = context.copy.identityGoogle;
    if (!waiting) {
      return OutlinedButton(
        onPressed: _enabled
            ? () {
                _endEditing();
                model.google(invitation: invitation);
              }
            : null,
        style: OutlinedButton.styleFrom(
          backgroundColor: context.color.surface,
          foregroundColor: context.color.onSurface,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 8,
          children: [
            const Icon(Icons.account_circle_outlined, size: 21),
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        ),
      );
    }
    return Panel(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 4, 0),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: [
                SizedBox.square(
                  dimension: 21,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    backgroundColor: context.color.outlineVariant,
                    semanticsLabel: context.copy.identityGoogleSigningIn,
                  ),
                ),
                Flexible(child: Text(label, style: context.type.labelLarge)),
              ],
            ),
          ),
          TextButton(
            onPressed: model.cancelGoogle,
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
        ],
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    TextInputType? type,
    bool secret = false,
    bool obscured = true,
    TextInputAction? inputAction,
    String? hint,
    String? helper,
    Widget? suffix,
    Future<void> Function()? onSubmit,
  }) => TextField(
    key: ObjectKey(controller),
    controller: controller,
    enabled: _enabled,
    keyboardType: type,
    textInputAction:
        inputAction ?? (onSubmit == null ? null : TextInputAction.done),
    onSubmitted: onSubmit == null || !_enabled ? null : (_) => onSubmit(),
    obscureText: secret && obscured,
    autocorrect: !secret,
    enableSuggestions: !secret,
    enableIMEPersonalizedLearning: !secret,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 3,
      suffixIcon: suffix,
    ),
  );
}
