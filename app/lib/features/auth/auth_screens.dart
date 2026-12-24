import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart' show toast;

export 'welcome.dart' show WelcomeScreen;

int ageOf(DateTime dob, [DateTime? today]) {
  final t = today ?? DateTime.now();
  final birthdayPending = t.month < dob.month || (t.month == dob.month && t.day < dob.day);
  return t.year - dob.year - (birthdayPending ? 1 : 0);
}

final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$');

class _AuthHeader extends StatelessWidget {
  final String title, subtitle;
  const _AuthHeader(this.title, this.subtitle);
  @override
  Widget build(BuildContext context) => Column(children: [
        const SizedBox(height: 8),
        ShaderMask(shaderCallback: (r) => VeoColors.brand.createShader(r), child: const Icon(Icons.favorite, size: 52, color: Colors.white)),
        const SizedBox(height: 6),
        ShaderMask(shaderCallback: (r) => VeoColors.brand.createShader(r), child: const Text('VEO', style: TextStyle(fontSize: 38, fontWeight: FontWeight.w900, letterSpacing: -1.5, color: Colors.white))),
        const SizedBox(height: 18),
        Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(color: VeoColors.muted)),
        const SizedBox(height: 22),
      ]);
}

class _SocialButtons extends StatelessWidget {
  const _SocialButtons();
  @override
  Widget build(BuildContext context) {
    void blocked(String who) => toast(context, '$who sign-in needs Firebase to be configured by the app owner (see ENVIRONMENT_SETUP.md).');
    Widget btn(String label, IconData icon, VoidCallback onTap) => SizedBox(
          width: double.infinity,
          height: 52,
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onTap,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, color: Colors.black87, size: 22), const SizedBox(width: 10), Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w700, fontSize: 15.5)))]),
            ),
          ),
        );
    return Column(children: [
      btn('Continue with Google', Icons.g_mobiledata_rounded, () => blocked('Google')),
      const SizedBox(height: 10),
      btn('Continue with Apple', Icons.apple, () => blocked('Apple')),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Row(children: [Expanded(child: Divider(color: Colors.white12)), Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('or', style: TextStyle(color: VeoColors.muted))), Expanded(child: Divider(color: Colors.white12))]),
      ),
    ]);
  }
}

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});
  @override
  ConsumerState<SignUpScreen> createState() => _SignUpState();
}

class _SignUpState extends ConsumerState<SignUpScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pw = TextEditingController();
  DateTime? _dob;
  bool _busy = false;
  bool _touched = false;
  String? _error;

  String? get _nameErr => _touched && _name.text.trim().isEmpty ? 'Enter your first name' : null;
  String? get _emailErr => _touched && !_emailRe.hasMatch(_email.text.trim()) ? 'Enter a valid email address' : null;
  String? get _pwErr => _touched && _pw.text.length < 8 ? 'Use at least 8 characters' : null;
  String? get _dobErr => !_touched ? null : _dob == null ? 'Select your date of birth' : (ageOf(_dob!) < 18 ? 'You must be 18 or older to use VEO' : null);

  Future<void> _pickDob() async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _dob ?? DateTime(now.year - 25), firstDate: DateTime(1900), lastDate: now, helpText: 'Date of birth');
    if (d != null) setState(() => _dob = d);
  }

  Future<void> _submit() async {
    setState(() {
      _touched = true;
      _error = null;
    });
    if (_nameErr != null || _emailErr != null || _pwErr != null || _dobErr != null) return;
    setState(() => _busy = true);
    try {
      final r = await ref.read(apiProvider).post('/auth/register', {
        'email': _email.text.trim(),
        'password': _pw.text,
        'date_of_birth': _dob!.toIso8601String().substring(0, 10),
        'display_name': _name.text.trim(),
      });
      await ref.read(authProvider.notifier).setToken(r['token'] as String);
      if (mounted) context.go('/onboarding');
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => VeoPage(
        appBar: AppBar(leading: BackButton(onPressed: () => context.go('/welcome')), backgroundColor: Colors.transparent),
        child: AutofillGroup(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const _AuthHeader('Create your account', 'Where real connections feel magical'),
            const _SocialButtons(),
            VeoTextField(controller: _name, label: 'First name', icon: Icons.person_outline, action: TextInputAction.next, error: _nameErr, autofill: const [AutofillHints.givenName], onChanged: (_) => setState(() {})),
            const SizedBox(height: 14),
            VeoTextField(controller: _email, label: 'Email address', icon: Icons.mail_outline, keyboardType: TextInputType.emailAddress, action: TextInputAction.next, error: _emailErr, autofill: const [AutofillHints.email], onChanged: (_) => setState(() {})),
            const SizedBox(height: 14),
            VeoTextField(controller: _pw, label: 'Password (8+ characters)', icon: Icons.lock_outline, obscure: true, action: TextInputAction.done, error: _pwErr, autofill: const [AutofillHints.newPassword], onChanged: (_) => setState(() {}), onSubmitted: (_) => _submit()),
            const SizedBox(height: 14),
            _DobField(dob: _dob, error: _dobErr, onTap: _pickDob),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFF6B6B)))),
            const SizedBox(height: 22),
            VeoButton(label: 'Create account', loading: _busy, onPressed: _submit),
            const SizedBox(height: 14),
            const Text('By continuing you confirm you are 18 or older and agree to the Terms of Service and Privacy Policy.', textAlign: TextAlign.center, style: TextStyle(color: VeoColors.muted, fontSize: 12, height: 1.4)),
            const SizedBox(height: 6),
            Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Text('Already have an account?', style: TextStyle(color: VeoColors.muted)),
              TextButton(onPressed: () => context.go('/signin'), child: const Text('Sign in')),
            ]),
          ]),
        ),
      );
}

class _DobField extends StatelessWidget {
  final DateTime? dob;
  final String? error;
  final VoidCallback onTap;
  const _DobField({required this.dob, required this.error, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final text = dob == null ? 'Select' : '${dob!.year}-${dob!.month.toString().padLeft(2, '0')}-${dob!.day.toString().padLeft(2, '0')}  ·  age ${ageOf(dob!)}';
    return Semantics(
      button: true,
      label: 'Date of birth, $text',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: 'Date of birth',
            errorText: error,
            prefixIcon: const Icon(Icons.cake_outlined, size: 20, color: VeoColors.muted),
            suffixIcon: const Icon(Icons.calendar_month_outlined, size: 20),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: VeoColors.pink.withValues(alpha: 0.25))),
            errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFFF6B6B))),
          ),
          child: Text(text, style: TextStyle(fontSize: 16, color: dob == null ? VeoColors.muted : null)),
        ),
      ),
    );
  }
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInState();
}

class _SignInState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (!_emailRe.hasMatch(_email.text.trim()) || _pw.text.isEmpty) {
      setState(() => _error = 'Enter your email and password');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref.read(apiProvider).post('/auth/login', {'email': _email.text.trim(), 'password': _pw.text});
      await ref.read(authProvider.notifier).setToken(r['token'] as String);
      if (mounted) context.go('/home/discover');
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => VeoPage(
        appBar: AppBar(leading: BackButton(onPressed: () => context.go('/welcome')), backgroundColor: Colors.transparent),
        child: AutofillGroup(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const _AuthHeader('Welcome back', 'Good to see you again'),
            const _SocialButtons(),
            VeoTextField(controller: _email, label: 'Email address', icon: Icons.mail_outline, keyboardType: TextInputType.emailAddress, action: TextInputAction.next, autofill: const [AutofillHints.email]),
            const SizedBox(height: 14),
            VeoTextField(controller: _pw, label: 'Password', icon: Icons.lock_outline, obscure: true, action: TextInputAction.done, autofill: const [AutofillHints.password], onSubmitted: (_) => _submit()),
            Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => toast(context, 'Password reset is sent through Firebase once it is configured.'), child: const Text('Forgot password?'))),
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFF6B6B)))),
            VeoButton(label: 'Sign in', loading: _busy, onPressed: _submit),
            const SizedBox(height: 12),
            Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Text('Don\'t have an account?', style: TextStyle(color: VeoColors.muted)),
              TextButton(onPressed: () => context.go('/signup'), child: const Text('Sign up')),
            ]),
          ]),
        ),
      );
}
