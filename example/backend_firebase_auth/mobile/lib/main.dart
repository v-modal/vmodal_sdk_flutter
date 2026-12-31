import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:vmodal_sdk_flutter/vmodal_sdk_flutter.dart';

import 'backend_client.dart';
import 'config.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VModal + Firebase',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          final user = snapshot.data;
          if (user == null) return const SignInPage();
          // A new key per user retires the previous user's VModal state.
          return HomePage(key: ValueKey(user.uid), user: user);
        },
      ),
    );
  }
}

/// Step 1: Firebase email/password sign-in. Any Firebase provider works the
/// same way, because the backend only needs the resulting ID token.
class SignInPage extends StatefulWidget {
  const SignInPage({super.key});

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  Future<void> _run(Future<UserCredential> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on FirebaseAuthException catch (error) {
      if (mounted) setState(() => _error = error.code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = FirebaseAuth.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in with Firebase')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password'),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _run(
                    () => auth.signInWithEmailAndPassword(
                      email: _email.text.trim(),
                      password: _password.text,
                    ),
                  ),
            child: const Text('Sign in'),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => _run(
                    () => auth.createUserWithEmailAndPassword(
                      email: _email.text.trim(),
                      password: _password.text,
                    ),
                  ),
            child: const Text('Create account'),
          ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.red)),
        ],
      ),
    );
  }
}

/// Step 2: call the backend with the Firebase ID token.
/// Step 3: get a scoped VModal session from the backend and search.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.user});
  final User user;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final BackendClient _backend = BackendClient(
    baseUri: Uri.parse(AppConfig.backendUrl),
    idToken: () => widget.user.getIdToken(),
  );
  final _query = TextEditingController(text: 'a person walking');
  BackendConnection? _connection;
  final _log = <String>[];
  bool _busy = false;

  void _say(String line) {
    if (mounted) setState(() => _log.insert(0, line));
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on BackendAuthException catch (error) {
      _say('Backend auth failed: ${error.failure.name}');
    } on BackendException catch (error) {
      _say('Backend error ${error.statusCode}: ${error.code}');
    } on SdkException catch (error) {
      // SDK messages are safe to show; they never contain tokens.
      _say(error.toString());
    } on Object catch (error) {
      _say('Error: ${error.runtimeType}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _callMe() => _guard(() async {
    final me = await _backend.me();
    _say('Backend verified Firebase uid ${me['uid']}');
  });

  Future<void> _connect() => _guard(() async {
    await _connection?.close();
    _connection = null;
    final baseUrl = AppConfig.vmodalBaseUrl;
    final next = await VModal.connectWithBackend(
      expectedAppUserId: widget.user.uid,
      expectedProjectId: AppConfig.vmodalProjectId,
      loadToken: _backend.createVmodalSession,
      baseUri: baseUrl.isEmpty ? null : Uri.parse(baseUrl),
    );
    if (!mounted) {
      await next.close();
      return;
    }
    _connection = next;
    final collections = await next.session.listCollections();
    _say('VModal connected: ${collections.length} allowed collection(s)');
  });

  Future<void> _search() => _guard(() async {
    final connection = _connection;
    if (connection == null) {
      _say('Connect VModal first');
      return;
    }
    final results = await connection
        .scope(AppConfig.vmodalGrantId)
        .search(_query.text.trim());
    final names = results.assets
        .map((asset) => asset.fileName ?? asset.assetId ?? '?')
        .take(5)
        .join(', ');
    final count = results.assets.length;
    _say(names.isEmpty ? '$count result(s)' : '$count result(s): $names');
  });

  Future<void> _signOut() async {
    // Close VModal first so no request runs for the outgoing user.
    await _connection?.close();
    _connection = null;
    await FirebaseAuth.instance.signOut();
  }

  @override
  void dispose() {
    _connection?.close();
    _backend.close();
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.user.email ?? widget.user.uid),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.tonal(
            onPressed: _busy ? null : _callMe,
            child: const Text('1. Call backend /me'),
          ),
          FilledButton.tonal(
            onPressed: _busy ? null : _connect,
            child: const Text('2. Connect VModal through backend'),
          ),
          TextField(
            controller: _query,
            decoration: const InputDecoration(labelText: 'Search query'),
          ),
          FilledButton(
            onPressed: _busy ? null : _search,
            child: const Text('3. Search my library'),
          ),
          const Divider(),
          for (final line in _log) Text(line),
        ],
      ),
    );
  }
}
