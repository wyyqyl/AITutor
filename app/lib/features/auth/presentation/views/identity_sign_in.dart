import 'package:flutter/foundation.dart';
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
    final code = useTextEditingController();
    useListenable(code);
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
      code: code,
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
    if (code.length != 8) return Future.value();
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
    final form = Padding(
      padding: EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          if (state.busy && !session.connected)
            const LoadingSkeleton.form()
          else if (invitation != null && session.actor != null)
            ..._signedInInvitation(context)
          else
            ..._entry(context),
          if (kIsWeb && session.connected && !registering.value)
            Text(
              context.copy.identityPersistent,
              style: context.type.bodySmall?.copyWith(
                color: context.color.onSurfaceVariant,
              ),
            ),
          if (!session.connected && !state.busy)
            OutlinedButton(
              onPressed: model.connect,
              child: Text(context.copy.retry),
            ),
        ],
      ),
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
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 896),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final card = Panel(padding: EdgeInsets.zero, child: form);
                  if (constraints.maxWidth < 780) {
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 448),
                        child: card,
                      ),
                    );
                  }
                  return Row(
                    spacing: 44,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(32),
                          child: const Image(
                            image: readingArt,
                            fit: BoxFit.cover,
                            excludeFromSemantics: true,
                          ),
                        ),
                      ),
                      Expanded(child: card),
                    ],
                  );
                },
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
      if (state.failure != null)
        _errorMessage(context)
      else if (invitation != null && state.notice == null)
        Text(copy.familyInviteMatchAccount),
      if (state.notice case final notice?)
        Semantics(
          liveRegion: true,
          child: Text(switch (notice) {
            SignInNotice.resetSent => copy.identityResetReady,
            SignInNotice.verificationSent => copy.identityVerificationSent,
            SignInNotice.alreadyVerified => copy.identityAlreadyVerified,
            SignInNotice.verifyEmail =>
              invitation == null
                  ? copy.identityVerifyNewAccount
                  : copy.familyVerifyInvitation,
          }),
        ),
      if (parent) ...[
        if (model.verificationEmail case final email? when !create) ...[
          Text(email, style: context.type.titleSmall),
          TextButton(
            onPressed: _enabled ? model.resendVerification : null,
            child: ActionLabel(
              copy.identityResendVerification,
              busy: state.action == EntryAction.resendVerification,
            ),
          ),
        ],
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
          type: TextInputType.number,
          secret: true,
          onSubmit: _pair,
        ),
      FilledButton(
        onPressed: !_enabled || (!parent && _code.text.length != 8)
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
    Widget? suffix,
    Future<void> Function()? onSubmit,
  }) => TextField(
    key: ObjectKey(controller),
    controller: controller,
    onChanged: controller == _email && model.verificationEmail != null
        ? (_) => model.choose(EntryRole.parent)
        : null,
    enabled: _enabled,
    keyboardType: type,
    inputFormatters: controller == _code
        ? [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(8),
          ]
        : null,
    textInputAction:
        inputAction ?? (onSubmit == null ? null : TextInputAction.done),
    onSubmitted: onSubmit == null || !_enabled ? null : (_) => onSubmit(),
    obscureText: secret && obscured,
    autocorrect: !secret,
    enableSuggestions: !secret,
    enableIMEPersonalizedLearning: !secret,
    decoration: InputDecoration(labelText: label, suffixIcon: suffix),
  );
}
