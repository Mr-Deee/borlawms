import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/account.dart';
import '../../theme/borla_theme.dart';
import '../../ui/glass.dart';
import '../../widgets/PrivacyPolicy.dart';

/// One screen for both sign-in and sign-up.
///
/// * a sliding toggle swaps modes without a page change – shared fields
///   (email, password) keep what you typed;
/// * after sign-up you go straight to choosing your partner type;
///   email verification is sent in the background;
/// * inline validation, password strength meter, Ghana phone formatting;
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.startWithSignUp = false});
  final bool startWithSignUp;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late bool _signUp = widget.startWithSignUp;
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
    bool _obscure = true;
  bool _busy = false;
  bool _terms = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggle(bool signUp) {
    if (signUp == _signUp) return;
    HapticFeedback.selectionClick();
    setState(() {
      _signUp = signUp;
      _error = null;
    });
  }

  int get _strength {
    final p = _password.text;
    var s = 0;
    if (p.length >= 8) s++;
    if (RegExp(r'[A-Z]').hasMatch(p) && RegExp(r'[a-z]').hasMatch(p)) s++;
    if (RegExp(r'\d').hasMatch(p)) s++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(p)) s++;
    return s;
  }

  String _normalisePhone(String raw) {
    var d = raw.replaceAll(RegExp(r'[^\d+]'), '');
    if (d.startsWith('+233')) return d;
    if (d.startsWith('233')) return '+$d';
    if (d.startsWith('0')) d = d.substring(1);
    return '+233$d';
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_form.currentState?.validate() ?? false)) {
      HapticFeedback.heavyImpact();
      return;
    }
    if (_signUp && !_terms) {
      setState(() => _error = 'Please accept the terms to continue.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_signUp) {
        await _register();
      } else {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
            email: _email.text.trim(), password: _password.text);
      }
      if (!mounted) return;
      final route = await PartnerAccount.routeFor(FirebaseAuth.instance.currentUser);
      if (!mounted) return;
      context.read<PartnerAccount>().start();
      HapticFeedback.mediumImpact();
      Navigator.of(context).pushNamedAndRemoveUntil(route, (_) => false);
    } on FirebaseAuthException catch (e) {
      setState(() => _error = _friendly(e.code, e.message));
      HapticFeedback.heavyImpact();
    } catch (e) {
      setState(() => _error = 'Something went wrong. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendly(String code, String? fallback) {
    switch (code) {
      case 'user-not-found':
      case 'invalid-credential':
      case 'wrong-password':
        return 'That email and password don\'t match. Try again or reset your password.';
      case 'email-already-in-use':
        return 'This email already has a Borla account — switch to Sign in.';
      case 'invalid-email':
        return 'That email address doesn\'t look right.';
      case 'weak-password':
        return 'Pick a stronger password (8+ characters, mix letters and numbers).';
      case 'too-many-requests':
        return 'Too many attempts. Wait a minute and try again.';
      case 'network-request-failed':
        return 'No internet connection.';
      default:
        return fallback ?? 'Could not complete that. Please try again.';
    }
  }

  Future<void> _register() async {
    final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: _email.text.trim(), password: _password.text);
    final user = cred.user!;
    final name = _name.text.trim();
    await user.updateDisplayName(name);
    // No password is stored in the database (the old app saved it in plain text).
    await FirebaseDatabase.instance.ref('WMS/${user.uid}').update({
      'email': _email.text.trim(),
      'Username': name,
      'phone': _normalisePhone(_phone.text),
      'createdAt': DateTime.now().toIso8601String(),
      'uid': user.uid,
      'detailsComp': false,
      'settings': {'stayOnlineWhenClosed': true, 'sounds': true},
    });
    user.sendEmailVerification().catchError((_) {});
  }

  Future<void> _forgotPassword() async {
    final c = TextEditingController(text: _email.text.trim());
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 28),
          decoration: const BoxDecoration(
            color: BorlaColors.paper,
            borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                    width: 42,
                    height: 5,
                    decoration: BoxDecoration(
                        color: BorlaColors.line,
                        borderRadius: BorderRadius.circular(3))),
              ),
              const SizedBox(height: 18),
              const Text('Reset your password', style: BorlaText.h1),
              const SizedBox(height: 6),
              const Text('We\'ll email you a secure link.', style: BorlaText.bodyS),
              const SizedBox(height: 18),
              TextField(
                controller: c,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                    labelText: 'Email', prefixIcon: Icon(Icons.alternate_email_rounded)),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  try {
                    await FirebaseAuth.instance
                        .sendPasswordResetEmail(email: c.text.trim());
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } catch (_) {
                    if (ctx.mounted) Navigator.pop(ctx, false);
                  }
                },
                child: const Text('Send reset link'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || sent == null) return;
    borlaToast(context,
        sent ? 'Reset link sent — check your inbox.' : 'Couldn\'t send the link. Check the email.',
        error: !sent);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: BorlaColors.ink,
        resizeToAvoidBottomInset: true,
        body: LiquidBackground(
          dark: true,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(24, top + 24, 24, 26),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Container(
                          width: 46,
                          height: 46,
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: BorlaColors.khaki,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Image.asset('assets/images/logo.png',
                              color: BorlaColors.ink),
                        ),
                        const SizedBox(width: 12),
                        const Text('borla partner',
                            style: TextStyle(
                                fontFamily: BorlaText.display,
                                fontWeight: FontWeight.w800,
                                fontSize: 26,
                                letterSpacing: -1,
                                color: Colors.white)),
                      ]),
                      const SizedBox(height: 30),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
                        transitionBuilder: (c, a) => FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                              position: Tween(
                                      begin: const Offset(0, 0.25), end: Offset.zero)
                                  .animate(a),
                              child: c),
                        ),
                        child: Text(
                          _signUp ? 'Partner\nwith Borla.' : 'Back on\nthe road.',
                          key: ValueKey(_signUp),
                          style: BorlaText.hero
                              .copyWith(color: Colors.white, fontSize: 40),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _signUp
                            ? 'Collectors, recyclers, bin sellers and fleet owners — one partner account.'
                            : 'Your jobs, your fleet and your earnings are waiting.',
                        style: BorlaText.bodyM
                            .copyWith(color: Colors.white.withValues(alpha: 0.7)),
                      ),
                    ],
                  ),
                ),
              ),
              SliverFillRemaining(
                hasScrollBody: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                  decoration: const BoxDecoration(
                    color: BorlaColors.paper,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(34)),
                  ),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _ModeToggle(signUp: _signUp, onChanged: _toggle),
                        const SizedBox(height: 20),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 320),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: _signUp
                              ? Column(children: [
                                  _Field(
                                    controller: _name,
                                    label: 'Full name',
                                    icon: Icons.person_outline_rounded,
                                    textCapitalization: TextCapitalization.words,
                                    validator: (v) => (v ?? '').trim().length < 2
                                        ? 'Tell us your name'
                                        : null,
                                  ),
                                  const SizedBox(height: 12),
                                  _Field(
                                    controller: _phone,
                                    label: 'Phone (MoMo number)',
                                    icon: Icons.phone_iphone_rounded,
                                    prefixText: '+233 ',
                                    keyboard: TextInputType.phone,
                                    formatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(10),
                                    ],
                                    validator: (v) {
                                      final d = (v ?? '').replaceAll(RegExp(r'\D'), '');
                                      final n = d.startsWith('0') ? d.substring(1) : d;
                                      return n.length == 9 ? null : 'Enter a valid Ghana number';
                                    },
                                  ),
                                  const SizedBox(height: 12),
                                ])
                              : const SizedBox(width: double.infinity),
                        ),
                        _Field(
                          controller: _email,
                          label: 'Email',
                          icon: Icons.alternate_email_rounded,
                          keyboard: TextInputType.emailAddress,
                          autofill: const [AutofillHints.email],
                          validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                  .hasMatch((v ?? '').trim())
                              ? null
                              : 'Enter a valid email',
                        ),
                        const SizedBox(height: 12),
                        _Field(
                          controller: _password,
                          label: 'Password',
                          icon: Icons.lock_outline_rounded,
                          obscure: _obscure,
                          autofill: [
                            _signUp ? AutofillHints.newPassword : AutofillHints.password
                          ],
                          onChanged: (_) => setState(() {}),
                          suffix: IconButton(
                            onPressed: () => setState(() => _obscure = !_obscure),
                            icon: Icon(_obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined),
                          ),
                          validator: (v) => (v ?? '').length < (_signUp ? 8 : 6)
                              ? (_signUp ? 'At least 8 characters' : 'Enter your password')
                              : null,
                        ),
                        if (_signUp) ...[
                          const SizedBox(height: 10),
                          _StrengthMeter(score: _strength, empty: _password.text.isEmpty),
                        ],
                        if (!_signUp)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _forgotPassword,
                              child: const Text('Forgot password?',
                                  style: TextStyle(fontWeight: FontWeight.w700)),
                            ),
                          ),
                        if (_signUp) ...[
                          const SizedBox(height: 6),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Checkbox(
                                value: _terms,
                                activeColor: BorlaColors.forest,
                                onChanged: (v) => setState(() => _terms = v ?? false),
                              ),
                              Expanded(
                                child: Wrap(children: [
                                  const Text('I agree to the ', style: BorlaText.bodyS),
                                  GestureDetector(
                                    onTap: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                            builder: (_) => const Privacypolicy())),
                                    child: Text('Terms & Privacy Policy',
                                        style: BorlaText.bodyS.copyWith(
                                            color: BorlaColors.moss,
                                            fontWeight: FontWeight.w800,
                                            decoration: TextDecoration.underline)),
                                  ),
                                ]),
                              ),
                            ],
                          ),
                        ],
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          child: _error == null
                              ? const SizedBox(height: 8)
                              : Container(
                                  key: ValueKey(_error),
                                  margin: const EdgeInsets.only(top: 8, bottom: 8),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: BorlaColors.clay.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(children: [
                                    const Icon(Icons.info_outline_rounded,
                                        color: BorlaColors.clay, size: 20),
                                    const SizedBox(width: 10),
                                    Expanded(
                                        child: Text(_error!,
                                            style: BorlaText.bodyS
                                                .copyWith(color: BorlaColors.clay))),
                                  ]),
                                ),
                        ),
                        const SizedBox(height: 8),
                        _SubmitButton(
                          busy: _busy,
                          label: _signUp ? 'Create my account' : 'Sign in',
                          onTap: _submit,
                        ),
                        const SizedBox(height: 14),
                        Center(
                          child: GestureDetector(
                            onTap: () => _toggle(!_signUp),
                            child: Text.rich(TextSpan(
                              style: BorlaText.bodyS,
                              children: [
                                TextSpan(
                                    text: _signUp
                                        ? 'Already a partner? '
                                        : 'New partner? '),
                                TextSpan(
                                    text: _signUp ? 'Sign in' : 'Create an account',
                                    style: const TextStyle(
                                        color: BorlaColors.moss,
                                        fontWeight: FontWeight.w800)),
                              ],
                            )),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.signUp, required this.onChanged});
  final bool signUp;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: BorlaColors.line.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            alignment: signUp ? Alignment.centerRight : Alignment.centerLeft,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutBack,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                        color: BorlaColors.ink.withValues(alpha: 0.08),
                        blurRadius: 10,
                        offset: const Offset(0, 3)),
                  ],
                ),
              ),
            ),
          ),
          Row(children: [
            for (final s in [false, true])
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(s),
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: TextStyle(
                        fontFamily: BorlaText.body,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: s == signUp ? BorlaColors.ink : BorlaColors.slate,
                      ),
                      child: Text(s ? 'Create account' : 'Sign in'),
                    ),
                  ),
                ),
              ),
          ]),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.icon,
    this.validator,
    this.keyboard,
    this.obscure = false,
    this.suffix,
    this.prefixText,
    this.formatters,
    this.onChanged,
    this.autofill,
    this.textCapitalization = TextCapitalization.none,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final String? Function(String?)? validator;
  final TextInputType? keyboard;
  final bool obscure;
  final Widget? suffix;
  final String? prefixText;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final Iterable<String>? autofill;
  final TextCapitalization textCapitalization;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      validator: validator,
      keyboardType: keyboard,
      obscureText: obscure,
      inputFormatters: formatters,
      onChanged: onChanged,
      autofillHints: autofill,
      textCapitalization: textCapitalization,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      style: BorlaText.bodyM.copyWith(fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: BorlaColors.moss),
        prefixText: prefixText,
        suffixIcon: suffix,
      ),
    );
  }
}

class _StrengthMeter extends StatelessWidget {
  const _StrengthMeter({required this.score, required this.empty});
  final int score;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    const labels = ['Too weak', 'Weak', 'Okay', 'Strong', 'Excellent'];
    const colors = [
      BorlaColors.clay,
      BorlaColors.clay,
      BorlaColors.amber,
      BorlaColors.leaf,
      BorlaColors.brand
    ];
    return AnimatedOpacity(
      opacity: empty ? 0 : 1,
      duration: const Duration(milliseconds: 200),
      child: Row(
        children: [
          for (var i = 0; i < 4; i++) ...[
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                height: 5,
                decoration: BoxDecoration(
                  color: i < score ? colors[score] : BorlaColors.line,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(width: 5),
          ],
          const SizedBox(width: 6),
          Text(labels[score],
              style: BorlaText.bodyS
                  .copyWith(fontWeight: FontWeight.w800, color: colors[score])),
        ],
      ),
    );
  }
}

class _SubmitButton extends StatelessWidget {
  const _SubmitButton({required this.busy, required this.label, required this.onTap});
  final bool busy;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: busy ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        height: 58,
        decoration: BoxDecoration(
          gradient: BorlaColors.night,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
                color: BorlaColors.forest.withValues(alpha: 0.35),
                blurRadius: 18,
                offset: const Offset(0, 8)),
          ],
        ),
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: busy
                ? const SizedBox(
                    key: ValueKey('b'),
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.6, color: BorlaColors.khaki))
                : Row(
                    key: const ValueKey('l'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label,
                          style: const TextStyle(
                              fontFamily: BorlaText.body,
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: Colors.white)),
                      const SizedBox(width: 10),
                      const Icon(Icons.arrow_forward_rounded, color: BorlaColors.khaki),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
