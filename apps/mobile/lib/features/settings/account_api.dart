import '../../core/api/api_client.dart';

/// Required confirmation phrase accepted by `DELETE /api/v1/me/delete`.
const String kDeleteAccountConfirmPhrase = 'XÓA TÀI KHOẢN';

/// Active 2FA login challenge returned when password login requires email OTP.
class Pending2faChallenge {
  const Pending2faChallenge({
    required this.challengeId,
    required this.maskedEmail,
    this.expiresInSec = 300,
    this.devCode,
  });

  final String challengeId;
  final String maskedEmail;
  final int expiresInSec;
  final String? devCode;
}

/// Typed exception thrown by `AuthState.loginWithPassword` when the backend
/// returns `{ requires2fa: true, challengeId, maskedEmail, expiresInSec }`
/// instead of access/refresh tokens.
class TwoFactorRequiredException implements Exception {
  const TwoFactorRequiredException(this.challenge);

  final Pending2faChallenge challenge;

  @override
  String toString() =>
      'TwoFactorRequiredException(challengeId: ${challenge.challengeId})';
}

/// `GET /api/v1/auth/2fa/status` response.
class TwoFactorStatus {
  const TwoFactorStatus({
    required this.enabled,
    this.enabledAt,
    this.recoveryCodesRemaining = 0,
  });

  final bool enabled;
  final DateTime? enabledAt;
  final int recoveryCodesRemaining;

  factory TwoFactorStatus.fromJson(Json j) => TwoFactorStatus(
    enabled: j['enabled'] == true,
    enabledAt: _dt(j['enabledAt']),
    recoveryCodesRemaining: _i(j['recoveryCodesRemaining']),
  );
}

/// `POST /api/v1/auth/2fa/request` response.
class TwoFactorOtpRequest {
  const TwoFactorOtpRequest({
    required this.purpose,
    required this.expiresInSec,
    required this.maskedEmail,
    this.devCode,
  });

  final String purpose;
  final int expiresInSec;
  final String maskedEmail;
  final String? devCode;

  factory TwoFactorOtpRequest.fromJson(Json j) => TwoFactorOtpRequest(
    purpose: _s(j['purpose'], 'enable'),
    expiresInSec: _i(j['expiresInSec'], 300),
    maskedEmail: _s(j['maskedEmail'], 'email đã đăng ký'),
    devCode: _sn(j['devCode']),
  );
}

/// `POST /api/v1/auth/2fa/confirm` response.
class TwoFactorConfirmResult {
  const TwoFactorConfirmResult({
    required this.twoFactorEnabled,
    required this.recoveryCodes,
  });

  final bool twoFactorEnabled;
  final List<String> recoveryCodes;

  factory TwoFactorConfirmResult.fromJson(Json j) => TwoFactorConfirmResult(
    twoFactorEnabled: j['twoFactorEnabled'] == true,
    recoveryCodes: j['recoveryCodes'] is List
        ? (j['recoveryCodes'] as List)
              .map((e) => '$e')
              .where((e) => e.isNotEmpty)
              .toList(growable: false)
        : const <String>[],
  );
}

/// One active refresh-token session family (`GET /api/v1/auth/sessions`).
class AccountSession {
  const AccountSession({
    required this.id,
    this.deviceId,
    required this.deviceName,
    this.platform,
    this.appVersion,
    this.ip,
    this.userAgent,
    this.createdAt,
    this.lastSeenAt,
    this.current = false,
  });

  final String id;
  final String? deviceId;
  final String deviceName;
  final String? platform;
  final String? appVersion;
  final String? ip;
  final String? userAgent;
  final DateTime? createdAt;
  final DateTime? lastSeenAt;
  final bool current;

  factory AccountSession.fromJson(Json j) => AccountSession(
    id: _s(j['id']),
    deviceId: _sn(j['deviceId']),
    deviceName: _s(j['deviceName'], 'Thiết bị'),
    platform: _sn(j['platform']),
    appVersion: _sn(j['appVersion']),
    ip: _sn(j['ip']),
    userAgent: _sn(j['userAgent']),
    createdAt: _dt(j['createdAt']),
    lastSeenAt: _dt(j['lastSeenAt']),
    current: j['current'] == true,
  );
}

class SessionsSnapshot {
  const SessionsSnapshot({required this.items, this.currentSessionId});

  final List<AccountSession> items;
  final String? currentSessionId;

  factory SessionsSnapshot.fromJson(Json j) {
    final raw = j['items'];
    final items = <AccountSession>[
      if (raw is List)
        for (final item in raw)
          if (item is Map)
            AccountSession.fromJson(
              item.map((key, value) => MapEntry('$key', value)),
            ),
    ];
    return SessionsSnapshot(
      items: items,
      currentSessionId: _sn(j['currentSessionId']),
    );
  }
}

/// `GET/PATCH /api/v1/me/privacy` DTO matching `backend/src/services/privacy.ts`.
class PrivacySettings {
  const PrivacySettings({
    this.whoCanSeeProfile = 'everyone',
    this.whoCanMessage = 'everyone',
    this.whoCanInviteToMic = 'everyone',
    this.hideOnlineStatus = false,
    this.updatedAt,
  });

  /// `'everyone'` | `'followers'`
  final String whoCanSeeProfile;

  /// `'everyone'` | `'followers'` | `'nobody'`
  final String whoCanMessage;

  /// `'everyone'` | `'followers'` | `'nobody'`
  final String whoCanInviteToMic;

  final bool hideOnlineStatus;
  final DateTime? updatedAt;

  PrivacySettings copyWith({
    String? whoCanSeeProfile,
    String? whoCanMessage,
    String? whoCanInviteToMic,
    bool? hideOnlineStatus,
    DateTime? updatedAt,
  }) => PrivacySettings(
    whoCanSeeProfile: whoCanSeeProfile ?? this.whoCanSeeProfile,
    whoCanMessage: whoCanMessage ?? this.whoCanMessage,
    whoCanInviteToMic: whoCanInviteToMic ?? this.whoCanInviteToMic,
    hideOnlineStatus: hideOnlineStatus ?? this.hideOnlineStatus,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  factory PrivacySettings.fromJson(Json j) => PrivacySettings(
    whoCanSeeProfile: _s(j['whoCanSeeProfile'], 'everyone'),
    whoCanMessage: _s(j['whoCanMessage'], 'everyone'),
    whoCanInviteToMic: _s(j['whoCanInviteToMic'], 'everyone'),
    hideOnlineStatus: j['hideOnlineStatus'] == true,
    updatedAt: _dt(j['updatedAt']),
  );
}

/// `GET /api/v1/v6/me/compliance` DTO (Vietnam Decree 147 verification state).
class ComplianceStatus {
  const ComplianceStatus({
    this.phoneE164,
    this.phoneVerified = false,
    this.isMinorUnder16 = false,
    this.guardianVerified = false,
    this.teamId,
    this.expPoints = 0,
    this.stars = 0,
  });

  final String? phoneE164;
  final bool phoneVerified;
  final bool isMinorUnder16;
  final bool guardianVerified;
  final String? teamId;
  final int expPoints;
  final int stars;

  bool get isFullyVerified =>
      phoneVerified && (!isMinorUnder16 || guardianVerified);

  String get maskedPhone {
    final raw = (phoneE164 ?? '').trim();
    if (raw.length < 6) return raw;
    return '${raw.substring(0, 4)}***${raw.substring(raw.length - 3)}';
  }

  factory ComplianceStatus.fromJson(Json j) => ComplianceStatus(
    phoneE164: _sn(j['phoneE164']),
    phoneVerified: j['phoneVerified'] == true,
    isMinorUnder16: j['isMinorUnder16'] == true,
    guardianVerified: j['guardianVerified'] == true,
    teamId: _sn(j['teamId']),
    expPoints: _i(j['expPoints']),
    stars: _i(j['stars']),
  );
}

/// `DELETE /api/v1/me/delete` response.
class DeleteAccountResult {
  const DeleteAccountResult({
    required this.ok,
    this.deletedAt,
    this.anonymisedUsername,
  });

  final bool ok;
  final DateTime? deletedAt;
  final String? anonymisedUsername;

  factory DeleteAccountResult.fromJson(Json j) => DeleteAccountResult(
    ok: j['ok'] == true,
    deletedAt: _dt(j['deletedAt']),
    anonymisedUsername: _sn(j['anonymisedUsername']),
  );
}

/// Pure request body builders using null-aware entries so optional fields are
/// never serialised as explicit `null` keys.
abstract final class AccountApiPayloads {
  static Json disableTwoFactor({required String code, String? password}) {
    final pwd = password != null && password.isNotEmpty ? password : null;
    return <String, dynamic>{'code': code.trim(), 'password': ?pwd};
  }

  static Json privacyPatch({
    String? whoCanSeeProfile,
    String? whoCanMessage,
    String? whoCanInviteToMic,
    bool? hideOnlineStatus,
  }) => <String, dynamic>{
    'whoCanSeeProfile': ?whoCanSeeProfile,
    'whoCanMessage': ?whoCanMessage,
    'whoCanInviteToMic': ?whoCanInviteToMic,
    'hideOnlineStatus': ?hideOnlineStatus,
  };

  static Json deleteAccount({required String confirmPhrase, String? password}) {
    final pwd = password != null && password.isNotEmpty ? password : null;
    return <String, dynamic>{
      'confirmPhrase': confirmPhrase.trim(),
      'password': ?pwd,
    };
  }

  static Json updateGroup({String? title, String? avatarUrl}) {
    final trimmedTitle = title != null && title.trim().isNotEmpty
        ? title.trim()
        : null;
    final trimmedAvatar = avatarUrl != null && avatarUrl.trim().isNotEmpty
        ? avatarUrl.trim()
        : null;
    return <String, dynamic>{
      'title': ?trimmedTitle,
      'avatarUrl': ?trimmedAvatar,
    };
  }
}

/// Account security, privacy, sessions, data rights and Decree 147 compliance
/// REST helpers kept cleanly out of `ApiClient`.
extension AccountApiX on ApiClient {
  /// Public step 2 of password login when 2FA is enabled.
  Future<AuthResult> verifyTwoFactorLogin({
    required String challengeId,
    required String code,
  }) async {
    final json = await raw(
      'POST',
      '/api/v1/auth/2fa/verify',
      auth: false,
      body: <String, dynamic>{
        'challengeId': challengeId.trim(),
        'code': code.trim(),
      },
    );
    return AuthResult.fromJson(json);
  }

  Future<TwoFactorStatus> twoFactorStatus() async {
    final json = await raw('GET', '/api/v1/auth/2fa/status');
    return TwoFactorStatus.fromJson(json);
  }

  Future<TwoFactorOtpRequest> requestTwoFactorOtp({
    String purpose = 'enable',
  }) async {
    final json = await raw(
      'POST',
      '/api/v1/auth/2fa/request',
      body: <String, dynamic>{'purpose': purpose},
    );
    return TwoFactorOtpRequest.fromJson(json);
  }

  Future<TwoFactorConfirmResult> confirmTwoFactor({
    required String code,
  }) async {
    final json = await raw(
      'POST',
      '/api/v1/auth/2fa/confirm',
      body: <String, dynamic>{'code': code.trim()},
    );
    return TwoFactorConfirmResult.fromJson(json);
  }

  Future<void> disableTwoFactor({
    required String code,
    String? password,
  }) async {
    await raw(
      'POST',
      '/api/v1/auth/2fa/disable',
      body: AccountApiPayloads.disableTwoFactor(code: code, password: password),
    );
  }

  Future<SessionsSnapshot> listSessions() async {
    final json = await raw('GET', '/api/v1/auth/sessions');
    return SessionsSnapshot.fromJson(json);
  }

  Future<({bool ok, bool current})> revokeSession(String sessionId) async {
    final json = await raw('DELETE', '/api/v1/auth/sessions/$sessionId');
    return (ok: json['ok'] == true, current: json['current'] == true);
  }

  Future<int> revokeOtherSessions() async {
    final json = await raw('DELETE', '/api/v1/auth/sessions');
    return _i(json['revoked']);
  }

  Future<PrivacySettings> getPrivacySettings() async {
    final json = await raw('GET', '/api/v1/me/privacy');
    return PrivacySettings.fromJson(json);
  }

  Future<PrivacySettings> updatePrivacySettings({
    String? whoCanSeeProfile,
    String? whoCanMessage,
    String? whoCanInviteToMic,
    bool? hideOnlineStatus,
  }) async {
    final json = await raw(
      'PATCH',
      '/api/v1/me/privacy',
      body: AccountApiPayloads.privacyPatch(
        whoCanSeeProfile: whoCanSeeProfile,
        whoCanMessage: whoCanMessage,
        whoCanInviteToMic: whoCanInviteToMic,
        hideOnlineStatus: hideOnlineStatus,
      ),
    );
    return PrivacySettings.fromJson(json);
  }

  Future<Json> exportMyData() => raw('GET', '/api/v1/me/export');

  Future<DeleteAccountResult> deleteMyAccount({
    required String confirmPhrase,
    String? password,
  }) async {
    final json = await raw(
      'DELETE',
      '/api/v1/me/delete',
      body: AccountApiPayloads.deleteAccount(
        confirmPhrase: confirmPhrase,
        password: password,
      ),
    );
    return DeleteAccountResult.fromJson(json);
  }

  Future<ComplianceStatus> getComplianceStatus() async {
    final json = await raw('GET', '/api/v1/v6/me/compliance');
    return ComplianceStatus.fromJson(json);
  }
}

String _s(dynamic v, [String fallback = '']) =>
    v is String && v.trim().isNotEmpty ? v.trim() : fallback;

String? _sn(dynamic v) =>
    v is String && v.trim().isNotEmpty ? v.trim() : null;

int _i(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

DateTime? _dt(dynamic v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is num) {
    return DateTime.fromMillisecondsSinceEpoch(
      v.toInt(),
      isUtc: true,
    ).toLocal();
  }
  return DateTime.tryParse('$v')?.toLocal();
}
