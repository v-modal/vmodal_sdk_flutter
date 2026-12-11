import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:house_styles/data/archive_controller.dart';
import 'package:house_styles/data/house_tour.dart';
import 'package:house_styles/data/search_gateway.dart';
import 'package:house_styles/main.dart';
import 'package:house_styles/user/developer_access.dart';
import 'package:house_styles/user/mock_firebase_auth.dart';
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

FrameMatch tourMatch(String name, int offsetMs) => FrameMatch(
  hit: VideoSearchHit({
    'file_name': name,
    'playback_offset_ms': offsetMs,
    'distance': .7,
  }),
);

/// The library and sign-in screens open with a tall cover photo; a phone-sized
/// view keeps the controls below it on screen.
void usePhoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(430, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  test('tour captions follow the four-second slides', () {
    expect(tourStyleAt(0), 'A-frame');
    expect(tourStyleAt(3.99), 'A-frame');
    expect(tourStyleAt(4), 'Red brick');
    expect(tourStyleAt(20.5), 'Log cabin');
    expect(tourStyleAt(47.9), 'Victorian, wraparound porch');
    expect(tourStyleAt(48), isNull);
    expect(tourStyleAt(-1), isNull);
    expect(tourStyleAt(null), isNull);
    expect(tourStyleAt(double.nan), isNull);
    final tour = houseClips().single;
    expect(tour.id, tourClipId);
    expect(tour.duration, tourStyles.length * tourSlideSeconds);
    expect(exampleQueries.first, 'house with triangular rooftop');
  });

  testWidgets('developer sign-in takes an obscured key and opens the library', (
    tester,
  ) async {
    usePhoneView(tester);
    final archive = ArchiveController(
      persist: false,
      supportDirectory: Directory.systemTemp,
    );
    final access = DeveloperAccess(
      config: SdkConfig(maxRetries: 0),
      transportFactory: (_) => QueueTransport([
        {'user_id': 'vmodal-dev'},
      ]),
    );
    final session = (await tester.runAsync(
      () async => UserSessionController(
        auth: access,
        credentials: access,
        archive: archive,
        config: SdkConfig(maxRetries: 0),
        transportFactory: (_) => QueueTransport(),
        gatewayFactory: (sdkSession, scope, fresh) =>
            ConnectedGateway(sdkSession, scope),
      ),
    ))!;
    await tester.pumpWidget(
      HouseStylesApp(controller: archive, session: session, developer: access),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sign in to House Styles'), findsOneWidget);
    expect(find.byKey(const Key('email')), findsNothing);
    final field = tester.widget<TextField>(find.byKey(const Key('api_key')));
    expect(field.obscureText, isTrue);
    expect(field.enableSuggestions, isFalse);
    expect(field.autocorrect, isFalse);

    await tester.enterText(find.byKey(const Key('api_key')), testKey);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('use_api_key')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    for (var i = 0; i < 200 && session.state != SessionState.ready; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(session.state, SessionState.ready);
    expect(find.text('House Styles'), findsOneWidget);
    expect(find.byType(VideoRow), findsOneWidget);
    expect(find.text('House styles tour'), findsOneWidget);
    expect(find.byKey(const Key('upload_video')), findsOneWidget);
    expect(find.textContaining(testKey), findsNothing);

    await tester.tap(find.byKey(const Key('library_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sign_out')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('api_key')), findsOneWidget);
    expect(access.hasKey, isFalse);
    session.dispose();
    archive.dispose();
  });

  testWidgets('a rejected key shows why and leads back to the key form', (
    tester,
  ) async {
    usePhoneView(tester);
    final archive = ArchiveController(persist: false);
    final access = DeveloperAccess(
      config: SdkConfig(maxRetries: 0),
      transportFactory: (_) => QueueTransport([
        {'__status': 401, 'detail': 'invalid key'},
      ]),
    );
    final session = (await tester.runAsync(
      () async => UserSessionController(
        auth: access,
        credentials: access,
        archive: archive,
        config: SdkConfig(maxRetries: 0),
        transportFactory: (_) => QueueTransport(),
      ),
    ))!;
    await tester.pumpWidget(
      HouseStylesApp(controller: archive, session: session, developer: access),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('api_key')), testKey);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('use_api_key')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(session.state, SessionState.error);
    expect(find.textContaining('not accepted'), findsOneWidget);
    expect(find.textContaining(testKey), findsNothing);
    await tester.tap(find.text('Sign in again'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('api_key')), findsOneWidget);
    expect(find.textContaining('not accepted'), findsOneWidget);
    session.dispose();
    archive.dispose();
  });

  testWidgets('search starts from the triangular rooftop example', (
    tester,
  ) async {
    final c = ArchiveController(persist: false);
    await tester.pumpWidget(MaterialApp(home: SearchPage(archive: c)));
    await tester.pumpAndSettle();
    final box = tester.widget<SearchBar>(find.byKey(const Key('search_box')));
    expect(box.controller!.text, 'house with triangular rooftop');
    for (final example in exampleQueries) {
      expect(find.byKey(Key('example_$example')), findsOneWidget);
    }
    c.dispose();
  });

  testWidgets('tour results are captioned and other videos are not', (
    tester,
  ) async {
    usePhoneView(tester);
    final c = ArchiveController(persist: false);
    c.batch = SearchBatch(
      matches: [
        tourMatch(tourClipId, 21000),
        tourMatch(tourClipId, 1000),
        tourMatch('my_street.mp4', 5000),
      ],
      total: 3,
      serverMs: 10,
      roundTripMs: 20,
      imageMs: 0,
    );
    await tester.pumpWidget(MaterialApp(home: SearchPage(archive: c)));
    await tester.pumpAndSettle();
    expect(find.byType(MomentTile), findsNWidgets(3));
    expect(find.text('Log cabin'), findsOneWidget);
    expect(find.text('A-frame'), findsOneWidget);
    expect(find.text('Red brick'), findsNothing);
    expect(find.text('00:21'), findsOneWidget);
    expect(find.text('00:05'), findsOneWidget);
    c.dispose();
  });

  testWidgets('upload needs a signed-in library with write access', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = ArchiveController(persist: false);
    final session = UserSessionController(
      auth: MockFirebaseAuth(),
      credentials: MockVmodalCredentialSource(),
      archive: c,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryPage(controller: c, session: session),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final upload = tester.widget<ButtonStyleButton>(
      find.byKey(const Key('upload_video')),
    );
    expect(upload.onPressed, isNull);
    expect(find.text('Find a house style by describing it.'), findsOneWidget);
    session.dispose();
    c.dispose();
  });
}
