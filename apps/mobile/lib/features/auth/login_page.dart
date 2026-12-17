import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/audio/ambient_sound.dart';
import '../../core/config/server_config.dart';
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/delight.dart';
import '../../core/widgets/server_settings_sheet.dart';
import '../common/motion.dart';
import 'turnstile_bridge.dart';

final RegExp _kEmailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Full circle in radians (2 * pi), readable inside the portal math.
const double _kTau = math.pi * 2;

enum _AuthMode { login, register }

/// Brand entry screen — the arched window of DNK Radio.
///
/// Sign in or register via email/username + password (plus an inline 6-digit
/// email-OTP step whenever two-factor authentication is enabled).
/// The server settings sheet is reachable by holding the version string for 2.5s.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with SingleTickerProviderStateMixin {
  final TextEditingController _identifier = TextEditingController();
  final TextEditingController _displayName = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  final TextEditingController _otp = TextEditingController();

  final FocusNode _loginIdentifierFocus = FocusNode();
  final FocusNode _loginPasswordFocus = FocusNode();
  final FocusNode _regIdentifierFocus = FocusNode();
  final FocusNode _displayNameFocus = FocusNode();
  final FocusNode _regPasswordFocus = FocusNode();
  final FocusNode _confirmFocus = FocusNode();
  final FocusNode _otpFocus = FocusNode();

  late final AnimationController _portal = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 22),
  );

  _AuthMode _mode = _AuthMode.login;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _submitting = false;
  bool _useRecoveryCode = false;
  Pending2faChallenge? _challenge2fa;
  int _otpRemainingSec = 0;
  Timer? _otpCountdown;
  String? _formError;
  Map<String, String> _fieldErrors = const <String, String>{};
  Timer? _versionHold;

  // Cloudflare Turnstile (lazy-loaded on Web & Android ONLY when server enables it)
  bool _turnstileEnabled = false;
  bool _turnstileConfigResolved = false;
  String _turnstileSiteKey = '';
  String _turnstileToken = '';
  String _turnstileStatus = 'idle';
  StreamSubscription<TurnstileState>? _turnstileSub;
  Future<void>? _turnstileInitFuture;
  AuthState? _boundAuth;
  bool _navigatedToShell = false;

  void _navigateToShellOnce() {
    if (_navigatedToShell) return;
    _navigatedToShell = true;
    AppNav.root(Routes.shell);
  }

  void _onAuthStateChanged() {
    if (!mounted || _navigatedToShell) return;
    final auth = _boundAuth;
    if (auth == null || !auth.isLoggedIn || _challenge2fa != null) return;
    if (_turnstileEnabled) {
      TurnstileBridge.destroy();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _navigateToShellOnce();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = context.read<AuthState>();
      if (auth.isLoggedIn) {
        _navigateToShellOnce();
        return;
      }
      final notice = auth.consumeSignOutNotice();
      if (notice != null && notice.isNotEmpty) {
        setState(() => _formError = notice);
        showSnack(context, notice, isError: true);
      }
      if (kIsWeb || TurnstileBridge.supportsInteractiveChallenge) {
        _turnstileInitFuture = _initTurnstileIfEnabled();
      }
    });
  }

  Future<void> _initTurnstileIfEnabled() async {
    try {
      final cfg = await context.api
          .authSecurityConfig()
          .timeout(const Duration(seconds: 4));
      if (!mounted) return;
      _turnstileConfigResolved = true;
      final enabled = cfg['turnstileEnabled'] == true;
      final siteKey = (cfg['turnstileSiteKey'] ?? '').toString().trim();
      if (!enabled || siteKey.isEmpty) return;
      _turnstileSub ??= TurnstileBridge.stateStream.listen((state) {
        if (!mounted) return;
        setState(() {
          _turnstileToken = state.token;
          _turnstileStatus = state.status;
        });
      });
      setState(() {
        _turnstileEnabled = true;
        _turnstileSiteKey = siteKey;
        _turnstileStatus = kIsWeb ? 'loading' : 'ready';
      });
      if (kIsWeb) {
        await TurnstileBridge.render(
          siteKey: siteKey,
          action: _mode == _AuthMode.register ? 'register' : 'login',
        );
      }
    } catch (_) {
      // Offline or cold-start timeout — keep clean login flow and re-probe on submit.
    } finally {
      _turnstileInitFuture = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthState>();
    if (!identical(_boundAuth, auth)) {
      _boundAuth?.removeListener(_onAuthStateChanged);
      _boundAuth = auth;
      auth.addListener(_onAuthStateChanged);
    }
    if (reduceMotion(context)) {
      if (_portal.isAnimating) _portal.stop();
    } else if (!_portal.isAnimating) {
      _portal.repeat();
    }
  }

  @override
  void dispose() {
    _boundAuth?.removeListener(_onAuthStateChanged);
    _boundAuth = null;
    _versionHold?.cancel();
    _otpCountdown?.cancel();
    unawaited(_turnstileSub?.cancel());
    if (_turnstileEnabled) {
      TurnstileBridge.destroy();
    }
    _portal.dispose();
    _identifier.dispose();
    _displayName.dispose();
    _password.dispose();
    _confirm.dispose();
    _otp.dispose();
    _loginIdentifierFocus.dispose();
    _loginPasswordFocus.dispose();
    _regIdentifierFocus.dispose();
    _displayNameFocus.dispose();
    _regPasswordFocus.dispose();
    _confirmFocus.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- email / password
  void _setMode(_AuthMode mode) {
    if (_mode == mode) return;
    Haptics.tap();
    FocusScope.of(context).unfocus();
    setState(() {
      _mode = mode;
      _formError = null;
      _fieldErrors = const <String, String>{};
      if (_turnstileEnabled) {
        _turnstileToken = '';
        _turnstileStatus = kIsWeb ? 'loading' : 'ready';
      }
    });
    if (kIsWeb && _turnstileEnabled && _turnstileSiteKey.isNotEmpty) {
      unawaited(
        TurnstileBridge.render(
          siteKey: _turnstileSiteKey,
          action: mode == _AuthMode.register ? 'register' : 'login',
        ),
      );
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    FocusScope.of(context).unfocus();

    final identifier = _identifier.text.trim();
    final password = _password.text;
    final register = _mode == _AuthMode.register;
    final errors = <String, String>{};

    if (register) {
      if (!_kEmailPattern.hasMatch(identifier)) {
        errors['identifier'] = 'Email chưa đúng định dạng.';
      }
      if (password.length < 8) {
        errors['password'] = 'Mật khẩu phải có ít nhất 8 ký tự.';
      }
      if (_confirm.text != password) {
        errors['confirmPassword'] = 'Mật khẩu xác nhận không khớp.';
      }
      if (_displayName.text.trim().length > 32) {
        errors['displayName'] = 'Tên hiển thị tối đa 32 ký tự.';
      }
    } else {
      if (identifier.isEmpty) {
        errors['identifier'] = 'Vui lòng nhập email hoặc tên đăng nhập.';
      }
      if (password.isEmpty) {
        errors['password'] = 'Vui lòng nhập mật khẩu.';
      }
    }

    if (errors.isNotEmpty) {
      Haptics.impact();
      setState(() {
        _fieldErrors = errors;
        _formError = null;
      });
      return;
    }

    Haptics.impact();
    setState(() {
      _submitting = true;
      _formError = null;
      _fieldErrors = const <String, String>{};
    });

    // Avoid fast-tap or cold-start race where /auth/security-config was still in flight
    // or timed out before submit (prevents premature 403 TURNSTILE_REQUIRED & false strikes).
    if (!_turnstileEnabled && (kIsWeb || TurnstileBridge.supportsInteractiveChallenge)) {
      final pending = _turnstileInitFuture;
      if (pending != null) {
        await pending;
      } else if (!_turnstileConfigResolved) {
        _turnstileInitFuture = _initTurnstileIfEnabled();
        await _turnstileInitFuture;
      }
      if (!mounted) return;
    }

    var turnstileToken = _turnstileEnabled
        ? (_turnstileToken.isNotEmpty ? _turnstileToken : TurnstileBridge.currentToken)
        : '';
    if (_turnstileEnabled && turnstileToken.isEmpty && !TurnstileBridge.supportsInteractiveChallenge) {
      Haptics.impact();
      setState(() {
        _submitting = false;
        _formError = 'Vui lòng hoàn tất xác minh bảo mật Cloudflare Turnstile bên dưới.';
        _fieldErrors = const <String, String>{};
      });
      return;
    }

    if (_turnstileEnabled && turnstileToken.isEmpty && TurnstileBridge.supportsInteractiveChallenge) {
      turnstileToken = await TurnstileBridge.requestInteractiveToken(
        siteKey: _turnstileSiteKey,
        action: register ? 'register' : 'login',
        baseUrl: ServerConfig.apiBaseUrl,
      );
      if (!mounted) return;
      if (turnstileToken.isEmpty) {
        setState(() {
          _submitting = false;
          _formError = 'Vui lòng hoàn tất xác minh bảo mật Cloudflare Turnstile để tiếp tục.';
          _fieldErrors = const <String, String>{};
        });
        return;
      }
    }

    final auth = context.read<AuthState>();
    var authSucceeded = false;
    try {
      if (register) {
        final name = _displayName.text.trim();
        await auth.register(
          email: identifier,
          password: password,
          displayName: name.isEmpty ? null : name,
          cfTurnstileToken: turnstileToken.isEmpty ? null : turnstileToken,
        );
      } else {
        await auth.loginWithPassword(
          identifier: identifier,
          password: password,
          cfTurnstileToken: turnstileToken.isEmpty ? null : turnstileToken,
        );
      }
      authSucceeded = true;
      if (_turnstileEnabled) {
        TurnstileBridge.destroy();
      }
      if (mounted) {
        try {
          TextInput.finishAutofillContext();
        } catch (_) {}
        try {
          Haptics.heavy();
          AmbientSound.instance.wake();
        } catch (_) {}
        try {
          SuccessBurst.show(
            context,
            message: register ? 'Tài khoản đã sẵn sàng!' : 'Chào mừng trở lại!',
          );
        } catch (_) {}
      }
      // Always transition to the main shell using the global navigator even if
      // this LoginPage instance was replaced while the request was in flight.
      if (auth.isLoggedIn) {
        _navigateToShellOnce();
      }
    } on TwoFactorRequiredException catch (e) {
      authSucceeded = true;
      if (_turnstileEnabled) {
        TurnstileBridge.destroy();
      }
      if (!mounted) return;
      _enter2faStep(e.challenge);
    } on ApiException catch (e) {
      if (!mounted) return;
      final mapped = <String, String>{};
      final raw = e.details?['fields'];
      if (raw is Map) {
        for (final entry in raw.entries) {
          final value = entry.value;
          if (value == null) continue;
          mapped[_fieldKey('${entry.key}')] = '$value';
        }
      }
      setState(() {
        _submitting = false;
        _fieldErrors = mapped;
        _formError = _friendlyAuthError(e);
      });
      if (!_turnstileEnabled &&
          (e.code == 'TURNSTILE_REQUIRED' ||
              e.code == 'TURNSTILE_FAILED' ||
              e.code == 'TURNSTILE_REPLAY' ||
              e.code == 'TURNSTILE_HOSTNAME_MISMATCH' ||
              e.code == 'TURNSTILE_ACTION_MISMATCH') &&
          (kIsWeb || TurnstileBridge.supportsInteractiveChallenge)) {
        _turnstileConfigResolved = false;
        _turnstileInitFuture ??= _initTurnstileIfEnabled();
      }
      showSnack(context, _friendlyAuthError(e), isError: true);
    } catch (e) {
      if (!mounted) return;
      if (auth.isLoggedIn) {
        _navigateToShellOnce();
        return;
      }
      const message = 'Không thể đăng nhập lúc này. Vui lòng thử lại.';
      setState(() {
        _submitting = false;
        _formError = message;
      });
      showSnack(context, message, isError: true);
      debugPrint('email/password auth failed: $e');
    } finally {
      if (_turnstileEnabled && !authSucceeded) {
        TurnstileBridge.reset();
        if (mounted) {
          setState(() {
            _turnstileToken = '';
            _turnstileStatus = 'reset';
          });
        }
      }
      if (mounted && _submitting) setState(() => _submitting = false);
    }
  }

  void _enter2faStep(Pending2faChallenge challenge) {
    _otpCountdown?.cancel();
    _otp.clear();
    setState(() {
      _submitting = false;
      _challenge2fa = challenge;
      _useRecoveryCode = false;
      _otpRemainingSec = challenge.expiresInSec.clamp(0, 3600);
      _formError = null;
      _fieldErrors = const <String, String>{};
    });
    _otpCountdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_otpRemainingSec <= 1) {
        timer.cancel();
        setState(() => _otpRemainingSec = 0);
      } else {
        setState(() => _otpRemainingSec--);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _otpFocus.requestFocus();
    });
  }

  void _cancel2faStep() {
    Haptics.tap();
    _otpCountdown?.cancel();
    _otpCountdown = null;
    _otp.clear();
    context.read<AuthState>().clearPending2fa();
    setState(() {
      _challenge2fa = null;
      _otpRemainingSec = 0;
      _useRecoveryCode = false;
      _formError = null;
      _fieldErrors = const <String, String>{};
      if (_turnstileEnabled) {
        _turnstileToken = '';
        _turnstileStatus = kIsWeb ? 'loading' : 'ready';
      }
    });
    if (kIsWeb && _turnstileEnabled && _turnstileSiteKey.isNotEmpty) {
      unawaited(
        TurnstileBridge.render(
          siteKey: _turnstileSiteKey,
          action: _mode == _AuthMode.register ? 'register' : 'login',
        ),
      );
    }
  }

  Future<void> _submit2fa() async {
    final challenge = _challenge2fa;
    if (_submitting || challenge == null) return;
    FocusScope.of(context).unfocus();

    final code = _otp.text.trim();
    if (!_useRecoveryCode && !RegExp(r'^\d{6}$').hasMatch(code)) {
      Haptics.impact();
      setState(() {
        _fieldErrors = const {'otp': 'Vui lòng nhập đủ 6 chữ số của mã OTP.'};
        _formError = null;
      });
      return;
    }
    if (_useRecoveryCode && code.length < 4) {
      Haptics.impact();
      setState(() {
        _fieldErrors = const {'otp': 'Vui lòng nhập mã khôi phục hợp lệ.'};
        _formError = null;
      });
      return;
    }

    Haptics.impact();
    setState(() {
      _submitting = true;
      _formError = null;
      _fieldErrors = const <String, String>{};
    });

    final auth = context.read<AuthState>();
    try {
      await auth.verifyTwoFactor(
        challengeId: challenge.challengeId,
        code: code,
      );
      _otpCountdown?.cancel();
      if (mounted) {
        TextInput.finishAutofillContext();
        Haptics.heavy();
        AmbientSound.instance.wake();
        SuccessBurst.show(context, message: 'Chào mừng trở lại!');
      }
      if (auth.isLoggedIn) {
        _navigateToShellOnce();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      final message = _friendlyAuthError(e);
      setState(() {
        _submitting = false;
        _formError = message;
      });
      showSnack(context, message, isError: true);
    } catch (e) {
      if (!mounted) return;
      const message = 'Không thể xác thực mã 2FA lúc này. Vui lòng thử lại.';
      setState(() {
        _submitting = false;
        _formError = message;
      });
      showSnack(context, message, isError: true);
      debugPrint('2fa verify failed: $e');
    } finally {
      if (mounted && _submitting) setState(() => _submitting = false);
    }
  }

  static String _formatCountdown(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final m = (safe ~/ 60).toString().padLeft(2, '0');
    final s = (safe % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// Vietnamese, inline-friendly message for auth failures.
  ///
  /// The hosted build can briefly answer 502 while a tunnel reconnects, so
  /// server/network problems get a specific, calm sentence instead of a
  /// generic "please try again".
  static String _friendlyAuthError(ApiException e) {
    if (e.isNetwork) {
      return 'Không kết nối được máy chủ. Kiểm tra Wi-Fi / dữ liệu di động rồi thử lại.';
    }
    if (e.statusCode >= 500) {
      return 'Máy chủ đang khởi động lại. Vui lòng thử lại sau vài giây.';
    }
    return e.friendly;
  }

  static String _fieldKey(String raw) {
    switch (raw) {
      case 'email':
      case 'username':
      case 'identifier':
        return 'identifier';
      case 'display_name':
      case 'displayName':
        return 'displayName';
      case 'confirm_password':
      case 'confirmPassword':
        return 'confirmPassword';
      case 'password':
      case 'newPassword':
        return 'password';
      default:
        return raw;
    }
  }

  // ---------------------------------------------------------------- footer
  void _openDisclaimer() {
    Haptics.tap();
    Navigator.of(context).pushNamed(Routes.disclaimer);
  }

  void _startVersionHold() {
    if (!ServerConfig.allowsCustomEndpoints) return;
    _versionHold?.cancel();
    _versionHold = Timer(const Duration(milliseconds: 2500), _openServerSettings);
  }

  void _cancelVersionHold() {
    _versionHold?.cancel();
    _versionHold = null;
  }

  void _openServerSettings() {
    _versionHold = null;
    if (!mounted || !ServerConfig.allowsCustomEndpoints) return;
    Haptics.heavy();
    ServerSettingsSheet.show(context);
  }

  // ---------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final palette = DayPhaseScope.paletteOf(context);
    final size = MediaQuery.sizeOf(context);
    final compact = size.height < 730;
    final reduced = reduceMotion(context);
    final portalWidth = _portalWidth(size, compact);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: palette.ink,
        body: NightBackdrop(
          intensity: 0.95,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(compact ? 18 : 22, 4, compact ? 18 : 22, 22),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: math.max(0, constraints.maxHeight - 10)),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FadeSlideIn(
                            index: 0,
                            child: _PortalScene(
                              width: portalWidth,
                              anim: _portal,
                              reduced: reduced,
                              palette: palette,
                            ),
                          ),
                          SizedBox(height: compact ? 2 : 6),
                          FadeSlideIn(index: 1, child: _wordmark(compact)),
                          SizedBox(height: compact ? 12 : 16),
                          if (_challenge2fa == null) ...[
                            FadeSlideIn(
                              index: 2,
                              child: _AuthModeToggle(
                                register: _mode == _AuthMode.register,
                                onChanged: (value) =>
                                    _setMode(value ? _AuthMode.register : _AuthMode.login),
                              ),
                            ),
                            SizedBox(height: compact ? 10 : 12),
                            FadeSlideIn(index: 3, child: _formCard(auth)),
                          ] else
                            FadeSlideIn(index: 2, child: _twoFactorCard(auth, _challenge2fa!)),
                          SizedBox(height: compact ? 12 : 16),
                          FadeSlideIn(index: 4, child: _footer()),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double _portalWidth(Size size, bool compact) {
    var width = math.min(size.width - 56, compact ? 218.0 : 258.0);
    final maxHeight = size.height * (compact ? 0.24 : 0.28);
    if (maxHeight < width * 0.80) width = maxHeight / 0.80;
    return width.clamp(176.0, 258.0);
  }

  Widget _wordmark(bool compact) {
    return Column(
      children: [
        GoldText(
          'DNK RADIO',
          style: AppTheme.brandDisplay(compact ? 22 : 25.5, color: DnkColors.goldBright)
              .copyWith(letterSpacing: compact ? 5.8 : 7.0),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DnkRadius.pill),
            color: DnkColors.gold.withValues(alpha: 0.08),
            border: Border.all(
              color: DnkColors.gold.withValues(alpha: 0.24),
              width: 0.75,
            ),
          ),
          child: Text(
            'NGÔI NHÀ ÂM NHẠC CỦA BẠN',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: compact ? 8.5 : 9.2,
              fontWeight: FontWeight.w700,
              letterSpacing: 2.4,
              color: DnkColors.goldBright.withValues(alpha: 0.92),
            ),
          ),
        ),
        const SizedBox(height: 10),
        const AnimatedGoldHairline(width: 104, thickness: 1.15),
        const SizedBox(height: 10),
        Text(
          'Bước qua cánh cổng vòm để gặp những giọng ca đang thức cùng bạn.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: compact ? 11.8 : 12.6,
            height: 1.55,
            fontWeight: FontWeight.w400,
            color: DnkColors.textSecondary.withValues(alpha: 0.88),
          ),
        ),
      ],
    );
  }

  Widget _twoFactorCard(AuthState auth, Pending2faChallenge challenge) {
    final busy = _submitting || auth.busy;
    final expired = _otpRemainingSec <= 0;
    return _ObsidianGlassCard(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      DnkColors.gold.withValues(alpha: 0.24),
                      DnkColors.goldDeep.withValues(alpha: 0.12),
                    ],
                  ),
                  border: Border.all(
                    color: DnkColors.goldBright.withValues(alpha: 0.50),
                  ),
                ),
                child: const Icon(
                  Icons.verified_user_outlined,
                  size: 19,
                  color: DnkColors.goldBright,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Xác thực 2 lớp (2FA)',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.1,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Đã gửi mã tới ${challenge.maskedEmail}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11.5,
                        color: DnkColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: (expired ? DnkColors.danger : DnkColors.gold)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  border: Border.all(
                    color: (expired ? DnkColors.danger : DnkColors.gold)
                        .withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  expired ? 'Hết hạn' : _formatCountdown(_otpRemainingSec),
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11.2,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: expired ? DnkColors.danger : DnkColors.goldBright,
                  ),
                ),
              ),
            ],
          ),
          if (kDebugMode && (challenge.devCode ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            GestureDetector(
              onTap: () {
                _otp.text = challenge.devCode!;
                setState(() {
                  _useRecoveryCode = false;
                  _fieldErrors = const <String, String>{};
                });
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: DnkColors.gold.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(DnkRadius.sm),
                  border: Border.all(
                    color: DnkColors.gold.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.developer_mode_rounded,
                      size: 15,
                      color: DnkColors.goldBright,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Debug OTP: ${challenge.devCode} (chạm để điền)',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: DnkColors.goldBright,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          _AuthField(
            controller: _otp,
            focusNode: _otpFocus,
            label: _useRecoveryCode ? 'Mã khôi phục' : 'Mã OTP 6 chữ số',
            hint: _useRecoveryCode ? 'XXXX-XXXX' : '000000',
            icon: _useRecoveryCode
                ? Icons.vpn_key_outlined
                : Icons.pin_outlined,
            keyboardType: _useRecoveryCode
                ? TextInputType.text
                : TextInputType.number,
            textCapitalization: _useRecoveryCode
                ? TextCapitalization.characters
                : TextCapitalization.none,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.oneTimeCode],
            errorText: _fieldErrors['otp'],
            enabled: !busy,
            onSubmitted: (_) => _submit2fa(),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: busy
                  ? null
                  : () {
                      Haptics.tap();
                      _otp.clear();
                      setState(() {
                        _useRecoveryCode = !_useRecoveryCode;
                        _fieldErrors = const <String, String>{};
                        _formError = null;
                      });
                    },
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: DnkColors.gold,
              ),
              child: Text(
                _useRecoveryCode
                    ? 'Dùng mã OTP 6 số qua email'
                    : 'Dùng mã khôi phục 2FA',
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (expired)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: _ErrorBanner(
                message:
                    'Mã xác thực đã hết hạn. Quay lại đăng nhập để yêu cầu mã mới.',
              ),
            )
          else if (_formError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _ErrorBanner(message: _formError!),
            ),
          const SizedBox(height: 14),
          BreathingCta(
            enabled: !busy && !expired,
            child: _SubmitButton(
              label: 'Xác nhận & Đăng nhập',
              icon: Icons.verified_rounded,
              loading: _submitting,
              onPressed: (busy || expired) ? null : _submit2fa,
            ),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: busy ? null : _cancel2faStep,
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: const Text('Quay lại đăng nhập'),
            style: TextButton.styleFrom(
              foregroundColor: DnkColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _formCard(AuthState auth) {
    final busy = _submitting || auth.busy;
    final register = _mode == _AuthMode.register;
    return _ObsidianGlassCard(
      padding: const EdgeInsets.fromLTRB(17, 15, 17, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                register ? Icons.auto_awesome_rounded : Icons.nightlight_round,
                size: 14,
                color: DnkColors.goldBright,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  register
                      ? 'Mở khóa không gian âm nhạc riêng của bạn'
                      : 'Chào mừng trở lại ngôi nhà âm nhạc',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.1,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          AutofillGroup(
            child: AnimatedSize(
              duration: const Duration(milliseconds: 380),
              curve: const Cubic(0.20, 0.90, 0.15, 1.0),
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: const Cubic(0.20, 0.90, 0.15, 1.0),
                switchOutCurve: Curves.easeOut,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topCenter,
                  children: [...previous, ?current],
                ),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SizeTransition(
                    sizeFactor: animation,
                    alignment: Alignment.topCenter,
                    child: child,
                  ),
                ),
                child: Padding(
                  key: ValueKey<bool>(register),
                  padding: const EdgeInsets.only(top: 6),
                  child: register ? _registerFields(busy) : _loginFields(busy),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _formError == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _ErrorBanner(message: _formError!),
                  ),
          ),
          if (_turnstileEnabled) ...[
            const SizedBox(height: 13),
            _TurnstileStatusBox(
              verified: _turnstileToken.isNotEmpty,
              status: _turnstileStatus,
            ),
          ],
          const SizedBox(height: 16),
          BreathingCta(
            enabled: !busy,
            child: _SubmitButton(
              label: register ? 'Tạo tài khoản' : 'Đăng nhập',
              icon: register ? Icons.person_add_alt_1_rounded : Icons.login_rounded,
              loading: _submitting,
              onPressed: busy ? null : _submit,
            ),
          ),
        ],
      ),
    );
  }

  Widget _loginFields(bool busy) {
    return Column(
      key: const ValueKey<String>('login-fields'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AuthField(
          controller: _identifier,
          focusNode: _loginIdentifierFocus,
          label: 'Email hoặc tên đăng nhập',
          hint: 'ban@dnkradio.app',
          icon: Icons.alternate_email_rounded,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.username, AutofillHints.email],
          errorText: _fieldErrors['identifier'],
          enabled: !busy,
          onSubmitted: (_) => _loginPasswordFocus.requestFocus(),
        ),
        const SizedBox(height: 13),
        _AuthField(
          controller: _password,
          focusNode: _loginPasswordFocus,
          label: 'Mật khẩu',
          hint: 'Nhập mật khẩu',
          icon: Icons.lock_outline_rounded,
          obscure: _obscurePassword,
          onToggleObscure: () {
            Haptics.tap();
            setState(() => _obscurePassword = !_obscurePassword);
          },
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.password],
          errorText: _fieldErrors['password'],
          enabled: !busy,
          onSubmitted: (_) => _submit(),
        ),
      ],
    );
  }

  Widget _registerFields(bool busy) {
    return Column(
      key: const ValueKey<String>('register-fields'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AuthField(
          controller: _displayName,
          focusNode: _displayNameFocus,
          label: 'Tên hiển thị',
          hint: 'Không bắt buộc',
          icon: Icons.badge_outlined,
          textInputAction: TextInputAction.next,
          textCapitalization: TextCapitalization.words,
          autofillHints: const [AutofillHints.name],
          errorText: _fieldErrors['displayName'],
          enabled: !busy,
          onSubmitted: (_) => _regIdentifierFocus.requestFocus(),
        ),
        const SizedBox(height: 13),
        _AuthField(
          controller: _identifier,
          focusNode: _regIdentifierFocus,
          label: 'Email (dùng để đăng nhập)',
          hint: 'ban@dnkradio.app',
          icon: Icons.alternate_email_rounded,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.email, AutofillHints.newUsername],
          errorText: _fieldErrors['identifier'],
          enabled: !busy,
          onSubmitted: (_) => _regPasswordFocus.requestFocus(),
        ),
        const SizedBox(height: 13),
        _AuthField(
          controller: _password,
          focusNode: _regPasswordFocus,
          label: 'Mật khẩu',
          hint: 'Tối thiểu 8 ký tự',
          icon: Icons.lock_outline_rounded,
          obscure: _obscurePassword,
          onToggleObscure: () {
            Haptics.tap();
            setState(() => _obscurePassword = !_obscurePassword);
          },
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.newPassword],
          errorText: _fieldErrors['password'],
          enabled: !busy,
          onSubmitted: (_) => _confirmFocus.requestFocus(),
        ),
        _PasswordStrengthMeter(controller: _password),
        const SizedBox(height: 13),
        _AuthField(
          controller: _confirm,
          focusNode: _confirmFocus,
          label: 'Nhập lại mật khẩu',
          hint: 'Nhập lại mật khẩu',
          icon: Icons.lock_reset_rounded,
          obscure: _obscureConfirm,
          onToggleObscure: () {
            Haptics.tap();
            setState(() => _obscureConfirm = !_obscureConfirm);
          },
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.newPassword],
          errorText: _fieldErrors['confirmPassword'],
          enabled: !busy,
          onSubmitted: (_) => _submit(),
        ),
      ],
    );
  }

  Widget _footer() {
    final palette = DayPhaseScope.paletteOf(context);
    return Column(
      children: [
        const OrnamentDivider(width: 108, opacity: 0.30),
        const SizedBox(height: 2),
        TextButton(
          onPressed: _openDisclaimer,
          style: TextButton.styleFrom(
            foregroundColor: DnkColors.textTertiary,
            visualDensity: VisualDensity.compact,
          ),
          child: Text(
            'Tuyên bố miễn trừ trách nhiệm',
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11.5,
              color: DnkColors.textTertiary.withValues(alpha: 0.92),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => _startVersionHold(),
          onPointerUp: (_) => _cancelVersionHold(),
          onPointerCancel: (_) => _cancelVersionHold(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
            child: Text(
              'DNK RADIO $appVersionLabel · ${palette.phase.label.toUpperCase()}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 9.5,
                letterSpacing: 1.5,
                color: DnkColors.textTertiary.withValues(alpha: 0.62),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================================ form bits
/// Obsidian-glassmorphic card with liquid-gold border shimmer and top glass sheen.
class _ObsidianGlassCard extends StatelessWidget {
  const _ObsidianGlassCard({
    required this.child,
    required this.padding,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(DnkRadius.lg);
    return AnimatedGradientBorder(
      borderRadius: radius,
      strokeWidth: 1.35,
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF151020).withValues(alpha: 0.86),
                  const Color(0xFF0C0914).withValues(alpha: 0.90),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.48),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
                BoxShadow(
                  color: DnkColors.gold.withValues(alpha: 0.08),
                  blurRadius: 24,
                  spreadRadius: -4,
                ),
              ],
            ),
            child: Stack(
              children: [
                // Top inner glass specular highlight
                Positioned(
                  left: 20,
                  right: 20,
                  top: 0,
                  child: Container(
                    height: 1.2,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          const Color(0xFFFFF5D8).withValues(alpha: 0.36),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(padding: padding, child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TurnstileStatusBox extends StatelessWidget {
  const _TurnstileStatusBox({
    required this.verified,
    required this.status,
  });

  final bool verified;
  final String status;

  @override
  Widget build(BuildContext context) {
    final isError = status == 'error';
    final accent = verified
        ? const Color(0xFF3FE085)
        : (isError ? DnkColors.danger : DnkColors.goldBright);
    final label = verified
        ? 'Cloudflare Turnstile đã xác minh an toàn.'
        : (isError
            ? 'Không tải được xác minh Turnstile — hãy thử lại.'
            : (!kIsWeb &&
                    (status == 'ready' ||
                        status == 'reset' ||
                        status == 'cancelled' ||
                        status == 'expired')
                ? 'Bảo vệ bởi Cloudflare Turnstile — sẽ xác minh khi đăng nhập.'
                : 'Đang xác minh chống bot Cloudflare Turnstile…'));
    final badge = verified
        ? 'An toàn'
        : (isError ? 'Lỗi' : (status == 'loading' ? 'Đang tải' : 'Bảo vệ'));

    return Container(
      key: const ValueKey<String>('login-turnstile-status'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF100C1A).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(DnkRadius.md),
        border: Border.all(
          color: accent.withValues(alpha: verified ? 0.45 : 0.32),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.08),
            blurRadius: 12,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: 0.14),
              border: Border.all(color: accent.withValues(alpha: 0.36)),
            ),
            child: Icon(
              verified
                  ? Icons.verified_user_rounded
                  : (isError ? Icons.gpp_maybe_outlined : Icons.shield_outlined),
              size: 16,
              color: accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 11.4,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: DnkColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 3),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(DnkRadius.pill),
              border: Border.all(color: accent.withValues(alpha: 0.36), width: 0.7),
            ),
            child: Text(
              badge,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 9.8,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Inline live password strength meter for the Registration flow.
class _PasswordStrengthMeter extends StatelessWidget {
  const _PasswordStrengthMeter({required this.controller});

  final TextEditingController controller;

  static ({int score, String label, Color color}) _evaluate(String value) {
    if (value.isEmpty) {
      return (score: 0, label: 'Tối thiểu 8 ký tự', color: DnkColors.textTertiary);
    }
    var score = 0;
    if (value.length >= 8) score++;
    if (RegExp(r'[A-Z]').hasMatch(value) && RegExp(r'[a-z]').hasMatch(value)) score++;
    if (RegExp(r'\d').hasMatch(value)) score++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(value) || value.length >= 12) score++;

    if (value.length < 8) {
      return (score: 1, label: 'Chưa đủ 8 ký tự', color: DnkColors.danger);
    }
    return switch (score) {
      <= 1 => (score: 1, label: 'Yếu · thêm chữ hoa hoặc số', color: DnkColors.danger),
      2 => (score: 2, label: 'Trung bình · nên thêm ký tự đặc biệt', color: DnkColors.warning),
      3 => (score: 3, label: 'Khá mạnh', color: DnkColors.goldBright),
      _ => (score: 4, label: 'Mạnh · Bảo mật cao', color: DnkColors.success),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final text = value.text;
        if (text.isEmpty) return const SizedBox.shrink();
        final info = _evaluate(text);
        return Padding(
          padding: const EdgeInsets.only(top: 8, left: 2, right: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  for (var i = 1; i <= 4; i++) ...[
                    if (i > 1) const SizedBox(width: 5),
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        height: 4,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: i <= info.score
                              ? info.color
                              : DnkColors.surface3.withValues(alpha: 0.9),
                          boxShadow: i <= info.score
                              ? [
                                  BoxShadow(
                                    color: info.color.withValues(alpha: 0.35),
                                    blurRadius: 6,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 5),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      info.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.8,
                        fontWeight: FontWeight.w600,
                        color: info.color,
                      ),
                    ),
                  ),
                  Text(
                    '${text.length} ký tự',
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10.2,
                      fontFeatures: [FontFeature.tabularFigures()],
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AuthModeToggle extends StatelessWidget {
  const _AuthModeToggle({required this.register, required this.onChanged});

  final bool register;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF100C1A).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(
          color: DnkColors.gold.withValues(alpha: 0.24),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            alignment: register ? Alignment.centerRight : Alignment.centerLeft,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFFFFF3C6),
                      Color(0xFFE4B352),
                      Color(0xFFB5773F),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(DnkRadius.pill),
                  border: Border.all(
                    color: const Color(0xFFFFF8DF).withValues(alpha: 0.65),
                    width: 0.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: DnkColors.gold.withValues(alpha: 0.34),
                      blurRadius: 14,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              _tab('Đăng nhập', !register, () => onChanged(false)),
              _tab('Đăng ký', register, () => onChanged(true)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tab(String label, bool selected, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 220),
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 13.8,
              letterSpacing: 0.15,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              color: selected ? DnkColors.textOnGold : DnkColors.textSecondary,
            ),
            child: Text(label),
          ),
        ),
      ),
    );
  }
}

class _AuthField extends StatefulWidget {
  const _AuthField({
    required this.controller,
    required this.label,
    this.hint,
    this.icon,
    this.obscure = false,
    this.onToggleObscure,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.errorText,
    this.enabled = true,
    this.focusNode,
    this.onSubmitted,
    this.textCapitalization = TextCapitalization.none,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final IconData? icon;
  final bool obscure;
  final VoidCallback? onToggleObscure;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final String? errorText;
  final bool enabled;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final TextCapitalization textCapitalization;

  @override
  State<_AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<_AuthField> {
  FocusNode? _ownedNode;
  bool _focused = false;

  FocusNode get _effectiveNode => widget.focusNode ?? (_ownedNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _effectiveNode.addListener(_onFocusChange);
    _focused = _effectiveNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant _AuthField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownedNode)?.removeListener(_onFocusChange);
      _effectiveNode.addListener(_onFocusChange);
      _focused = _effectiveNode.hasFocus;
    }
  }

  void _onFocusChange() {
    if (!mounted) return;
    final next = _effectiveNode.hasFocus;
    if (next != _focused) setState(() => _focused = next);
  }

  @override
  void dispose() {
    (widget.focusNode ?? _ownedNode)?.removeListener(_onFocusChange);
    _ownedNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasError = (widget.errorText ?? '').isNotEmpty;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DnkRadius.md),
        boxShadow: _focused
            ? [
                BoxShadow(
                  color: (hasError ? DnkColors.danger : DnkColors.gold)
                      .withValues(alpha: 0.16),
                  blurRadius: 14,
                  spreadRadius: -2,
                ),
              ]
            : null,
      ),
      child: TextField(
        controller: widget.controller,
        focusNode: _effectiveNode,
        enabled: widget.enabled,
        obscureText: widget.obscure,
        keyboardType: widget.keyboardType,
        textInputAction: widget.textInputAction,
        autofillHints: widget.autofillHints,
        onSubmitted: widget.onSubmitted,
        textCapitalization: widget.textCapitalization,
        autocorrect: false,
        enableSuggestions: false,
        cursorColor: DnkColors.goldBright,
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
          color: DnkColors.textPrimary,
        ),
        decoration: InputDecoration(
          filled: true,
          fillColor: _focused
              ? const Color(0xFF1A1426).withValues(alpha: 0.94)
              : const Color(0xFF120D1B).withValues(alpha: 0.86),
          labelText: widget.label,
          hintText: widget.hint,
          errorText: widget.errorText,
          errorMaxLines: 2,
          labelStyle: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 13.5,
            color: hasError
                ? DnkColors.danger
                : (_focused ? DnkColors.goldBright : DnkColors.textSecondary),
          ),
          hintStyle: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 13.5,
            color: DnkColors.textTertiary.withValues(alpha: 0.72),
          ),
          errorStyle: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 11.2,
            height: 1.35,
            fontWeight: FontWeight.w500,
            color: DnkColors.danger,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DnkRadius.md),
            borderSide: BorderSide(
              color: DnkColors.gold.withValues(alpha: 0.16),
              width: 1.0,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DnkRadius.md),
            borderSide: const BorderSide(
              color: DnkColors.goldBright,
              width: 1.45,
            ),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DnkRadius.md),
            borderSide: BorderSide(
              color: DnkColors.danger.withValues(alpha: 0.85),
              width: 1.15,
            ),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DnkRadius.md),
            borderSide: const BorderSide(
              color: DnkColors.danger,
              width: 1.5,
            ),
          ),
          prefixIcon: widget.icon == null
              ? null
              : Icon(
                  widget.icon,
                  size: 19,
                  color: hasError
                      ? DnkColors.danger
                      : (_focused ? DnkColors.goldBright : DnkColors.textTertiary),
                ),
          suffixIcon: widget.onToggleObscure == null
              ? null
              : IconButton(
                  onPressed: widget.onToggleObscure,
                  tooltip: widget.obscure ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                  color: _focused ? DnkColors.goldBright : DnkColors.textTertiary,
                  iconSize: 19,
                  icon: Icon(
                    widget.obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
        ),
      ),
    );
  }
}

class _SubmitButton extends StatelessWidget {
  const _SubmitButton({
    required this.label,
    required this.icon,
    required this.loading,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool loading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: PressableScale(
        onTap: enabled ? onPressed : null,
        scale: 0.985,
        child: AnimatedOpacity(
          duration: DnkDurations.fast,
          opacity: enabled || loading ? 1 : 0.62,
          child: SizedBox(
            height: 54,
            child: GoldShimmer(
              borderRadius: BorderRadius.circular(DnkRadius.md + 3),
              opacity: 0.30,
              animate: enabled,
              child: Container(
                decoration: BoxDecoration(
                  gradient: enabled
                      ? const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFFFFF4CA),
                            Color(0xFFE7B657),
                            Color(0xFFB5773F),
                          ],
                        )
                      : null,
                  color: enabled ? null : DnkColors.surface3,
                  borderRadius: BorderRadius.circular(DnkRadius.md + 3),
                  border: enabled
                      ? Border.all(
                          color: const Color(0xFFFFF8DF).withValues(alpha: 0.55),
                          width: 0.9,
                        )
                      : null,
                  boxShadow: enabled
                      ? [
                          BoxShadow(
                            color: DnkColors.gold.withValues(alpha: 0.34),
                            blurRadius: 22,
                            offset: const Offset(0, 7),
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: loading
                        ? const SizedBox(
                            key: ValueKey<String>('loading'),
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              valueColor: AlwaysStoppedAnimation<Color>(DnkColors.textOnGold),
                            ),
                          )
                        : Row(
                            key: const ValueKey<String>('label'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(icon, size: 18, color: DnkColors.textOnGold),
                              const SizedBox(width: 9),
                              Text(
                                label,
                                style: const TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.2,
                                  color: DnkColors.textOnGold,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: DnkColors.danger.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(DnkRadius.sm),
        border: Border.all(color: DnkColors.danger.withValues(alpha: 0.42)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, size: 16, color: DnkColors.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12,
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: DnkColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================ portal scene
/// The animated arched window behind the logo: breathing light, slow rotating
/// god-rays and drifting dust motes.
///
/// Frame and light are painted by two separate `CustomPainter`s inside nested
/// [RepaintBoundary]s — only the light layer repaints at 60 fps, the gilded
/// frame and the logo are painted once.
class _PortalScene extends StatelessWidget {
  const _PortalScene({
    required this.width,
    required this.anim,
    required this.reduced,
    required this.palette,
  });

  final double width;
  final Animation<double> anim;
  final bool reduced;
  final DayPalette palette;

  @override
  Widget build(BuildContext context) {
    final height = width * 0.82;
    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(child: CustomPaint(painter: const _PortalFramePainter())),
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _PortalLightPainter(
                    anim: anim,
                    reduced: reduced,
                    glow: Color.lerp(DnkColors.goldGlow, palette.haze, 0.35)!,
                  ),
                ),
              ),
            ),
            Align(
              alignment: const Alignment(0, 0.14),
              child: ArchLogo(size: width * 0.30, glow: false),
            ),
          ],
        ),
      ),
    );
  }
}

Path _archPath(Size size, double radius, double inset, double topY, double bottomY, double cx) {
  final springY = topY + inset + radius;
  return Path()
    ..moveTo(cx - radius, bottomY - inset)
    ..lineTo(cx - radius, springY)
    ..arcToPoint(
      Offset(cx + radius, springY),
      radius: Radius.circular(radius),
      clockwise: true,
    )
    ..lineTo(cx + radius, bottomY - inset);
}

class _PortalFramePainter extends CustomPainter {
  const _PortalFramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final radius = w / 2 - 9;
    const topY = 9.0;
    final bottomY = h - 5;
    final outer = _archPath(size, radius, 0, topY, bottomY, cx);
    final inner = _archPath(size, radius - 8, 8, topY, bottomY, cx);
    final rect = Offset.zero & size;

    // warm halo around the frame
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..color = DnkColors.gold.withValues(alpha: 0.10)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4
        ..color = DnkColors.goldBright.withValues(alpha: 0.14)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    // gilded frame
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF6E3B8), DnkColors.gold, DnkColors.copper, Color(0xFF7A5222)],
          stops: [0.0, 0.34, 0.7, 1.0],
        ).createShader(rect),
    );
    canvas.drawPath(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = const Color(0x55FFE9BE),
    );

    final springY = topY + radius;
    canvas.drawLine(
      Offset(cx - radius + 6, springY),
      Offset(cx + radius - 6, springY),
      Paint()
        ..strokeWidth = 0.7
        ..color = const Color(0x33FFE9BE),
    );

    // spring-line diamonds
    for (final x in [cx - radius, cx + radius]) {
      final diamond = Path()
        ..moveTo(x, springY - 3.4)
        ..lineTo(x + 3.4, springY)
        ..lineTo(x, springY + 3.4)
        ..lineTo(x - 3.4, springY)
        ..close();
      canvas.drawPath(diamond, Paint()..color = DnkColors.gold.withValues(alpha: 0.55));
    }

    // keystone
    final keyTop = topY - 6;
    final keyPath = Path()
      ..moveTo(cx - 7, keyTop)
      ..lineTo(cx + 7, keyTop)
      ..lineTo(cx + 4.4, keyTop + 13)
      ..lineTo(cx - 4.4, keyTop + 13)
      ..close();
    canvas.drawPath(
      keyPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFF3D2), DnkColors.gold],
        ).createShader(Rect.fromLTWH(cx - 7, keyTop, 14, 13)),
    );

    // floor threshold
    canvas.drawLine(
      Offset(cx - radius - 5, h - 1.5),
      Offset(cx + radius + 5, h - 1.5),
      Paint()
        ..strokeWidth = 1
        ..shader = const LinearGradient(
          colors: [
            Color(0x00D4A24C),
            Color(0x88D4A24C),
            Color(0x00D4A24C),
          ],
        ).createShader(Rect.fromLTWH(cx - radius - 5, 0, radius * 2 + 10, 3)),
    );
  }

  @override
  bool shouldRepaint(covariant _PortalFramePainter oldDelegate) => false;
}

class _Mote {
  const _Mote({
    required this.x,
    required this.y,
    required this.speed,
    required this.radius,
    required this.phase,
    required this.alpha,
  });

  final double x;
  final double y;
  final double speed;
  final double radius;
  final double phase;
  final double alpha;
}

final List<_Mote> _portalMotes = () {
  final random = math.Random(20261026);
  return List<_Mote>.generate(
    20,
    (_) => _Mote(
      x: random.nextDouble(),
      y: random.nextDouble(),
      speed: 0.04 + random.nextDouble() * 0.10,
      radius: 0.6 + random.nextDouble() * 1.5,
      phase: random.nextDouble() * math.pi * 2,
      alpha: 0.35 + random.nextDouble() * 0.65,
    ),
    growable: false,
  );
}();

class _PortalLightPainter extends CustomPainter {
  _PortalLightPainter({required this.anim, required this.reduced, required this.glow})
      : super(repaint: reduced ? null : anim);

  final Animation<double> anim;
  final bool reduced;

  /// Time-of-day tint for rays, motes and the floor bloom.
  final Color glow;

  @override
  void paint(Canvas canvas, Size size) {
    final t = reduced ? 0.0 : anim.value;
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final radius = w / 2 - 9;
    const topY = 9.0;
    final bottomY = h - 5;
    final innerRadius = radius - 8;
    final inner = _archPath(size, innerRadius, 8, topY, bottomY, cx)..close();
    final rect = Rect.fromLTWH(cx - innerRadius, topY, innerRadius * 2, bottomY - topY);

    // Breathing is ~5.5s; rays drift a full turn every 44s.
    final breath = 0.5 + 0.5 * math.sin(t * _kTau * 4.0);

    canvas.save();
    canvas.clipPath(inner);

    // deep plum interior
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF120E1B), Color(0xFF1D1428), Color(0xFF0B0810)],
        ).createShader(rect),
    );

    // the light pouring in
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 0.42),
          radius: 0.95,
          colors: [
            const Color(0xFFFFF3D0).withValues(alpha: 0.42 + 0.20 * breath),
            DnkColors.gold.withValues(alpha: 0.16 + 0.08 * breath),
            DnkColors.goldDeep.withValues(alpha: 0.05),
            const Color(0x00000000),
          ],
          stops: const [0.0, 0.34, 0.62, 1.0],
        ).createShader(rect),
    );

    // slowly rotating god-rays
    canvas.save();
    canvas.translate(cx, bottomY - 6);
    canvas.rotate(t * _kTau * 0.5);
    final rayRect = Rect.fromLTWH(-w * 0.6, -h * 1.25, w * 1.2, h * 1.3);
    final rayPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          glow.withValues(alpha: 0.15 + 0.05 * breath),
          glow.withValues(alpha: 0.035),
          const Color(0x00FFE7B0),
        ],
        stops: const [0.0, 0.38, 1.0],
      ).createShader(rayRect);
    const rayCount = 10;
    for (var i = 0; i < rayCount; i++) {
      canvas.save();
      canvas.rotate(i * _kTau / rayCount);
      final ray = Path()
        ..moveTo(-1.5, 0)
        ..lineTo(1.5, 0)
        ..lineTo(w * 0.30, -h * 1.35)
        ..lineTo(-w * 0.30, -h * 1.35)
        ..close();
      canvas.drawPath(ray, rayPaint);
      canvas.restore();
    }
    canvas.restore();

    // drifting dust motes
    final moteLight = Paint();
    for (final mote in _portalMotes) {
      final normalizedY = ((mote.y - t * mote.speed) % 1.0 + 1.0) % 1.0;
      final normalizedX =
          ((mote.x + 0.045 * math.sin(t * _kTau * 2 + mote.phase)) % 1.0 + 1.0) % 1.0;
      final x = cx - innerRadius + 8 + normalizedX * (innerRadius * 2 - 16);
      final y = topY + 8 + normalizedY * (bottomY - topY - 20);
      final twinkle = 0.5 + 0.5 * math.sin(t * _kTau * 3 + mote.phase);
      moteLight.color = glow.withValues(alpha: 0.10 + 0.26 * twinkle * mote.alpha);
      canvas.drawCircle(Offset(x, y), mote.radius, moteLight);
    }

    // soft floor bloom
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, bottomY - 4), width: innerRadius * 1.7, height: 22),
      Paint()
        ..shader = RadialGradient(
          colors: [
            glow.withValues(alpha: 0.16 + 0.10 * breath),
            const Color(0x00000000),
          ],
        ).createShader(
          Rect.fromCenter(center: Offset(cx, bottomY - 4), width: innerRadius * 1.7, height: 22),
        ),
    );

    // interior vignette keeps the glow centred
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, 0.15),
          radius: 1.05,
          colors: [Color(0x00000000), Color(0x8C000000)],
          stops: [0.52, 1.0],
        ).createShader(rect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PortalLightPainter oldDelegate) =>
      oldDelegate.reduced != reduced || oldDelegate.glow != glow;
}

