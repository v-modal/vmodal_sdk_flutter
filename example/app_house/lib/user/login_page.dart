import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/style.dart';

import 'developer_access.dart';
import 'user_session_controller.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.session, this.developer});
  final UserSessionController session;

  /// When set, the form takes a VModal API key instead of email and password.
  final DeveloperAccess? developer;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  final apiKey = TextEditingController();
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    apiKey.dispose();
    super.dispose();
  }

  void useApiKey() {
    final value = apiKey.text;
    apiKey.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    widget.developer?.signInWithKey(value);
  }

  String get failure {
    final reason = widget.developer?.message ?? '';
    return reason.isNotEmpty ? reason : widget.session.message;
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      body: AnimatedBuilder(
        animation: widget.session,
        builder: (context, _) {
          final state = widget.session.state;
          return ListView(
            padding: EdgeInsets.zero,
            children: [
              const SignInHero(),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 40),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (state == SessionState.loading ||
                            state == SessionState.resolving) ...[
                          const LinearProgressIndicator(),
                          const SizedBox(height: 16),
                          const Text('Loading your library…'),
                        ] else if (state == SessionState.recoverable ||
                            state == SessionState.denied ||
                            state == SessionState.error) ...[
                          Text(failure),
                          const SizedBox(height: 16),
                          if (widget.session.failureKind ==
                              SessionFailureKind.firebaseIdentityExpired)
                            FilledButton(
                              onPressed: widget.session.signOut,
                              child: const Text('Sign in again'),
                            )
                          else ...[
                            if (widget.session.canRetry)
                              FilledButton(
                                onPressed: widget.session.retry,
                                child: const Text('Retry'),
                              ),
                            TextButton(
                              onPressed: widget.session.signOut,
                              child: const Text('Sign out'),
                            ),
                          ],
                        ] else if (widget.developer != null) ...[
                          Text('DEVELOPER SIGN-IN', style: overline()),
                          const SizedBox(height: 8),
                          Text(
                            'Sign in to House Styles',
                            style: display(32, weight: 600),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Paste your VModal API key. It stays in memory and is '
                            'cleared when you sign out.',
                            style: TextStyle(color: secondary, height: 1.45),
                          ),
                          const SizedBox(height: 22),
                          TextField(
                            key: const Key('api_key'),
                            controller: apiKey,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            enableIMEPersonalizedLearning: false,
                            onSubmitted: (_) => useApiKey(),
                            decoration: const InputDecoration(
                              labelText: 'VModal API key',
                              prefixIcon: Icon(
                                Icons.key_outlined,
                                color: secondary,
                              ),
                            ),
                          ),
                          if (widget.developer!.message.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(
                              widget.developer!.message,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          FilledButton(
                            key: const Key('use_api_key'),
                            onPressed: useApiKey,
                            child: const Text('Continue'),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'For local testing only. A production app signs people '
                            'in with Firebase and gets a scoped key from its backend; '
                            'see the README.',
                            style: TextStyle(fontSize: 12, color: secondary),
                          ),
                        ] else ...[
                          Text(
                            'Sign in to your house library',
                            style: display(32, weight: 600),
                          ),
                          const SizedBox(height: 20),
                          TextField(
                            key: const Key('email'),
                            controller: email,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                            ),
                          ),
                          TextField(
                            key: const Key('password'),
                            controller: password,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'Password',
                            ),
                          ),
                          if (widget.session.message.isNotEmpty)
                            Text(widget.session.message),
                          const SizedBox(height: 16),
                          FilledButton(
                            key: const Key('sign_in'),
                            onPressed: widget.session.signingIn
                                ? null
                                : () => widget.session.signIn(
                                    email.text,
                                    password.text,
                                  ),
                            child: Text(
                              widget.session.signingIn
                                  ? 'Signing in…'
                                  : 'Sign in',
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Offline example: configure a fake account to try the signed-in flow.',
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Cover photo with the app's promise, above the sign-in form.
class SignInHero extends StatelessWidget {
  const SignInHero({super.key});
  @override
  Widget build(BuildContext context) {
    final height = (MediaQuery.sizeOf(context).height * .44).clamp(
      300.0,
      460.0,
    );
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/stills/house_styles_tour.jpg',
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const ColoredBox(color: ink),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, .3, 1],
                colors: [
                  Color(0x99000000),
                  Color(0x00000000),
                  Color(0xD9141311),
                ],
              ),
            ),
          ),
          Positioned(
            top: top + 14,
            left: 24,
            right: 24,
            child: Text(
              'House Styles',
              style: display(26, weight: 600, color: Colors.white),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 26,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'VISUAL SEARCH FOR HOMES',
                  style: overline(color: const Color(0xCCFFFFFF)),
                ),
                const SizedBox(height: 10),
                Text(
                  'Find a home by the way it looks.',
                  style: display(36, color: Colors.white),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ProfileSheet extends StatelessWidget {
  const ProfileSheet({super.key, required this.session});
  final UserSessionController session;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            session.user?.displayName ?? 'Account',
            style: display(30, weight: 600),
          ),
          const SizedBox(height: 12),
          Text(
            session.state == SessionState.ready
                ? 'VMODAL connected'
                : 'VMODAL unavailable',
          ),
          Text('Library: ${session.canRead ? 'read' : 'unavailable'}'),
          Text(
            'Upload and prepare: ${session.canWrite ? 'allowed' : 'unavailable'}',
          ),
          const SizedBox(height: 16),
          const Text(
            'Signing out keeps videos on this device and in the cloud.',
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('sign_out'),
            onPressed: () {
              Navigator.pop(context);
              session.signOut();
            },
            child: const Text('Sign out'),
          ),
        ],
      ),
    ),
  );
}
