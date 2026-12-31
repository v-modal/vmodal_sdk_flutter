/// Build-time settings. Pass with --dart-define, for example:
///   flutter run --dart-define=BACKEND_URL=http://10.0.2.2:8080
abstract final class AppConfig {
  /// The example backend. 10.0.2.2 is the host machine from an Android
  /// emulator; use http://127.0.0.1:8080 on an iOS simulator.
  static const backendUrl = String.fromEnvironment(
    'BACKEND_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );

  /// Must equal the backend's VMODAL_PROJECT_ID.
  static const vmodalProjectId = String.fromEnvironment(
    'VMODAL_PROJECT_ID',
    defaultValue: 'framebase',
  );

  /// A grant_id from the backend's policy.json.
  static const vmodalGrantId = String.fromEnvironment(
    'VMODAL_GRANT_ID',
    defaultValue: 'my_library',
  );

  /// Optional VModal gateway override; empty uses the SDK default.
  static const vmodalBaseUrl = String.fromEnvironment('VMODAL_BASE_URL');
}
