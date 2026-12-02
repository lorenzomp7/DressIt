import 'package:flutter/material.dart';

import '../api.dart';
import '../app.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _guestBusy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final session = Session.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final email = _email.text.trim();
      final name = _name.text.trim();
      final r = _register
          ? await session.api.register(email, _password.text, name.isEmpty ? null : name)
          : await session.api.login(email, _password.text);
      await session.signIn(r);
    } on ApiError catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Qualcosa è andato storto.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _guest() async {
    final session = Session.of(context);
    setState(() {
      _guestBusy = true;
      _error = null;
    });
    try {
      await session.signIn(await session.api.guest());
    } on ApiError catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Non è stato possibile entrare come ospite.');
    } finally {
      if (mounted) setState(() => _guestBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final busy = _busy || _guestBusy;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(Icons.checkroom, size: 32, color: theme.colorScheme.onPrimary),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('DressIt',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text('Il tuo armadio, con uno stylist AI dentro.',
                      textAlign: TextAlign.center, style: TextStyle(color: muted)),
                  const SizedBox(height: 32),
                  Form(
                    key: _form,
                    child: AutofillGroup(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_register) ...[
                            TextFormField(
                              controller: _name,
                              decoration: const InputDecoration(hintText: 'Come ti chiami? (opzionale)'),
                              autofillHints: const [AutofillHints.givenName],
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 12),
                          ],
                          TextFormField(
                            key: const Key('email'),
                            controller: _email,
                            decoration: const InputDecoration(hintText: 'Email'),
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.email],
                            textInputAction: TextInputAction.next,
                            validator: (v) => (v ?? '').contains('@') ? null : 'Scrivi un indirizzo email',
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            key: const Key('password'),
                            controller: _password,
                            decoration: const InputDecoration(hintText: 'Password (min. 8 caratteri)'),
                            obscureText: true,
                            autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
                            onFieldSubmitted: (_) => busy ? null : _submit(),
                            validator: (v) => (v ?? '').length >= 8 ? null : 'Almeno 8 caratteri',
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_register ? 'Crea account' : 'Accedi'),
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: () => setState(() {
                      _register = !_register;
                      _error = null;
                    }),
                    child: Text(_register ? 'Hai già un account? Accedi' : 'Non hai un account? Registrati'),
                  ),
                  const SizedBox(height: 24),
                  Row(children: [
                    const Expanded(child: Divider()),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text('oppure', style: TextStyle(color: muted, fontSize: 12)),
                    ),
                    const Expanded(child: Divider()),
                  ]),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: busy ? null : _guest,
                    icon: _guestBusy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.person_outline),
                    label: const Text('Continua come ospite'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Senza email: l\'armadio è legato a questo dispositivo. Puoi creare un account quando vuoi, '
                    'senza perdere i capi.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
