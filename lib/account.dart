import 'package:material_ui/material_ui.dart';

import 'local_store.dart';

enum _Mode { login, register, recover }

class AccountForm extends StatefulWidget {
  const AccountForm({super.key, required this.store, required this.enter});
  final LocalStore store;
  final ValueChanged<String> enter;
  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final password = TextEditingController();
  final recovery = TextEditingController();
  _Mode mode = _Mode.login;
  String? error, issued;
  bool busy = false, show = false;
  @override
  void dispose() {
    for (final c in [name, password, recovery]) {
      c.dispose();
    }
    super.dispose();
  }

  void switchTo(_Mode next) {
    form.currentState?.reset();
    password.clear();
    recovery.clear();
    setState(() {
      mode = next;
      error = null;
      show = false;
    });
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    final user = username(name.text);
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      show = false;
    });
    try {
      if (mode == _Mode.login) {
        await widget.store.login(user, password.text);
        if (mounted) widget.enter(user);
      } else {
        final code = await widget.store.create(
          user,
          password.text,
          recovery: mode == _Mode.recover ? recovery.text : null,
        );
        if (!mounted) return;
        password.clear();
        recovery.clear();
        setState(() => issued = code);
      }
    } on LocalError catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Device storage is unavailable. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(
    TextEditingController controller,
    String label,
    IconData icon, {
    bool secret = false,
    bool last = false,
    String? helper,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      controller: controller,
      enabled: !busy,
      obscureText: secret && !show,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onFieldSubmitted: last ? (_) => submit() : null,
      onChanged: (_) {
        if (error != null) setState(() => error = null);
      },
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (value) {
        if (value == null || value.trim().isEmpty) {
          return 'Enter your ${label.toLowerCase()}';
        }
        if (controller == name) return usernameError(username(value));
        if (secret && mode != _Mode.login) return passwordError(value);
        return null;
      },
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 3,
        errorMaxLines: 4,
        filled: true,
        fillColor: Colors.white,
        prefixIcon: Icon(icon),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        suffixIcon: secret
            ? IconButton(
                tooltip: show ? 'Hide password' : 'Show password',
                onPressed: () => setState(() => show = !show),
                icon: Icon(
                  show
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              )
            : null,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final login = mode == _Mode.login;
    final reset = mode == _Mode.recover;
    final action = login
        ? 'Sign in'
        : reset
        ? 'Reset password'
        : 'Create account';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 76,
                        height: 76,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color(0xffaabaff),
                              Color(0xff655edc),
                              Color(0xffc957ac),
                              Color(0xffffc379),
                            ],
                          ),
                        ),
                        child: Icon(
                          issued == null
                              ? Icons.forum_rounded
                              : Icons.key_rounded,
                          color: Colors.white,
                          size: 34,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      issued != null
                          ? 'Recovery code'
                          : login
                          ? 'Qalb Chats'
                          : action,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 29,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.9,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      issued != null
                          ? 'Keep this code somewhere safe. You’ll need it to reset your password on this device.'
                          : login
                          ? 'Sign in to your account on this device.'
                          : reset
                          ? 'Use your recovery code and choose a new password.'
                          : 'Your account stays on this device.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xff646374),
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 26),
                    if (issued != null) ...[
                      Card(
                        color: Colors.white,
                        elevation: 0,
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: SelectableText(
                            issued!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 17,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: () => widget.enter(username(name.text)),
                        child: const Text('I saved my code'),
                      ),
                    ] else ...[
                      field(
                        name,
                        'Username',
                        Icons.alternate_email_rounded,
                        helper: login ? null : '1–30 letters (a–z), digits, underscores or periods. Try maya.42 or maya_42.',
                      ),
                      if (reset)
                        field(recovery, 'Recovery code', Icons.key_outlined),
                      field(
                        password,
                        reset ? 'New password' : 'Password',
                        Icons.lock_outline_rounded,
                        secret: true,
                        last: true,
                        helper: login
                            ? null
                            : '$minPasswordLength–$maxPasswordLength characters. Choose a long, unique password with letters, numbers and symbols.',
                      ),
                      if (error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (login)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: busy
                                ? null
                                : () => switchTo(_Mode.recover),
                            child: const Text('Forgot password?'),
                          ),
                        ),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: busy ? null : submit,
                        child: Text(busy ? 'Please wait…' : action),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => switchTo(
                                login ? _Mode.register : _Mode.login,
                              ),
                        child: Text(
                          login ? 'Create account' : 'Back to sign in',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
