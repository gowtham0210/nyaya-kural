import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/nav.dart';
import '../../app/routes.dart';
import '../../core/constants/assets.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/feedback.dart';
import '../../core/widgets/media.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/sym.dart';
import '../../data/remote/backend_auth.dart';
import '../../state/app_state.dart';
import 'password_rules.dart';

/// The rules for a new password, shown under the field (not inside it, where they would be cut off).
class _PasswordRules extends StatelessWidget {
  const _PasswordRules();

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('password-rules'),
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
    child: Text(
      passwordRulesText,
      style: AppText.small(color: context.p.muted, w: FontWeight.w400),
    ),
  );
}

final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _phoneRe = RegExp(r'^[6-9]\d{9}$');

/// The 10 digits of an Indian mobile number typed in any common form (spaces, +91, 91), or null.
String? _phoneDigits(String v) {
  final d = v.replaceAll(RegExp(r'[\s+-]'), '');
  final ten = d.length == 12 && d.startsWith('91') ? d.substring(2) : d;
  return _phoneRe.hasMatch(ten) ? ten : null;
}

/// The backend identifies an account by email only, so a mobile-number account is stored under this address. The
/// backend refuses a second account with the same email, which is what keeps one account per mobile number. The
/// `.invalid` domain can never be a real mailbox, so it cannot clash with anyone's real email.
String phoneAccountEmail(String tenDigits) => '91$tenDigits@phone.invalid';

/// A mobile-number sign-up waiting for its one-time code.
class PhoneSignup {
  const PhoneSignup({required this.phone, required this.name, required this.password});
  final String phone;
  final String name;
  final String password;
}

/// The placeholder one-time code accepted until an SMS provider is connected.
const demoOtp = '123456';

bool _validIdentity(String v) => _emailRe.hasMatch(v.trim()) || _phoneRe.hasMatch(v.replaceAll(RegExp(r'[\s+-]|^91'), ''));

class _AuthFrame extends StatelessWidget {
  const _AuthFrame({required this.title, required this.subtitle, required this.children, this.owl = Img.owlWave});
  final String title;
  final String subtitle;
  final List<Widget> children;
  final String owl;

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 0, 0),
                child: RoundIconButton(
                  'arrow_back',
                  label: 'Back',
                  color: p.ink,
                  onTap: () => context.canPop() ? context.pop() : context.go(R.welcome),
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Pic(owl, size: 84),
                    const SizedBox(height: 8),
                    Text(title, style: AppText.h1(color: p.ink)),
                    const SizedBox(height: 6),
                    Text(subtitle, style: AppText.bodyText(color: p.muted)),
                    const SizedBox(height: 22),
                    ...children,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _orDivider(BuildContext context) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 16),
  child: Row(
    children: [
      Expanded(child: Divider(color: context.p.border)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text('or', style: AppText.caption(color: context.p.muted)),
      ),
      Expanded(child: Divider(color: context.p.border)),
    ],
  ),
);

/// After signing in, bring this device's profile in line with the account (new device, or edits made elsewhere).
Future<void> _pullProfile(WidgetRef ref) async {
  final r = await BackendAuth.instance.call('GET', '/me');
  final d = r.data;
  if (r.status != 200 || d is! Map) return;
  // The server's profile replaces what is shown, empty fields included (nothing of the demo profile is kept).
  ref.read(userProvider.notifier).adoptServerProfile(d.cast<String, dynamic>());
}

void _completeSignIn(BuildContext context, WidgetRef ref) {
  ref.read(settingsProvider.notifier).update((s) => s.copyWith(signedIn: true, onboarded: true));
  context.go(R.home);
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInState();
}

class _SignInState extends ConsumerState<SignInScreen> {
  final id = TextEditingController();
  final pw = TextEditingController();
  bool hide = true, busy = false;
  String? idErr, pwErr;

  @override
  void dispose() {
    id.dispose();
    pw.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      idErr = _validIdentity(id.text) ? null : 'Enter a valid email or 10-digit mobile number';
      pwErr = pw.text.length >= 6 ? null : 'Password must be at least 6 characters';
    });
    if (idErr != null || pwErr != null) return;
    final typed = id.text.trim();
    final phone = _emailRe.hasMatch(typed) ? null : _phoneDigits(typed);
    final email = phone != null ? phoneAccountEmail(phone) : typed;
    setState(() => busy = true);
    final err = await BackendAuth.instance.signIn(email, pw.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        busy = false;
        pwErr = err.message;
      });
      return;
    }
    ref.read(userProvider.notifier).startAccount(email: phone != null ? '' : email);
    await _pullProfile(ref);
    if (!mounted) return;
    _completeSignIn(context, ref);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return _AuthFrame(
      title: 'Welcome back',
      subtitle: 'Sign in to keep your streak, XP and league place.',
      children: [
        AppField(
          controller: id,
          label: 'Email or mobile number',
          hint: 'you@example.com',
          icon: 'mail',
          keyboard: TextInputType.emailAddress,
          error: idErr,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 14),
        AppField(
          controller: pw,
          label: 'Password',
          hint: 'At least 6 characters',
          icon: 'lock',
          obscure: hide,
          error: pwErr,
          onSubmitted: (_) => _submit(),
          suffix: RoundIconButton(
            hide ? 'visibility' : 'visibility_off',
            label: hide ? 'Show password' : 'Hide password',
            size: 20,
            onTap: () => setState(() => hide = !hide),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextLink('Forgot password?', onTap: () => context.push(R.forgot)),
        ),
        const SizedBox(height: 6),
        AppButton(busy ? 'Signing in…' : 'Sign in', onPressed: busy ? null : _submit),
        _orDivider(context),
        const SizedBox(height: 8),
        AppButton(
          'Sign in with OTP',
          kind: BtnKind.outline,
          height: 52,
          icon: 'sms',
          onPressed: () {
            if (ref.read(noDemoDataProvider)) {
              showToast(context, 'Enter your mobile number and password above to sign in.', icon: 'info');
              return;
            }
            context.push(R.otp, extra: '+91 98765 43210');
          },
        ),
        const SizedBox(height: 12),
        Center(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('New here?', style: AppText.small(color: p.muted)),
              TextLink('Create an account', onTap: () => context.push(R.signUp)),
            ],
          ),
        ),
      ],
    );
  }
}

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key, this.mode});
  final String? mode;

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpState();
}

class _SignUpState extends ConsumerState<SignUpScreen> {
  final name = TextEditingController();
  final id = TextEditingController();
  final pw = TextEditingController();
  bool agree = true, hide = true, busy = false;
  String? nameErr, idErr, pwErr;

  @override
  void dispose() {
    name.dispose();
    id.dispose();
    pw.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      nameErr = name.text.trim().length >= 2 ? null : 'Enter your name';
      idErr = _validIdentity(id.text) ? null : 'Enter a valid email or 10-digit mobile number';
      pwErr = passwordProblem(pw.text);
    });
    if (nameErr != null || idErr != null || pwErr != null) return;
    if (!agree) {
      showToast(context, 'Please accept the Terms and Privacy Policy', icon: 'info');
      return;
    }
    final handle = '@${name.text.trim().toLowerCase().replaceAll(' ', '.')}';
    final email = id.text.trim();
    if (_emailRe.hasMatch(email)) {
      // A real account on the server. A guest account made earlier on this install is upgraded, so nothing is lost.
      setState(() => busy = true);
      final auth = BackendAuth.instance;
      final err = auth.signedIn && auth.isAnonymous
          ? await auth.upgradeGuest(email, pw.text)
          : await auth.register(email, pw.text, name: name.text.trim());
      if (!mounted) return;
      setState(() {
        busy = false;
        if (err != null) {
          if (err.code == 'EMAIL_ALREADY_REGISTERED') {
            idErr = err.message;
          } else {
            pwErr = err.message;
          }
        }
      });
      if (err != null) return;
      // A new account starts empty, then its profile is read back from the server, just as after signing in.
      final users = ref.read(userProvider.notifier);
      users.startAccount(name: name.text.trim(), email: email);
      await _pullProfile(ref);
      if (!mounted) return;
      // Anything the server does not hold yet (an upgraded guest has no name; no handle is assigned) is the learner's own
      // input, so it is uploaded by the profile sync.
      if (ref.read(userProvider).name == UserNotifier.defaultName) users.edit(name: name.text.trim());
      if (ref.read(userProvider).handle.isEmpty) users.edit(handle: handle);
      context.push(R.reminders);
      return;
    }
    final digits = _phoneDigits(id.text);
    if (digits != null && ref.read(noDemoDataProvider)) {
      // Production: the code is checked first, then the account is created (see OtpScreen).
      context.push(
        R.otp,
        extra: PhoneSignup(phone: digits, name: name.text.trim(), password: pw.text),
      );
      return;
    }
    ref.read(userProvider.notifier).edit(name: name.text.trim(), handle: handle);
    if (digits != null) {
      context.push(R.otp, extra: '+91 ${id.text.trim()}');
    } else {
      context.push(R.reminders);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    final phone = widget.mode == 'phone';
    return _AuthFrame(
      title: 'Create your account',
      subtitle: 'Save your progress and join a league.',
      owl: Img.owlPoint,
      children: [
        AppField(
          controller: name,
          label: 'Your name',
          hint: 'Aarav Sharma',
          icon: 'person',
          error: nameErr,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 14),
        AppField(
          controller: id,
          label: phone ? 'Mobile number' : 'Email or mobile number',
          hint: phone ? '98765 43210' : 'you@example.com',
          icon: phone ? 'call' : 'mail',
          keyboard: phone ? TextInputType.phone : TextInputType.emailAddress,
          prefixText: phone ? '+91' : null,
          error: idErr,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 14),
        AppField(
          controller: pw,
          label: 'Password',
          hint: 'Create a password',
          icon: 'lock',
          obscure: hide,
          error: pwErr,
          suffix: RoundIconButton(
            hide ? 'visibility' : 'visibility_off',
            label: hide ? 'Show password' : 'Hide password',
            size: 20,
            onTap: () => setState(() => hide = !hide),
          ),
        ),
        const _PasswordRules(),
        const SizedBox(height: 12),
        Pressable(
          onTap: () => setState(() => agree = !agree),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: agree ? p.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: agree ? p.primary : p.outline, width: 2),
                ),
                child: agree ? const Sym('check', size: 16, color: Colors.white) : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text('I agree to the Terms and Privacy Policy', style: AppText.small(color: p.muted)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        AppButton(busy ? 'Creating account…' : 'Create account', onPressed: busy ? null : _submit),
        const SizedBox(height: 6),
        Center(child: TextLink('I already have an account', onTap: () => context.pushReplacement(R.signIn))),
      ],
    );
  }
}

/// OTP entry. Any 6 digits are accepted in this frontend build; "123456" is shown as the hint.
class OtpScreen extends ConsumerStatefulWidget {
  const OtpScreen({super.key, required this.phone, this.signup});
  final String phone;

  /// Set for a real mobile-number sign-up: the account is created once the code is accepted.
  final PhoneSignup? signup;

  @override
  ConsumerState<OtpScreen> createState() => _OtpState();
}

class _OtpState extends ConsumerState<OtpScreen> {
  final ctrl = TextEditingController();
  final focus = FocusNode();
  int left = 30;
  Timer? _t;
  String? err;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    left = 30;
    _t?.cancel();
    _t = Timer.periodic(const Duration(seconds: 1), (t) {
      if (left <= 0) return t.cancel();
      setState(() => left--);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    ctrl.dispose();
    focus.dispose();
    super.dispose();
  }

  bool _busy = false;

  Future<void> _verifyAndRegister(PhoneSignup su) async {
    if (ctrl.text != demoOtp) {
      setState(() => err = 'That code is not right. Try again.');
      return;
    }
    setState(() => _busy = true);
    final auth = BackendAuth.instance;
    final email = phoneAccountEmail(su.phone);
    final failure = auth.signedIn && auth.isAnonymous
        ? await auth.upgradeGuest(email, su.password)
        : await auth.register(email, su.password, name: su.name);
    if (!mounted) return;
    if (failure != null) {
      setState(() {
        _busy = false;
        err = failure.code == 'EMAIL_ALREADY_REGISTERED' ? 'This mobile number is already registered. Sign in instead.' : failure.message;
      });
      return;
    }
    final users = ref.read(userProvider.notifier);
    users.startAccount(name: su.name);
    await _pullProfile(ref);
    if (!mounted) return;
    // The server holds no name or number for a brand-new phone account yet: they are the learner's own input and are
    // uploaded by the profile sync.
    users.edit(phone: '+91 ${su.phone}');
    if (ref.read(userProvider).name == UserNotifier.defaultName) users.edit(name: su.name);
    if (ref.read(userProvider).handle.isEmpty) users.edit(handle: '@${su.name.toLowerCase().replaceAll(' ', '.')}');
    setState(() => _busy = false);
    context.push(R.reminders);
  }

  void _verify() {
    final su = widget.signup;
    if (su != null) {
      if (!_busy) _verifyAndRegister(su);
      return;
    }
    if (ref.read(noDemoDataProvider)) {
      setState(() => err = 'Phone sign-in is not available yet. Use your email and password.');
      return;
    }
    if (ctrl.text.length < 6) {
      setState(() => err = 'Enter the 6-digit code');
      return;
    }
    final s = ref.read(settingsProvider);
    if (s.onboarded) {
      _completeSignIn(context, ref);
    } else {
      ref.read(settingsProvider.notifier).update((x) => x.copyWith(signedIn: true));
      context.push(R.reminders);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    return _AuthFrame(
      title: 'Enter the code',
      subtitle: widget.signup != null
          ? 'We sent a 6-digit code to +91 ${widget.signup!.phone}. (Demo code: $demoOtp)'
          : 'We sent a 6-digit code to ${widget.phone}. (Demo: use 123456 or any 6 digits.)',
      owl: Img.owlThink,
      children: [
        GestureDetector(
          onTap: focus.requestFocus,
          child: Stack(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < 6; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 46,
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: err != null ? AppColors.wrong : (ctrl.text.length == i ? p.primary : p.border),
                          width: ctrl.text.length == i ? 2 : 1.5,
                        ),
                      ),
                      child: Text(i < ctrl.text.length ? ctrl.text[i] : '', style: AppText.heading(22, color: p.ink)),
                    ),
                ],
              ),
              Positioned.fill(
                child: Opacity(
                  opacity: 0.01,
                  child: TextField(
                    controller: ctrl,
                    focusNode: focus,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => setState(() => err = null),
                    decoration: const InputDecoration(border: InputBorder.none, counterText: ''),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (err != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(err!, style: AppText.caption(color: AppColors.wrongText)),
          ),
        const SizedBox(height: 24),
        AppButton(_busy ? 'Creating account…' : 'Verify and continue', onPressed: _busy ? null : _verify),
        const SizedBox(height: 8),
        Center(
          child: left > 0
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('Resend code in 0:${left.toString().padLeft(2, '0')}', style: AppText.small(color: p.muted)),
                )
              : TextLink(
                  'Resend code',
                  onTap: () {
                    _startTimer();
                    showToast(context, 'Code sent again', icon: 'sms');
                  },
                ),
        ),
      ],
    );
  }
}

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotState();
}

class _ForgotState extends State<ForgotPasswordScreen> {
  final id = TextEditingController();
  String? err;
  bool sent = false, busy = false;

  @override
  void dispose() {
    id.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.p;
    if (sent) {
      return _AuthFrame(
        title: 'Check your inbox',
        subtitle: 'If an account exists for ${id.text.trim()}, a reset link is on its way. It works for 30 minutes.',
        owl: Img.owlCelebrate,
        children: [
          Center(child: TextLink('Back to sign in', onTap: () => context.popOrGo(R.signIn))),
          Center(
            child: TextLink('Use a different email', color: p.muted, onTap: () => setState(() => sent = false)),
          ),
        ],
      );
    }
    return _AuthFrame(
      title: 'Forgot password?',
      subtitle: "Enter your email or mobile number and we'll send a reset link.",
      owl: Img.owlThink,
      children: [
        AppField(
          controller: id,
          label: 'Email or mobile number',
          hint: 'you@example.com',
          icon: 'mail',
          keyboard: TextInputType.emailAddress,
          error: err,
          onSubmitted: (_) => _send(),
        ),
        const SizedBox(height: 18),
        AppButton(busy ? 'Sending…' : 'Send reset link', onPressed: busy ? null : _send),
        const SizedBox(height: 6),
        Center(child: TextLink('Back to sign in', onTap: () => context.pop())),
      ],
    );
  }

  Future<void> _send() async {
    if (!_validIdentity(id.text)) {
      setState(() => err = 'Enter a valid email or 10-digit mobile number');
      return;
    }
    if (!_emailRe.hasMatch(id.text.trim())) {
      setState(() => err = 'Password reset works with your email address.');
      return;
    }
    setState(() {
      err = null;
      busy = true;
    });
    final e = await BackendAuth.instance.forgotPassword(id.text);
    if (!mounted) return;
    setState(() {
      busy = false;
      if (e != null) {
        err = e.message;
      } else {
        sent = true;
      }
    });
  }
}

/// Opened from the link in the reset e-mail: /reset-password?token=...
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, this.token});
  final String? token;

  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetState();
}

class _ResetState extends ConsumerState<ResetPasswordScreen> {
  final a = TextEditingController();
  final b = TextEditingController();

  Future<void> _update() async {
    final token = widget.token;
    if (token == null || token.isEmpty) return setState(() => err = 'Open the link from your reset e-mail to choose a new password.');
    final weak = passwordProblem(a.text);
    if (weak != null) return setState(() => err = weak);
    if (a.text != b.text) return setState(() => err = 'Passwords do not match');
    setState(() {
      err = null;
      busy = true;
    });
    final e = await BackendAuth.instance.resetPassword(token, a.text);
    if (!mounted) return;
    setState(() {
      busy = false;
      if (e != null) {
        err = e.message;
      } else {
        done = true;
      }
    });
  }

  String? err;
  bool done = false, busy = false;

  @override
  void dispose() {
    a.dispose();
    b.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (done) {
      return _AuthFrame(
        title: 'Password updated',
        subtitle: 'You can now sign in with your new password.',
        owl: Img.owlCelebrate,
        children: [AppButton('Sign in', onPressed: () => context.go(R.signIn))],
      );
    }
    return _AuthFrame(
      title: 'Set a new password',
      subtitle: 'Use at least 8 characters.',
      owl: Img.owlPoint,
      children: [
        AppField(controller: a, label: 'New password', icon: 'lock', obscure: true, hint: 'New password'),
        const _PasswordRules(),
        const SizedBox(height: 14),
        AppField(controller: b, label: 'Confirm password', icon: 'lock', obscure: true, hint: 'Repeat password', error: err),
        const SizedBox(height: 18),
        AppButton(busy ? 'Updating…' : 'Update password', onPressed: busy ? null : _update),
      ],
    );
  }
}
