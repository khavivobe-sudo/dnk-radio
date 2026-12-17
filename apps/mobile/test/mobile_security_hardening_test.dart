import 'dart:io';

import 'package:dnk_radio/core/config/server_config.dart';
import 'package:dnk_radio/core/security/app_integrity.dart';
import 'package:dnk_radio/core/storage/local_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemorySecureStorage implements SecureTokenStorage {
  final Map<String, String> data = <String, String>{};
  int writeCalls = 0;

  @override
  Future<Map<String, String>> readAll() async => Map<String, String>.from(data);

  @override
  Future<void> writeAll(Map<String, String> entries) async {
    writeCalls++;
    data.addAll(entries);
  }

  @override
  Future<void> deleteKeys(List<String> keys) async {
    for (final k in keys) {
      data.remove(k);
    }
  }
}

class _FailingWriteSecureStorage implements SecureTokenStorage {
  @override
  Future<Map<String, String>> readAll() async => <String, String>{};

  @override
  Future<void> writeAll(Map<String, String> entries) async {
    throw PlatformException(code: 'SECURE_WRITE_FAILED', message: 'Simulated Keystore write failure');
  }

  @override
  Future<void> deleteKeys(List<String> keys) async {}
}

class _MissingPluginSecureStorage implements SecureTokenStorage {
  @override
  Future<Map<String, String>> readAll() async {
    throw MissingPluginException('No native channel in unit test host');
  }

  @override
  Future<void> writeAll(Map<String, String> entries) async {}

  @override
  Future<void> deleteKeys(List<String> keys) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalStore Android Keystore SecureTokenStorage & migration', () {
    test('stores auth tokens and E2EE keys strictly in SecureTokenStorage, never plaintext SharedPreferences', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final secure = _InMemorySecureStorage();
      final store = await LocalStore.open(secureStorage: secure);

      expect(store.isSecureStorageActive, isTrue);

      await store.saveSession(
        accessToken: 'jwt-access-secret-123',
        refreshToken: 'jwt-refresh-secret-456',
        userJson: '{"id":"u1"}',
      );
      await store.setString('dnk_e2ee_keyring_v2_u1', '{"v":2,"cur":"abc"}');

      expect(store.accessToken, 'jwt-access-secret-123');
      expect(store.refreshToken, 'jwt-refresh-secret-456');
      expect(store.getString('dnk_e2ee_keyring_v2_u1'), '{"v":2,"cur":"abc"}');

      expect(secure.data['dnk.access_token'], 'jwt-access-secret-123');
      expect(secure.data['dnk.refresh_token'], 'jwt-refresh-secret-456');
      expect(secure.data['dnk_e2ee_keyring_v2_u1'], '{"v":2,"cur":"abc"}');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('dnk.access_token'), isNull);
      expect(prefs.getString('dnk.refresh_token'), isNull);
      expect(prefs.getString('dnk_e2ee_keyring_v2_u1'), isNull);
      // Non-secret user display cache remains readable
      expect(prefs.getString('dnk.user_json'), '{"id":"u1"}');

      await store.clearSession();
      expect(store.accessToken, isNull);
      expect(store.refreshToken, isNull);
      expect(secure.data.containsKey('dnk.access_token'), isFalse);
      expect(secure.data.containsKey('dnk.refresh_token'), isFalse);
    });

    test('transparently migrates legacy plaintext SharedPreferences tokens & E2EE keys and wipes plaintext', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'dnk.access_token': 'legacy-acc',
        'dnk.refresh_token': 'legacy-ref',
        'dnk_e2ee_scalar_v1_u1': 'legacy-scalar-b64',
        'dnk.settings.sound': false,
      });
      final secure = _InMemorySecureStorage();
      final store = await LocalStore.open(secureStorage: secure);

      expect(store.accessToken, 'legacy-acc');
      expect(store.refreshToken, 'legacy-ref');
      expect(store.getString('dnk_e2ee_scalar_v1_u1'), 'legacy-scalar-b64');
      expect(store.soundEnabled, isFalse);

      expect(secure.data['dnk.access_token'], 'legacy-acc');
      expect(secure.data['dnk.refresh_token'], 'legacy-ref');
      expect(secure.data['dnk_e2ee_scalar_v1_u1'], 'legacy-scalar-b64');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('dnk.access_token'), isNull);
      expect(prefs.getString('dnk.refresh_token'), isNull);
      expect(prefs.getString('dnk_e2ee_scalar_v1_u1'), isNull);
      expect(prefs.getBool('dnk.settings.sound'), isFalse);
    });

    test('isolates scoped sessions in SecureTokenStorage and falls back gracefully on MissingPluginException', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final secure = _InMemorySecureStorage();
      final storeA = await LocalStore.open(scope: 'A', secureStorage: secure);
      final storeB = await LocalStore.open(scope: 'B', secureStorage: secure);

      await storeA.saveSession(accessToken: 'acc-A', refreshToken: 'ref-A');
      await storeB.saveSession(accessToken: 'acc-B', refreshToken: 'ref-B');

      expect(storeA.accessToken, 'acc-A');
      expect(storeB.accessToken, 'acc-B');

      await storeA.clearSession();
      expect(storeA.accessToken, isNull);
      expect(storeB.accessToken, 'acc-B');

      // MissingPluginException fallback (e.g. non-Android test host)
      SharedPreferences.setMockInitialValues(<String, Object>{'dnk.access_token': 'fallback-acc'});
      final fallbackStore = await LocalStore.open(secureStorage: _MissingPluginSecureStorage());
      expect(fallbackStore.isSecureStorageActive, isFalse);
      expect(fallbackStore.accessToken, 'fallback-acc');

      // Transient PlatformException on saveSession/setString degrades cleanly without crashing login/E2EE
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final failingStore = await LocalStore.open(secureStorage: _FailingWriteSecureStorage());
      expect(failingStore.isSecureStorageActive, isTrue);
      await failingStore.saveSession(accessToken: 'acc-rec', refreshToken: 'ref-rec');
      await failingStore.setString('dnk_e2ee_keyring_v2_u1', '{"v":2}');
      expect(failingStore.isSecureStorageActive, isFalse);
      expect(failingStore.accessToken, 'acc-rec');
      expect(failingStore.refreshToken, 'ref-rec');
      expect(failingStore.getString('dnk_e2ee_keyring_v2_u1'), '{"v":2}');
    });
  });

  group('ServerConfig release HTTPS/WSS enforcement', () {
    test('rejects cleartext HTTP/WS and private/metadata IPs in release mode and purges stale unsafe prefs', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'dnk.server.api': 'http://192.168.1.50:8080',
        'dnk.server.ws': 'ws://192.168.1.50:8080/rt',
      });
      final store = await LocalStore.open(secureStorage: _MissingPluginSecureStorage());
      await ServerConfig.load(store, isReleaseOverride: true);

      expect(ServerConfig.apiBaseUrl, 'https://app.dunukha.store');
      expect(ServerConfig.wsUrl, 'wss://app.dunukha.store/rt');

      // Also reject embedded credentials, 0.0.0.0, 127.0.0.2, CGNAT 100.64.0.1, IPv6 ULA/link-local, localhost.
      for (final unsafe in [
        'https://user:pass@app.dunukha.store',
        'https://0.0.0.0',
        'https://127.0.0.2',
        'https://100.64.0.1',
        'https://[fd00::1]',
        'https://[fe80::1]',
        'https://sub.localhost.',
      ]) {
        expect(AppIntegrity.isAllowedApiBaseUrl(unsafe, isRelease: true, isWeb: false), isFalse, reason: unsafe);
      }
      // Public domains starting with fc/fd/fe must still be allowed
      expect(AppIntegrity.isAllowedApiBaseUrl('https://fcm.googleapis.com', isRelease: true, isWeb: false), isTrue);

      final cleartextErr = await ServerConfig.save(
        apiBaseUrl: 'http://evil.example',
        wsUrl: 'ws://evil.example/rt',
        isReleaseOverride: true,
      );
      expect(cleartextErr, isNotNull);

      final metadataErr = await ServerConfig.save(
        apiBaseUrl: 'https://169.254.169.254',
        wsUrl: 'wss://169.254.169.254/rt',
        isReleaseOverride: true,
      );
      expect(metadataErr, isNotNull);

      final validErr = await ServerConfig.save(
        apiBaseUrl: 'https://staging.dunukha.store',
        wsUrl: 'wss://staging.dunukha.store/rt',
        isReleaseOverride: true,
      );
      expect(validErr, isNull);
      await ServerConfig.reset();
    });
  });

  group('Android Manifest, Backup Rules & MainActivity WebView/Keystore hardening', () {
    test('AndroidManifest, data_extraction_rules, and MainActivity enforce security controls', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:allowBackup="false"'));
      expect(manifest, contains('android:fullBackupContent="false"'));
      expect(manifest, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));
      expect(manifest, contains('android:usesCleartextTraffic="false"'));

      final extractionRules = File('android/app/src/main/res/xml/data_extraction_rules.xml').readAsStringSync();
      expect(extractionRules, contains('<cloud-backup>'));
      expect(extractionRules, contains('<device-transfer>'));
      expect(extractionRules, contains('<exclude domain="sharedpref"'));

      final mainActivity = File('android/app/src/main/kotlin/app/dnkradio/dnk_radio/MainActivity.kt').readAsStringSync();
      expect(mainActivity, contains('app.dnkradio/secure_storage'));
      expect(mainActivity, contains('AndroidKeyStore'));
      expect(mainActivity, contains('AES/GCM/NoPadding'));
      expect(mainActivity, contains('allowFileAccessFromFileURLs = false'));
      expect(mainActivity, contains('allowUniversalAccessFromFileURLs = false'));
      expect(mainActivity, contains('setWebContentsDebuggingEnabled'));
      expect(mainActivity, contains('isAllowedTurnstileUri'));
    });
  });
}
