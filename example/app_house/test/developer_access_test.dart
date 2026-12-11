import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:house_styles/data/archive_controller.dart';
import 'package:house_styles/data/search_gateway.dart';
import 'package:house_styles/user/auth_adapter.dart';
import 'package:house_styles/user/developer_access.dart';
import 'package:house_styles/user/user_session_controller.dart';
import 'package:house_styles/user/vmodal_credential.dart';
import 'package:vmodal_sdk_flutter/vmodal_sdk_flutter.dart';
import 'session_fixture.dart';

const testKey = 'test-only-placeholder';

class ConnectedGateway extends SearchGateway {
  ConnectedGateway(super.session, super.scopeId);
  @override
  Future<void> connect(String expectedPrincipal) async {
    version = 1;
  }
}

DeveloperAccess developerWith(
  QueueTransport transport, {
  DateTime Function()? clock,
}) => DeveloperAccess(
  config: SdkConfig(maxRetries: 0),
  transportFactory: (_) => transport,
  clock: clock,
);

void main() {
  test(
    'a runtime key becomes a valid envelope for the house library',
    () async {
      final transport = QueueTransport([
        {'user_id': 'vmodal-dev'},
      ]);
      final now = DateTime.utc(2030, 1, 1, 12);
      final access = developerWith(transport, clock: () => now);
      final users = <AppUser?>[];
      final subscription = access.users.listen(users.add);

      access.signInWithKey('  $testKey  ');
      expect(users.single?.uid, DeveloperAccess.developer.uid);
      expect(await access.idToken(DeveloperAccess.developer), isNull);

      final credential = await access.acquire(DeveloperAccess.developer, null);
      credential.validate(DeveloperAccess.developer, now);
      expect(credential.apiToken, testKey);
      expect(credential.vmodalUserId, 'vmodal-dev');
      expect(credential.scopeId, developerLibraryScope);
      expect(credential.permissions, {'library:read', 'library:write'});
      expect(credential.collectionWide, isTrue);
      expect(credential.expiresAt, now.add(DeveloperAccess.lifetime));
      expect(
        transport.requests.single.headers['Authorization'],
        'Bearer $testKey',
      );
      expect(transport.closed, isTrue);

      await subscription.cancel();
      await access.close();
    },
  );

  test('a rejected key asks for sign-in again and is forgotten', () async {
    final transport = QueueTransport([
      {'__status': 401, 'detail': 'invalid key'},
    ]);
    final access = developerWith(transport)..signInWithKey(testKey);

    await expectLater(
      access.acquire(DeveloperAccess.developer, null),
      throwsA(isA<FirebaseIdentityExpired>()),
    );
    expect(access.hasKey, isFalse);
    expect(access.message, contains('not accepted'));
    expect(access.message, isNot(contains(testKey)));
    await expectLater(
      access.acquire(DeveloperAccess.developer, null),
      throwsA(isA<FirebaseIdentityExpired>()),
    );
    expect(transport.requests, hasLength(1));
    await access.close();
  });

  test('a server error keeps the key for retry and says what failed', () async {
    final transport = QueueTransport([
      {'__status': 503, 'detail': 'unavailable', 'code': 'issuer_unavailable'},
      {'user_id': 'vmodal-dev'},
    ]);
    final access = developerWith(transport)..signInWithKey(testKey);

    await expectLater(
      access.acquire(DeveloperAccess.developer, null),
      throwsA(isA<CredentialTransient>()),
    );
    expect(access.hasKey, isTrue);
    expect(access.message, contains('HTTP 503'));
    expect(access.message, isNot(contains(testKey)));

    final retried = await access.acquire(DeveloperAccess.developer, null);
    expect(retried.vmodalUserId, 'vmodal-dev');
    expect(access.message, isEmpty);
    await access.close();
  });

  test(
    'a key with control characters is rejected before any request',
    () async {
      final transport = QueueTransport();
      final access = developerWith(transport)..signInWithKey('bad\u0007key');

      await expectLater(
        access.acquire(DeveloperAccess.developer, null),
        throwsA(isA<FirebaseIdentityExpired>()),
      );
      expect(access.hasKey, isFalse);
      expect(access.message, contains('not a valid API key'));
      expect(transport.requests, isEmpty);
      await access.close();
    },
  );

  test('a profile without a user id is a contract error', () async {
    final access = developerWith(QueueTransport([{}]))..signInWithKey(testKey);
    await expectLater(
      access.acquire(DeveloperAccess.developer, null),
      throwsA(isA<CredentialContractError>()),
    );
    await access.close();
  });

  test('sign-out clears the key and blank keys are ignored', () async {
    final transport = QueueTransport();
    final access = developerWith(transport);
    final users = <AppUser?>[];
    final subscription = access.users.listen(users.add);

    access.signInWithKey('   ');
    expect(users, isEmpty);
    expect(access.hasKey, isFalse);

    access.signInWithKey(testKey);
    await access.signOut();
    expect(users, [DeveloperAccess.developer, null]);
    expect(access.hasKey, isFalse);
    await expectLater(
      access.acquire(DeveloperAccess.developer, null),
      throwsA(isA<FirebaseIdentityExpired>()),
    );
    await expectLater(
      access.signIn('someone@example.com', 'password'),
      throwsA(isA<StateError>()),
    );
    expect(transport.requests, isEmpty);
    await subscription.cancel();
    await access.close();
  });

  test(
    'the session controller opens the library with a developer key',
    () async {
      final root = await Directory.systemTemp.createTemp('house_styles_dev_');
      addTearDown(() => root.delete(recursive: true));
      final archive = ArchiveController(persist: false, supportDirectory: root);
      final access = developerWith(
        QueueTransport([
          {'user_id': 'vmodal-dev'},
        ]),
      );
      final session = UserSessionController(
        auth: access,
        credentials: access,
        archive: archive,
        config: SdkConfig(maxRetries: 0),
        transportFactory: (_) => QueueTransport(),
        gatewayFactory: (sdkSession, scope, fresh) =>
            ConnectedGateway(sdkSession, scope),
      );
      await Future<void>.delayed(Duration.zero);
      expect(session.state, SessionState.signedOut);

      access.signInWithKey(testKey);
      for (var i = 0; i < 100 && session.state != SessionState.ready; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(session.state, SessionState.ready);
      expect(session.canRead, isTrue);
      expect(session.canWrite, isTrue);
      expect(session.gateway!.collection, developerLibraryScope);
      expect(archive.connected, isTrue);
      expect(archive.ready, isTrue);

      await session.signOut();
      expect(session.state, SessionState.signedOut);
      expect(access.hasKey, isFalse);
      expect(archive.connected, isFalse);
      session.dispose();
      archive.dispose();
    },
  );

  test('a rejected key returns the app to a sign-in error', () async {
    final archive = ArchiveController(persist: false);
    final access = developerWith(
      QueueTransport([
        {'__status': 401, 'detail': 'invalid key'},
      ]),
    );
    final session = UserSessionController(
      auth: access,
      credentials: access,
      archive: archive,
      config: SdkConfig(maxRetries: 0),
      transportFactory: (_) => QueueTransport(),
    );
    access.signInWithKey(testKey);
    for (var i = 0; i < 100 && session.state == SessionState.resolving; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(session.state, SessionState.error);
    expect(session.failureKind, SessionFailureKind.firebaseIdentityExpired);
    expect(session.message, isNot(contains(testKey)));
    session.dispose();
    archive.dispose();
  });
}
