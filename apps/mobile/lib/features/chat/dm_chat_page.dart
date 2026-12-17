import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart' show Room;
import '../../core/router/routes.dart';
import '../../core/state/auth_state.dart';
import '../../core/state/mini_player.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/delight.dart';
import '../../core/widgets/premium_list.dart';
import '../../core/widgets/skeletons.dart';
import '../common/dnk_ui.dart';
import '../live/live_room_controller.dart';
import '../profile/user_profile_page.dart';
import '../vip/vip_badge.dart';
import 'dm_actions_sheet.dart';
import 'dm_api.dart';
import 'dm_e2ee.dart';
import 'dm_inbox_state.dart';
import 'dm_models.dart';
import 'dm_recorder.dart';
import 'dm_search_sheet.dart';
import 'dm_stickers.dart';
import 'dm_widgets.dart';

/// Instagram-class 1:1 chat, extended with the DM v2 message operations
/// (contract `03-docs/API_DM_V2.md` §2).
///
/// Bubbles right/gold & left/paper, newest-first pagination, optimistic sends
/// with retry, image + voice messages, typing indicator, read ticks from
/// `dm:read`, `dm:open`/`dm:close` lifecycle emits and a hold-to-record
/// composer. Everything is driven by the real DM REST + socket contract.
///
/// v2 additions: long-press action sheet (reactions / reply / pin / copy /
/// forward / edit / unsend), reaction chips, pinned banner + sheet, reply and
/// edit composer modes, recalled-message rendering and `dm:update` patching.
class DmChatPage extends StatefulWidget {
  const DmChatPage({
    super.key,
    required this.conversation,
    this.myId,
    this.highlightMessageId,
  });

  final DmConversation conversation;
  final String? myId;

  /// Jump to (and briefly highlight) this message once the page loads.
  final String? highlightMessageId;

  @override
  State<DmChatPage> createState() => _DmChatPageState();
}

class _DmChatPageState extends State<DmChatPage> with WidgetsBindingObserver {
  late final String _myId =
      widget.myId ?? context.read<AuthState>().user?.id ?? '';

  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();
  late final VoiceRecorder _recorder = createVoiceRecorder();
  late final _api = context.api;
  late final _socket = context.sock;

  final List<DmMessage> _messages = [];
  final List<StreamSubscription<Map<String, dynamic>>> _subs = [];
  DmInboxState? _inbox;

  /// Pinned messages, newest-pinned first (contract §2.6).
  List<DmMessage> _pins = const [];

  /// Message currently being replied to (quote strip above the composer).
  DmMessage? _replyingTo;

  /// Message currently being edited (composer switches to edit mode).
  DmMessage? _editing;

  String? _highlightedMessageId;
  Timer? _highlightTimer;
  bool _revealing = false;
  DmChatMood _mood = DmChatMood.royalGold;

  String? _cursor;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingOlder = false;
  bool _uploading = false;
  bool _sending = false;
  Object? _error;

  // Typing + recording ticks are isolated notifiers so they never rebuild
  // the whole screen / message list.
  final ValueNotifier<bool> _peerTyping = ValueNotifier<bool>(false);
  final ValueNotifier<int> _recordTick = ValueNotifier<int>(0);
  bool _peerOnline = false;
  DateTime? _peerLastSeen;
  bool _showJumpToBottom = false;
  int _unreadWhileScrolled = 0;
  Timer? _presenceTimer;
  int _arrivalTick = 0;
  Timer? _peerTypingTimer;
  Timer? _typingStopTimer;
  Timer? _markReadTimer;
  bool _typingSignalled = false;
  DateTime? _lastTypingEmitAt;
  String? _peerLastReadMessageId;

  bool _recording = false;
  bool _recordStarting = false;
  bool _recordStopping = false;
  bool _recordHoldActive = false;
  bool _recordLocked = false;
  bool _recordCancelled = false;
  int _recordSeconds = 0;
  Timer? _recordClock;
  DateTime? _recordStartedAt;

  // v8.1 End-to-End Encryption (X25519 + ChaCha20-Poly1305) session state
  Uint8List? _myE2eeSecret;
  Uint8List? _myE2eePublic;
  DmE2eePeerKey? _peerE2eeKey;
  bool _needsE2eeRestore = false;
  bool get _e2eeReady =>
      !widget.conversation.isGroup &&
      !_needsE2eeRestore &&
      _myE2eeSecret != null &&
      _myE2eePublic != null &&
      _peerE2eeKey != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _inbox = DmInboxState.ensure(api: _api, socket: _socket, myId: _myId);
    _inbox?.setActiveConversation(widget.conversation.id);
    _peerLastReadMessageId = widget.conversation.peerLastReadMessageId;
    _peerOnline = widget.conversation.otherUser?.isOnline ?? false;
    _peerLastSeen = widget.conversation.otherUser?.lastSeenAt;
    _emitOpen();
    _subs.add(_socket.onMap('dm:new').listen(_onDmNew));
    _subs.add(_socket.onMap('dm:update').listen(_onDmUpdate));
    _subs.add(_socket.onMap('dm:read').listen(_onDmRead));
    _subs.add(_socket.onMap('dm:typing').listen(_onDmTyping));
    _subs.add(_socket.onMap('presence:state').listen(_onPresenceState));
    _subs.add(_socket.onMap('user:presence').listen(_onPresenceUpdate));
    _watchPresence();
    _presenceTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      _watchPresence();
      if (mounted) setState(() {});
    });
    _scroll.addListener(_onScroll);
    unawaited(_loadChatMood());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initE2ee());
      unawaited(_load());
    });
  }

  String get _moodPrefsKey => 'dm_chat_mood_${widget.conversation.id}';

  Future<void> _loadChatMood() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_moodPrefsKey);
      if (!mounted || raw == null) return;
      final loaded = DmChatMood.fromId(raw);
      if (loaded != _mood) {
        setState(() => _mood = loaded);
      }
    } catch (_) {
      // Fallback to default royalGold if preferences unavailable.
    }
  }

  Future<void> _setChatMood(DmChatMood next) async {
    Haptics.tap();
    setState(() => _mood = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_moodPrefsKey, next.id);
    } catch (_) {}
  }

  Future<void> _initE2ee({bool forcePeerRefresh = false}) async {
    if (widget.conversation.isGroup || _myId.isEmpty) return;
    try {
      final store = context.dnk.store;
      final vault = DmE2eeVault.instance;
      await vault.publishPublicKeyIfNeeded(
        userId: _myId,
        api: _api,
        store: store,
      );
      _needsE2eeRestore = vault.needsRestore(_myId);
      final secrets = vault.allSecrets(_myId);
      if (secrets.isNotEmpty) {
        _myE2eeSecret = secrets.first;
        _myE2eePublic = X25519.publicKeyFromSecret(_myE2eeSecret!);
      } else if (!_needsE2eeRestore) {
        final identity = await vault.ensureLocalIdentity(
          userId: _myId,
          store: store,
        );
        _myE2eeSecret = identity.secret;
        _myE2eePublic = identity.publicKey;
      }
      final peerId = widget.conversation.otherUser?.id ?? '';
      if (peerId.isNotEmpty) {
        final peerKey = await vault.resolvePeerKey(
          peerUserId: peerId,
          api: _api,
          forceRefresh: forcePeerRefresh,
        );
        if (!mounted) return;
        setState(() {
          _peerE2eeKey = peerKey;
          for (var i = 0; i < _messages.length; i++) {
            _messages[i] = _decryptMessage(_messages[i]);
          }
          _refreshReplyPreviewsInTimeline();
          _pins = _pins.map(_decryptMessage).toList(growable: false);
        });
      } else if (mounted) {
        setState(() {});
      }
    } catch (_) {
      // Graceful fallback if key directory is offline
    }
  }

  static Uint8List? _decodePub32(String? b64) {
    final s = (b64 ?? '').trim();
    if (s.isEmpty) return null;
    try {
      final decoded = Uint8List.fromList(base64Decode(s));
      return decoded.length == 32 ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  DmMessage _decryptMessage(DmMessage message) {
    DmMessage resolved = message;
    // Hydrate reply preview from already-decrypted timeline messages so E2EE
    // quoted replies display the real decrypted snippet instead of a generic lock.
    final reply = resolved.replyTo;
    if (reply != null && !reply.deleted && reply.isText) {
      final original = _messages.where((m) => m.id == reply.id).firstOrNull;
      if (original != null && original.text.isNotEmpty && !original.isDeleted) {
        resolved = resolved.copyWith(
          replyTo: DmReplyPreview.fromMessage(original),
        );
      }
    }
    if (!resolved.isEncrypted || resolved.isDeleted) return resolved;
    final vault = DmE2eeVault.instance;
    final cachedSecrets = vault.allSecrets(_myId);
    final secrets = cachedSecrets.isNotEmpty
        ? cachedSecrets
        : (_myE2eeSecret != null ? <Uint8List>[_myE2eeSecret!] : const <Uint8List>[]);
    final cipher = resolved.ciphertext;
    final nonce = resolved.nonce;
    if (secrets.isEmpty || cipher == null || nonce == null) {
      return resolved.text.isEmpty
          ? resolved.copyWith(text: '🔒 Đang giải mã tin nhắn riêng tư…')
          : resolved;
    }
    final candidates = <Uint8List>[];
    if (resolved.senderId == _myId) {
      final recPub = _decodePub32(resolved.recipientPublicKey);
      if (recPub != null) candidates.add(recPub);
      final peerCur = _peerE2eeKey?.publicKeyBytes;
      if (peerCur != null) candidates.add(peerCur);
    } else {
      final sndPub = _decodePub32(resolved.senderPublicKey);
      if (sndPub != null) candidates.add(sndPub);
      final peerCur = _peerE2eeKey?.publicKeyBytes;
      if (peerCur != null) candidates.add(peerCur);
    }
    if (candidates.isEmpty) {
      return resolved.text.isEmpty
          ? resolved.copyWith(text: '🔒 Tin nhắn mã hóa đầu cuối')
          : resolved;
    }
    final convId = resolved.conversationId.isNotEmpty
        ? resolved.conversationId
        : widget.conversation.id;
    for (final secret in secrets) {
      for (final counterpartPub in candidates) {
        final plain = vault.decryptText(
          messageId: resolved.id,
          mySecret: secret,
          counterpartPublicKey: counterpartPub,
          conversationId: convId,
          ciphertextB64: cipher,
          nonceB64: nonce,
        );
        if (plain != null) {
          return resolved.copyWith(text: plain);
        }
      }
    }
    return resolved.copyWith(
      text: '🔒 Tin nhắn được mã hóa bằng khoá thiết bị trước đó',
    );
  }

  void _refreshReplyPreviewsInTimeline() {
    for (var i = 0; i < _messages.length; i++) {
      final m = _messages[i];
      final reply = m.replyTo;
      if (reply == null || reply.deleted || !reply.isText) continue;
      final orig = _messages.where((x) => x.id == reply.id).firstOrNull;
      if (orig != null && orig.text.isNotEmpty && orig.text != reply.text) {
        _messages[i] = m.copyWith(replyTo: DmReplyPreview.fromMessage(orig));
      }
    }
  }

  void _showE2eeSecuritySheet() {
    final other = widget.conversation.otherUser;
    final myPub = _myE2eePublic;
    final peerPub = _peerE2eeKey?.publicKeyBytes;
    final safetyNum = (myPub != null && peerPub != null)
        ? DmE2eeVault.safetyNumber(myPub, peerPub)
        : null;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DnkColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: DnkColors.borderSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: DnkColors.success.withValues(alpha: 0.16),
                    border: Border.all(color: DnkColors.success.withValues(alpha: 0.55)),
                  ),
                  child: const Icon(Icons.verified_user_rounded, color: DnkColors.success, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Mã Hóa Đầu Cuối (E2EE · 100% Riêng Tư)',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      Text(
                        _e2eeReady
                            ? 'Đã kích hoạt với ${other?.displayName ?? 'đối phương'}'
                            : 'Đang chờ thiết bị đối phương đồng bộ khoá công khai',
                        style: const TextStyle(fontSize: 11.5, color: DnkColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Tin nhắn văn bản được mã hoá trực tiếp trên thiết bị bằng X25519 + HKDF-SHA256 + ChaCha20-Poly1305 AEAD trước khi gửi đi. Máy chủ chỉ chuyển tiếp bản mã và KHÔNG BAO GIỜ đọc được nội dung.',
              style: TextStyle(fontSize: 12, color: DnkColors.textSecondary, height: 1.4),
            ),
            if (safetyNum != null) ...[
              const SizedBox(height: 14),
              const Text(
                'MÃ AN TOÀN ĐỐI CHIẾU (60 CHỮ SỐ)',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: DnkColors.gold,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: DnkColors.ink,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
                ),
                child: SelectableText(
                  safetyNum,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    height: 1.6,
                    color: DnkColors.goldBright,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Nếu mã 60 chữ số trên hai thiết bị trùng khớp, cuộc trò chuyện hoàn toàn miễn nhiễm nghe lén.',
                style: TextStyle(fontSize: 11, color: DnkColors.textTertiary),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _emitClose();
    _inbox?.setActiveConversation(null);
    WidgetsBinding.instance.removeObserver(this);
    for (final subscription in _subs) {
      unawaited(subscription.cancel());
    }
    _subs.clear();
    _peerTypingTimer?.cancel();
    _peerTyping.dispose();
    _recordTick.dispose();
    _presenceTimer?.cancel();
    _typingStopTimer?.cancel();
    _markReadTimer?.cancel();
    _recordClock?.cancel();
    _highlightTimer?.cancel();
    unawaited(_recorder.cancel());
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _emitOpen();
      _markReadSoon();
      if (!widget.conversation.isGroup && _peerE2eeKey == null) {
        unawaited(_initE2ee(forcePeerRefresh: true));
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _emitClose();
    }
  }

  void _emitOpen() =>
      _socket.emit('dm:open', {'conversationId': widget.conversation.id});

  void _emitClose() =>
      _socket.emit('dm:close', {'conversationId': widget.conversation.id});

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pixels = _scroll.position.pixels;
    final shouldShow = pixels > 220;
    if (shouldShow != _showJumpToBottom || (!shouldShow && _unreadWhileScrolled > 0)) {
      setState(() {
        _showJumpToBottom = shouldShow;
        if (!shouldShow) _unreadWhileScrolled = 0;
      });
    }
    if (pixels > _scroll.position.maxScrollExtent - 260) {
      _loadOlder();
    }
  }

  Future<void> _load() async {
    try {
      final page = await DmApi(_api)
          .messages(widget.conversation.id, limit: 30);
      if (!mounted) return;
      final inboxConv = _inbox?.conversations
          .where((c) => c.id == widget.conversation.id)
          .firstOrNull;
      if ((_peerLastReadMessageId ?? '').isEmpty &&
          (inboxConv?.peerLastReadMessageId ?? '').isNotEmpty) {
        _peerLastReadMessageId = inboxConv!.peerLastReadMessageId;
      }
      setState(() {
        _messages
          ..clear()
          ..addAll(page.items.reversed.map(_decryptMessage));
        _hydratePeerReadFlags();
        _refreshReplyPreviewsInTimeline();
        _cursor = page.nextCursor;
        _hasMore = page.nextCursor != null;
        _loading = false;
        _error = null;
      });
      _markReadSoon();
      unawaited(_loadPins());
      final highlight = widget.highlightMessageId;
      if (highlight != null && highlight.isNotEmpty) {
        unawaited(_revealMessage(highlight));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  /// Best-effort fetch of the pinned list (contract §2.6).
  Future<void> _loadPins() async {
    try {
      final pins = await DmApi(_api).pins(widget.conversation.id);
      if (!mounted) return;
      setState(() => _pins = pins.map(_decryptMessage).toList(growable: false));
    } catch (_) {
      // Pins are an enhancement: a failure never blocks the chat.
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasMore || _cursor == null) return;
    setState(() => _loadingOlder = true);
    try {
      final page = await DmApi(_api)
          .messages(widget.conversation.id, cursor: _cursor, limit: 30);
      if (!mounted) return;
      setState(() {
        _messages.insertAll(0, page.items.reversed.map(_decryptMessage));
        _hydratePeerReadFlags();
        _cursor = page.nextCursor;
        _hasMore = page.nextCursor != null;
        _loadingOlder = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingOlder = false);
    }
  }

  // ------------------------------------------------------------------ realtime
  void _onDmNew(Map<String, dynamic> payload) {
    if (!mounted) return;
    final conversationId = payload['conversationId'] is String
        ? payload['conversationId'] as String
        : '';
    if (conversationId != widget.conversation.id) return;
    final rawMessage = DmMessage.tryParse(payload['message']);
    if (rawMessage == null) return;
    // If peer just started E2EE or rotated their device key, immediately learn their
    // public key from the incoming envelope so our replies encrypt automatically!
    if (!widget.conversation.isGroup &&
        rawMessage.senderId != _myId &&
        (rawMessage.senderPublicKey ?? '').isNotEmpty &&
        _peerE2eeKey?.publicKeyB64 != rawMessage.senderPublicKey) {
      try {
        final decoded = Uint8List.fromList(base64Decode(rawMessage.senderPublicKey!));
        if (decoded.length == 32) {
          _peerE2eeKey = DmE2eePeerKey(
            userId: rawMessage.senderId,
            publicKeyB64: rawMessage.senderPublicKey!,
            publicKeyBytes: decoded,
            fingerprintHex: '',
            keyVersion: rawMessage.keyVersion,
          );
        }
      } catch (_) {}
    }
    final message = _decryptMessage(rawMessage);
    setState(() {
      _appendOrReconcile(message);
      // A soft gold flash when the peer's message lands (reduce-motion safe).
      if (message.senderId != _myId) {
        _arrivalTick++;
        if (_showJumpToBottom) {
          _unreadWhileScrolled++;
        }
      }
    });
    _inbox?.bumpConversation(conversationId, message);
    if (message.senderId != _myId) {
      _markReadSoon();
    }
  }

  void _appendOrReconcile(DmMessage message) {
    final existing = _messages.indexWhere((item) => item.id == message.id);
    if (existing >= 0) {
      _messages[existing] = message.copyWith(read: _messages[existing].read);
      return;
    }
    // If this is my own message echoed back before the POST resolved, reconcile
    // it with the matching optimistic bubble instead of duplicating.
    if (message.senderId == _myId) {
      var index = -1;
      // 1. Exact ciphertext match for E2EE messages (unique 96-bit nonce).
      if (message.isEncrypted && (message.ciphertext ?? '').isNotEmpty) {
        index = _messages.indexWhere(
          (item) =>
              item.pending &&
              item.isEncrypted &&
              item.ciphertext == message.ciphertext,
        );
      }
      // 2. Fallback match by type + body / stickerId / media.
      if (index < 0) {
        index = _messages.indexWhere(
          (item) =>
              item.pending &&
              item.type == message.type &&
              ((message.isSticker && item.stickerId == message.stickerId) ||
                  (!message.isSticker && item.text == message.text) ||
                  (message.isImage && item.isImage) ||
                  (message.isVoice && item.isVoice)),
        );
      }
      if (index >= 0) {
        _messages[index] = message.copyWith(read: false);
        return;
      }
    }
    _messages.add(message);
  }

  /// `dm:update` — edit / unsend / reaction / pin patched in place (§2.3–§2.6).
  void _onDmUpdate(Map<String, dynamic> payload) {
    if (!mounted) return;
    final conversationId = payload['conversationId'] is String
        ? payload['conversationId'] as String
        : '';
    if (conversationId != widget.conversation.id) return;
    final rawMessage = DmMessage.tryParse(payload['message']);
    if (rawMessage == null) return;
    // If peer just started E2EE or rotated their device key, immediately learn their
    // public key from the incoming envelope so our replies encrypt automatically!
    if (!widget.conversation.isGroup &&
        rawMessage.senderId != _myId &&
        (rawMessage.senderPublicKey ?? '').isNotEmpty &&
        _peerE2eeKey?.publicKeyB64 != rawMessage.senderPublicKey) {
      try {
        final decoded = Uint8List.fromList(base64Decode(rawMessage.senderPublicKey!));
        if (decoded.length == 32) {
          _peerE2eeKey = DmE2eePeerKey(
            userId: rawMessage.senderId,
            publicKeyB64: rawMessage.senderPublicKey!,
            publicKeyBytes: decoded,
            fingerprintHex: '',
            keyVersion: rawMessage.keyVersion,
          );
        }
      } catch (_) {}
    }
    final message = _decryptMessage(rawMessage);
    setState(() {
      _applyServerMessage(message);
      _syncPinned(message);
      _reconcileLocalMode(message);
    });
  }

  /// Replaces a message by id, preserving the local read-receipt flag.
  void _applyServerMessage(DmMessage updated) {
    final index = _messages.indexWhere((item) => item.id == updated.id);
    if (index < 0) {
      // A reaction on a message we do not have loaded yet: ignore it; the
      // history page will carry the current state when it arrives.
      return;
    }
    _messages[index] = updated.copyWith(read: _messages[index].read);
  }

  /// Keeps the pinned banner/list in sync with a server message (§2.6).
  void _syncPinned(DmMessage message) {
    if (message.isDeleted || !message.pinned) {
      _pins = _pins
          .where((item) => item.id != message.id)
          .toList(growable: false);
      return;
    }
    final had = _pins.any((item) => item.id == message.id);
    if (had) {
      _pins = [
        for (final item in _pins) item.id == message.id ? message : item,
      ];
    } else {
      _pins = [message, ..._pins];
    }
  }

  /// Drops reply/edit modes when their target message was recalled.
  void _reconcileLocalMode(DmMessage message) {
    if (!message.isDeleted) return;
    if (_editing?.id == message.id) {
      _editing = null;
      _input.clear();
    }
    if (_replyingTo?.id == message.id) _replyingTo = null;
  }

  void _hydratePeerReadFlags() {
    final lastReadId = _peerLastReadMessageId;
    if (lastReadId == null || lastReadId.isEmpty) return;
    final index = _messages.indexWhere((item) => item.id == lastReadId);
    if (index < 0) return;
    for (var i = 0; i <= index; i++) {
      if (_messages[i].senderId == _myId && !_messages[i].read) {
        _messages[i] = _messages[i].copyWith(read: true);
      }
    }
  }

  void _onDmRead(Map<String, dynamic> payload) {
    if (!mounted) return;
    if (payload['conversationId'] != widget.conversation.id) return;
    final userId = payload['userId'];
    if (userId == _myId) return;
    final lastReadId = payload['lastReadMessageId'];
    if (lastReadId is! String || lastReadId.isEmpty) return;
    _peerLastReadMessageId = lastReadId;
    final index = _messages.indexWhere((item) => item.id == lastReadId);
    setState(() {
      if (index < 0) {
        // The read message is not loaded yet: treat all my visible ones as read.
        for (var i = 0; i < _messages.length; i++) {
          if (_messages[i].senderId == _myId && !_messages[i].read) {
            _messages[i] = _messages[i].copyWith(read: true);
          }
        }
      } else {
        for (var i = 0; i <= index; i++) {
          if (_messages[i].senderId == _myId && !_messages[i].read) {
            _messages[i] = _messages[i].copyWith(read: true);
          }
        }
      }
    });
  }

  void _onDmTyping(Map<String, dynamic> payload) {
    if (!mounted) return;
    if (payload['conversationId'] != widget.conversation.id) return;
    final userId = payload['userId'];
    if (userId == _myId) return;
    final typing = payload['isTyping'] == true;
    _peerTypingTimer?.cancel();
    _peerTyping.value = typing;
    if (typing) {
      _peerTypingTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) _peerTyping.value = false;
      });
    }
  }

  void _watchPresence() {
    final peer = widget.conversation.otherUser;
    if (peer == null || peer.id.isEmpty) return;
    _socket.emit('presence:watch', {
      'userIds': [peer.id],
    });
  }

  void _onPresenceState(Map<String, dynamic> payload) {
    final states = payload['states'];
    if (states is! List) return;
    final peerId = widget.conversation.otherUser?.id;
    if (peerId == null) return;
    for (final raw in states) {
      if (raw is! Map) continue;
      if ('${raw['userId']}' != peerId) continue;
      _applyPresence(raw['online'] == true, raw['lastSeenAt']);
      return;
    }
  }

  void _onPresenceUpdate(Map<String, dynamic> payload) {
    final peerId = widget.conversation.otherUser?.id;
    if (peerId == null || '${payload['userId']}' != peerId) return;
    _applyPresence(payload['online'] == true, payload['lastSeenAt']);
  }

  void _applyPresence(bool online, dynamic lastSeenAt) {
    if (!mounted) return;
    final ms = (lastSeenAt as num?)?.toInt();
    setState(() {
      _peerOnline = online;
      if (ms != null && ms > 0) {
        _peerLastSeen = DateTime.fromMillisecondsSinceEpoch(ms);
      } else if (online) {
        _peerLastSeen = DateTime.now();
      } else {
        // Explicit `online: false, lastSeenAt: 0` means peer hides online status -> clear stale cache!
        _peerLastSeen = null;
      }
    });
  }

  String _presenceLabel() {
    final label = formatExactLastActive(_peerLastSeen, isOnline: _peerOnline);
    return label.isNotEmpty ? label : 'Hoạt động gần đây';
  }

  void _signalTyping() {
    final now = DateTime.now();
    final needEmit = !_typingSignalled ||
        _lastTypingEmitAt == null ||
        now.difference(_lastTypingEmitAt!) >= const Duration(milliseconds: 2400);
    if (needEmit) {
      _typingSignalled = true;
      _lastTypingEmitAt = now;
      _socket.emit('dm:typing', {
        'conversationId': widget.conversation.id,
        'isTyping': true,
      });
    }
    _typingStopTimer?.cancel();
    _typingStopTimer = Timer(const Duration(milliseconds: 2200), _stopTyping);
  }

  void _stopTyping() {
    _typingStopTimer?.cancel();
    _lastTypingEmitAt = null;
    if (!_typingSignalled) return;
    _typingSignalled = false;
    _socket.emit('dm:typing', {
      'conversationId': widget.conversation.id,
      'isTyping': false,
    });
  }

  void _markReadSoon() {
    _markReadTimer?.cancel();
    _markReadTimer = Timer(const Duration(milliseconds: 450), () async {
      final lastInbound = _messages.reversed
          .where((message) => message.senderId != _myId)
          .firstOrNull;
      try {
        await DmApi(_api)
            .markRead(widget.conversation.id, messageId: lastInbound?.id);
      } catch (_) {
        // read receipts are best-effort
      }
      _inbox?.markConversationRead(widget.conversation.id);
    });
  }

  // ------------------------------------------------------------------ sending
  DmMessage _localMessage({
    required String type,
    String text = '',
    String? mediaUrl,
    int durationMs = 0,
    DmMessage? replyTo,
    String? stickerId,
    String? stickerEmoji,
  }) {
    return DmMessage(
      id: 'local-${DateTime.now().microsecondsSinceEpoch}',
      conversationId: widget.conversation.id,
      senderId: _myId,
      senderName: 'Bạn',
      type: type,
      text: text,
      mediaUrl: mediaUrl,
      durationMs: durationMs,
      createdAt: DateTime.now(),
      pending: true,
      replyToId: replyTo?.id,
      replyTo: replyTo == null ? null : DmReplyPreview.fromMessage(replyTo),
      stickerId: stickerId,
      stickerEmoji: stickerEmoji,
    );
  }

  Future<void> _sendText() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    if (_editing != null) {
      await _submitEdit(text);
      return;
    }
    _stopTyping();
    final replyTo = _replyingTo;
    // Zero-delay pipelined optimistic send: never block rapid consecutive messages!
    final useE2ee = _e2eeReady;
    final envelope = useE2ee
        ? DmE2eeVault.instance.encryptText(
            mySecret: _myE2eeSecret!,
            myPublicKey: _myE2eePublic!,
            peerPublicKey: _peerE2eeKey!.publicKeyBytes,
            conversationId: widget.conversation.id,
            plaintext: text,
            keyVersion: _peerE2eeKey!.keyVersion,
          )
        : null;
    final local = _localMessage(type: 'text', text: text, replyTo: replyTo).copyWith(
      isEncrypted: envelope != null,
      encryptionAlgo: envelope?.algorithm,
      ciphertext: envelope?.ciphertextB64,
      nonce: envelope?.nonceB64,
      senderPublicKey: envelope?.senderPublicKeyB64,
    );
    setState(() {
      _messages.add(local);
      _input.clear();
      _replyingTo = null;
    });
    _scrollToBottom();
    _inbox?.bumpConversation(widget.conversation.id, local);
    try {
      final rawMessage = await DmApi(_api).send(
        widget.conversation.id,
        type: 'text',
        text: envelope == null ? text : null,
        replyToId: replyTo?.id,
        isEncrypted: envelope != null,
        encryptionAlgo: envelope?.algorithm,
        ciphertext: envelope?.ciphertextB64,
        nonce: envelope?.nonceB64,
        senderPublicKey: envelope?.senderPublicKeyB64,
        recipientPublicKey: envelope != null ? _peerE2eeKey?.publicKeyB64 : null,
        keyVersion: envelope?.keyVersion,
      );
      final message = envelope != null
          ? rawMessage.copyWith(text: text)
          : _decryptMessage(rawMessage);
      if (!mounted) return;
      setState(() => _replaceLocal(local.id, message));
      _inbox?.bumpConversation(widget.conversation.id, message);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _failLocal(local.id);
        if (replyTo != null) _replyingTo = replyTo;
      });
      showSnack(
        context,
        dmErrorText(error.code, error.friendly),
        isError: true,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _failLocal(local.id));
    }
  }

  /// Opens the sticker picker and sends the chosen sticker (v3.5.0 R1).
  ///
  /// Stickers send optimistically like text: the bubble appears instantly with
  /// `pending: true` and is reconciled by the server DTO (or the `dm:new` echo).
  Future<void> _pickSticker() async {
    if (_editing != null) return;
    final stickerId = await showDmStickerPicker(context, api: DmApi(_api));
    if (!mounted || stickerId == null || stickerId.isEmpty) return;
    await _sendStickerById(stickerId);
  }

  Future<void> _sendStickerById(String stickerId, {String? emoji}) async {
    if (_editing != null || stickerId.isEmpty) return;
    final replyTo = _replyingTo;
    final local = _localMessage(
      type: 'sticker',
      replyTo: replyTo,
      stickerId: stickerId,
      stickerEmoji: emoji,
    );
    setState(() {
      _messages.add(local);
      _replyingTo = null;
    });
    _stopTyping();
    _scrollToBottom();
    _inbox?.bumpConversation(widget.conversation.id, local);
    try {
      final message = await DmApi(_api).sendSticker(
        widget.conversation.id,
        stickerId: stickerId,
        replyToId: replyTo?.id,
      );
      if (!mounted) return;
      setState(() => _replaceLocal(local.id, message));
      _inbox?.bumpConversation(widget.conversation.id, message);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _failLocal(local.id);
        if (replyTo != null) _replyingTo = replyTo;
      });
      showSnack(context, dmErrorText(error.code, error.friendly), isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failLocal(local.id);
        if (replyTo != null) _replyingTo = replyTo;
      });
      showSnack(
        context,
        'Không gửi được nhãn dán. Chạm để thử lại.',
        isError: true,
      );
    }
  }

  /// Opens in-conversation search (v3.5.0 + v8.1 local E2EE search). Resolves
  /// with the id of the message the user tapped, which is then revealed and highlighted.
  Future<void> _openSearch() async {
    final targetId = await showDmSearchSheet(
      context,
      api: DmApi(_api),
      conversationId: widget.conversation.id,
      peerName: widget.conversation.otherUser?.displayName,
      localMessages: _messages,
    );
    if (!mounted || targetId == null || targetId.isEmpty) return;
    await _revealMessage(targetId);
  }

  /// Submits the edit currently staged in the composer (contract §2.4).
  Future<void> _submitEdit(String text) async {    final editing = _editing;
    if (editing == null) return;
    final index = _messages.indexWhere((item) => item.id == editing.id);
    final previous = index >= 0 ? _messages[index] : editing;
    final trimmed = text.trim();
    if (trimmed == previous.text.trim()) {
      _cancelEdit();
      return;
    }
    setState(() {
      _sending = true;
      _editing = null;
      _input.clear();
      if (index >= 0) {
        _messages[index] = previous.copyWith(
          text: trimmed,
          editedAt: DateTime.now(),
        );
      }
    });
    try {
      final envelope = (_e2eeReady && previous.isEncrypted)
          ? DmE2eeVault.instance.encryptText(
              mySecret: _myE2eeSecret!,
              myPublicKey: _myE2eePublic!,
              peerPublicKey: _peerE2eeKey!.publicKeyBytes,
              conversationId: widget.conversation.id,
              plaintext: trimmed,
              keyVersion: _peerE2eeKey!.keyVersion,
            )
          : null;
      final rawMessage = await DmApi(_api).editMessage(
        widget.conversation.id,
        previous.id,
        envelope == null ? trimmed : '',
        isEncrypted: envelope != null,
        encryptionAlgo: envelope?.algorithm,
        ciphertext: envelope?.ciphertextB64,
        nonce: envelope?.nonceB64,
        senderPublicKey: envelope?.senderPublicKeyB64,
        recipientPublicKey: envelope != null ? _peerE2eeKey?.publicKeyB64 : null,
      );
      final message = envelope != null
          ? rawMessage.copyWith(text: trimmed)
          : _decryptMessage(rawMessage);
      if (!mounted) return;
      setState(() => _replaceLocal(previous.id, message));
      _inbox?.bumpConversation(widget.conversation.id, message);
      Haptics.tap();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _replaceLocal(previous.id, previous);
        // Restore the draft so nothing the user typed is lost.
        _editing = previous;
        _input.text = trimmed;
        _input.selection = TextSelection.collapsed(offset: trimmed.length);
      });
      showSnack(
        context,
        dmErrorText(error.code, error.friendly),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendImage({required bool camera}) async {
    if (_uploading) return;
    _stopTyping();
    final replyTo = _replyingTo;
    if (_editing != null) _cancelEdit();
    final caption = _input.text.trim();
    DmMessage? local;
    try {
      final media = await pickAndUploadImage(
        context,
        purpose: 'dm',
        source: camera ? ImageSource.camera : ImageSource.gallery,
      );
      if (media == null || !mounted) return;
      local = _localMessage(
        type: 'image',
        text: caption,
        mediaUrl: media.url,
        replyTo: replyTo,
      );
      setState(() {
        _uploading = true;
        _messages.add(local!);
        _input.clear();
        _replyingTo = null;
      });
      _scrollToBottom();
      final message = await DmApi(_api).send(
        widget.conversation.id,
        type: 'image',
        text: caption.isEmpty ? null : caption,
        mediaUrl: media.url,
        replyToId: replyTo?.id,
      );
      if (!mounted) return;
      setState(() => _replaceLocal(local!.id, message));
      _inbox?.bumpConversation(widget.conversation.id, message);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        if (local != null) _failLocal(local.id);
        if (replyTo != null) _replyingTo = replyTo;
      });
      showSnack(
        context,
        dmErrorText(error.code, error.friendly),
        isError: true,
      );
    } catch (error) {
      if (!mounted) return;
      if (local != null) setState(() => _failLocal(local!.id));
      showSnack(
        context,
        'Không gửi được ảnh: ${ApiException.friendlyMessage(error)}',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _startRecording({required bool isHold}) async {
    if (_recording || _recordStarting || _recordStopping || _editing != null) {
      return;
    }
    if (!isVoiceRecordingSupported) {
      if (mounted) {
        showSnack(
          context,
          'Trình duyệt chưa hỗ trợ ghi âm trực tiếp. Hãy dùng ứng dụng Android/iOS hoặc nhắn chữ/ảnh.',
          isError: true,
        );
      }
      return;
    }
    _recordStarting = true;
    _recordHoldActive = isHold;
    if (!kIsWeb) {
      try {
        final status = await Permission.microphone.request();
        if (!mounted) {
          _recordStarting = false;
          _recordHoldActive = false;
          return;
        }
        if (!status.isGranted) {
          _recordStarting = false;
          _recordHoldActive = false;
          showSnack(
            context,
            'Cần quyền micro để ghi tin nhắn thoại.',
            isError: true,
          );
          return;
        }
      } catch (_) {
        _recordStarting = false;
        _recordHoldActive = false;
        if (mounted) {
          showSnack(
            context,
            'Không kiểm tra được quyền micro trên thiết bị này.',
            isError: true,
          );
        }
        return;
      }
    }
    // User released finger before permission dialog / boot resolved.
    if (isHold && !_recordHoldActive) {
      _recordStarting = false;
      return;
    }
    try {
      await _recorder.start();
      if (!mounted) {
        _recordStarting = false;
        unawaited(_recorder.cancel());
        return;
      }
      if (isHold && !_recordHoldActive) {
        _recordStarting = false;
        await _recorder.cancel();
        return;
      }
      _recordStarting = false;
      setState(() {
        _recording = true;
        _recordLocked = !isHold;
        _recordCancelled = false;
        _recordSeconds = 0;
      });
      _recordStartedAt = DateTime.now();
      _recordTick.value = 0;
      _recordClock?.cancel();
      _recordClock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_recording) return;
        _recordSeconds++;
        _recordTick.value = _recordSeconds;
        if (_recordSeconds >= 60) unawaited(_finishRecording());
      });
    } catch (error) {
      _recordStarting = false;
      _recordHoldActive = false;
      if (!mounted) return;
      debugPrint('dm record start failed: $error');
      showSnack(
        context,
        'Ghi âm chưa hỗ trợ trên thiết bị này. Bạn vẫn có thể nhắn chữ hoặc ảnh.',
        isError: true,
      );
    }
  }

  void _updateRecordingDrag(Offset localOffset) {
    if (!_recording || _recordLocked) return;
    if (localOffset.dy < -45) {
      Haptics.impact();
      setState(() {
        _recordLocked = true;
        _recordCancelled = false;
      });
      return;
    }
    final cancelled = localOffset.dx < -70;
    if (cancelled != _recordCancelled) {
      setState(() => _recordCancelled = cancelled);
    }
  }

  Future<void> _sendActiveLiveInvite() async {
    final live = LiveRoomController.current;
    if (live == null || live.isEnded || _sending) return;
    Haptics.impact();
    final inviteText =
        '🎧 Cùng vào nghe phòng Live "${live.title}" với mình nhé!\ndnkradio://live/${live.roomId}';
    _input.text = inviteText;
    await _sendText();
  }

  Future<void> _sendRoomInvite(String roomId, String title) async {
    if (roomId.isEmpty || _sending) return;
    Haptics.impact();
    _input.text =
        '🎧 Cùng vào nghe phòng Live "$title" với mình nhé!\ndnkradio://live/$roomId';
    await _sendText();
  }

  Future<void> _openThemePickerSheet() async {
    Haptics.tap();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: DnkColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
          border: Border(top: BorderSide(color: DnkColors.border)),
        ),
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.paddingOf(ctx).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: DnkColors.borderSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Chủ đề sắc thái trò chuyện',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: DnkColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Lưu riêng cho cuộc trò chuyện này trên thiết bị của bạn.',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 11.5,
                color: DnkColors.textTertiary,
              ),
            ),
            const SizedBox(height: 14),
            for (final item in DmChatMood.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    unawaited(_setChatMood(item));
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: item == _mood
                          ? item.accent.withValues(alpha: 0.14)
                          : DnkColors.surface2,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: item == _mood
                            ? item.accent
                            : DnkColors.borderSoft,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(colors: item.bubbleGradient),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            item.emoji,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            item.label,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.textPrimary,
                            ),
                          ),
                        ),
                        if (item == _mood)
                          Icon(
                            Icons.check_circle_rounded,
                            size: 20,
                            color: item.accent,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openQuickActionsSheet() async {
    if (_editing != null) return;
    Haptics.tap();
    final activeLive = LiveRoomController.current;
    final mini = context.read<MiniPlayerState>();
    final miniRoom = mini.hasSession ? mini.room : null;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) => _DmQuickActionSheet(
        mood: _mood,
        activeLive: activeLive != null && !activeLive.isEnded ? activeLive : null,
        miniRoom: miniRoom,
        onLoadLiveRooms: () async {
          try {
            final paged = await _api.rooms(limit: 5);
            return paged.items.where((r) => r.isLive).toList(growable: false);
          } catch (_) {
            return const <Room>[];
          }
        },
        onInviteRoom: (roomId, title) {
          Navigator.of(ctx).pop();
          unawaited(_sendRoomInvite(roomId, title));
        },
        onSendSticker: (stickerId) {
          Navigator.of(ctx).pop();
          unawaited(_sendStickerById(stickerId));
        },
        onSendGreeting: (text) {
          Navigator.of(ctx).pop();
          _input.text = text;
          unawaited(_sendText());
        },
        onOpenTheme: () {
          Navigator.of(ctx).pop();
          unawaited(_openThemePickerSheet());
        },
        onPickPhoto: (camera) {
          Navigator.of(ctx).pop();
          unawaited(_sendImage(camera: camera));
        },
      ),
    );
  }

  Future<void> _finishRecording() async {
    _recordHoldActive = false;
    if (_recordStarting) return;
    if (!_recording || _recordStopping) return;
    _recordStopping = true;
    _recordClock?.cancel();
    final cancelled = _recordCancelled;
    final startedAt = _recordStartedAt;
    final fallbackMs = _recordSeconds * 1000;
    setState(() {
      _recording = false;
      _recordLocked = false;
      _recordCancelled = false;
      _recordSeconds = 0;
    });
    if (cancelled) {
      try {
        await _recorder.cancel();
      } finally {
        _recordStopping = false;
      }
      return;
    }
    final elapsed = startedAt == null
        ? fallbackMs
        : DateTime.now().difference(startedAt).inMilliseconds;
    if (elapsed < 450) {
      try {
        await _recorder.cancel();
      } finally {
        _recordStopping = false;
      }
      if (mounted) {
        showSnack(context, 'Ghi âm quá ngắn — giữ hoặc chạm mic lâu hơn chút nhé.');
      }
      return;
    }
    VoiceClip? clip;
    try {
      clip = await _recorder.stop();
    } catch (error) {
      debugPrint('dm record stop failed: $error');
      clip = null;
    } finally {
      _recordStopping = false;
    }
    if (!mounted) return;
    if (clip == null) {
      showSnack(context, 'Không ghi được tin nhắn thoại.', isError: true);
      return;
    }
    final durationMs = elapsed.clamp(450, 60000);
    final replyTo = _replyingTo;
    final local = _localMessage(
      type: 'voice',
      durationMs: durationMs,
      replyTo: replyTo,
    );
    setState(() {
      _uploading = true;
      _messages.add(local);
      _replyingTo = null;
    });
    _scrollToBottom();
    try {
      final url = await DmApi(_api)
          .uploadMedia(bytes: clip.bytes, mimeType: clip.mimeType);
      if (!mounted) return;
      final message = await DmApi(_api).send(
        widget.conversation.id,
        type: 'voice',
        mediaUrl: url,
        durationMs: durationMs,
        replyToId: replyTo?.id,
      );
      if (!mounted) return;
      setState(() => _replaceLocal(local.id, message));
      _inbox?.bumpConversation(widget.conversation.id, message);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _failLocal(local.id));
      showSnack(
        context,
        dmErrorText(error.code, error.friendly),
        isError: true,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _failLocal(local.id));
      showSnack(context, 'Không gửi được tin nhắn thoại.', isError: true);
      debugPrint('dm voice send failed: $error');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _replaceLocal(String localId, DmMessage message) {
    final index = _messages.indexWhere((item) => item.id == localId);
    if (index >= 0) {
      _messages[index] = message.copyWith(read: _messages[index].read);
      return;
    }
    final existing = _messages.indexWhere((item) => item.id == message.id);
    if (existing >= 0) {
      _messages[existing] = message.copyWith(read: _messages[existing].read);
    } else {
      _messages.add(message);
    }
  }

  void _failLocal(String localId) {
    final index = _messages.indexWhere((item) => item.id == localId);
    if (index >= 0) {
      _messages[index] = _messages[index].copyWith(
        pending: false,
        failed: true,
      );
    }
  }

  Future<void> _retry(DmMessage message) async {
    setState(() {
      final index = _messages.indexWhere((item) => item.id == message.id);
      if (index >= 0) {
        _messages[index] = _messages[index].copyWith(
          pending: true,
          failed: false,
        );
      }
    });
    try {
      // NEVER leak E2EE plaintext when retrying a failed encrypted text message!
      DmE2eeCipherEnvelope? envelope;
      final shouldEncrypt =
          message.isText && (message.isEncrypted || _e2eeReady) && _e2eeReady;
      if (shouldEncrypt && message.text.isNotEmpty) {
        envelope = DmE2eeVault.instance.encryptText(
          mySecret: _myE2eeSecret!,
          myPublicKey: _myE2eePublic!,
          peerPublicKey: _peerE2eeKey!.publicKeyBytes,
          conversationId: widget.conversation.id,
          plaintext: message.text,
          keyVersion: _peerE2eeKey!.keyVersion,
        );
      } else if (message.isEncrypted &&
          (message.ciphertext ?? '').isNotEmpty &&
          (message.nonce ?? '').isNotEmpty &&
          (message.senderPublicKey ?? '').isNotEmpty) {
        envelope = DmE2eeCipherEnvelope(
          ciphertextB64: message.ciphertext!,
          nonceB64: message.nonce!,
          senderPublicKeyB64: message.senderPublicKey!,
          algorithm: message.encryptionAlgo ?? kDmE2eeAlgorithm,
          keyVersion: message.keyVersion,
        );
      }
      if (message.isSticker && (message.stickerId ?? '').isNotEmpty) {
        final sent = await DmApi(_api).sendSticker(
          widget.conversation.id,
          stickerId: message.stickerId!,
          replyToId: message.replyToId,
        );
        if (!mounted) return;
        setState(() => _replaceLocal(message.id, sent));
        _inbox?.bumpConversation(widget.conversation.id, sent);
        SuccessBurst.show(context, message: 'Đã gửi lại');
        return;
      }
      final rawSent = await DmApi(_api).send(
        widget.conversation.id,
        type: message.type,
        text: envelope == null
            ? (message.text.isEmpty ? null : message.text)
            : null,
        mediaUrl: message.mediaUrl,
        durationMs: message.durationMs,
        replyToId: message.replyToId,
        isEncrypted: envelope != null,
        encryptionAlgo: envelope?.algorithm,
        ciphertext: envelope?.ciphertextB64,
        nonce: envelope?.nonceB64,
        senderPublicKey: envelope?.senderPublicKeyB64,
        recipientPublicKey: envelope != null
            ? (message.recipientPublicKey ?? _peerE2eeKey?.publicKeyB64)
            : null,
        keyVersion: envelope?.keyVersion,
      );
      final sent = envelope != null
          ? rawSent.copyWith(text: message.text)
          : _decryptMessage(rawSent);
      if (!mounted) return;
      setState(() => _replaceLocal(message.id, sent));
      _inbox?.bumpConversation(widget.conversation.id, sent);
      SuccessBurst.show(context, message: 'Đã gửi lại');
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _failLocal(message.id));
      showSnack(
        context,
        dmErrorText(error.code, error.friendly),
        isError: true,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _failLocal(message.id));
      showSnack(context, 'Không gửi lại được tin nhắn.', isError: true);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
  }

  // ------------------------------------------------------------------ v2 ops
  /// Long-press menu (contract §2.3–§2.6).
  Future<void> _openActions(DmMessage message) async {
    if (message.isDeleted) return;
    final result = await showDmActionsSheet(
      context,
      message: message,
      myId: _myId,
    );
    if (result == null || !mounted) return;
    switch (result.action) {
      case DmMessageAction.react:
        final emoji = result.emoji;
        if (emoji != null) await _toggleReaction(message, emoji);
        return;
      case DmMessageAction.reply:
        _startReply(message);
        return;
      case DmMessageAction.pin:
        await _setPinned(message, true);
        return;
      case DmMessageAction.unpin:
        await _setPinned(message, false);
        return;
      case DmMessageAction.copy:
        await _copyMessage(message);
        return;
      case DmMessageAction.forward:
        await _forwardMessage(message);
        return;
      case DmMessageAction.edit:
        _startEdit(message);
        return;
      case DmMessageAction.unsend:
        await _unsendMessage(message);
        return;
    }
  }

  /// Optimistic reaction toggle with rollback (contract §2.3).
  Future<void> _toggleReaction(DmMessage message, String emoji) async {
    if (message.isDeleted) return;
    final index = _messages.indexWhere((item) => item.id == message.id);
    if (index < 0) return;
    final previous = _messages[index];
    final removing = dmMyReaction(previous.reactions) == emoji;
    setState(() {
      _messages[index] = previous.copyWith(
        reactions: dmToggleReaction(previous.reactions, emoji),
      );
    });
    try {
      final rawUpdated = removing
          ? await DmApi(_api)
                .unreact(widget.conversation.id, message.id, emoji: emoji)
          : await DmApi(_api).react(widget.conversation.id, message.id, emoji);
      final updated = _decryptMessage(rawUpdated);
      if (!mounted) return;
      setState(() {
        _applyServerMessage(updated);
        _syncPinned(updated);
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _applyServerMessage(previous));
      showSnack(
        context,
        dmErrorText(error.code, error.friendly),
        isError: true,
      );
    }
  }

  /// Optimistic pin / unpin with rollback (contract §2.6).
  Future<void> _setPinned(DmMessage message, bool pinned) async {
    final index = _messages.indexWhere((item) => item.id == message.id);
    final previous = index >= 0 ? _messages[index] : message;
    final previousPins = _pins;
    setState(() {
      if (index >= 0) {
        _messages[index] = previous.copyWith(pinned: pinned);
      }
      if (pinned) {
        _pins = [
          previous.copyWith(pinned: true),
          ..._pins.where((item) => item.id != message.id),
        ];
      } else {
        _pins = _pins
            .where((item) => item.id != message.id)
            .toList(growable: false);
      }
    });
    try {
      final rawUpdated = pinned
          ? await DmApi(_api).pin(widget.conversation.id, message.id)
          : await DmApi(_api).unpin(widget.conversation.id, message.id);
      final updated = _decryptMessage(rawUpdated);
      if (!mounted) return;
      setState(() {
        _applyServerMessage(updated);
        _syncPinned(updated);
      });
      showSnack(context, pinned ? 'Đã ghim tin nhắn' : 'Đã bỏ ghim tin nhắn');
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        if (index >= 0) _messages[index] = previous;
        _pins = previousPins;
      });
      showSnack(
        context,
        dmErrorText(error.code, error.friendly),
        isError: true,
      );
    }
  }

  Future<void> _copyMessage(DmMessage message) async {
    final text = message.text.trim();
    if (text.isEmpty) {
      showSnack(context, 'Tin nhắn này không có nội dung để sao chép.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    Haptics.tap();
    showSnack(context, 'Đã sao chép tin nhắn');
  }

  /// Forward one message (single picker fast path) or a multi-selection.
  ///
  /// Single message → the familiar one-tap picker. When [selection] holds more
  /// than one message the multi-target sheet is used instead, and every chosen
  /// thread receives the whole selection through the batch endpoint.
  Future<void> _forwardMessage(
    DmMessage message, {
    List<DmMessage>? selection,
  }) async {
    final batch = (selection ?? const <DmMessage>[]).where(
      (item) => !item.isDeleted && !item.pending,
    );
    final messages = batch.length > 1 ? batch.toList(growable: false) : [message];

    final targets = await showDmForwardMultiPicker(
      context,
      api: DmApi(_api),
      myId: _myId,
      excludeConversationId: widget.conversation.id,
    );
    if (targets == null || targets.isEmpty || !mounted) return;
    try {
      final hasEncrypted = messages.any((m) => m.isEncrypted);
      if (hasEncrypted) {
        // Zero-knowledge E2EE forward: server cannot read encrypted source text,
        // so re-encrypt locally for each 1:1 target conversation's peer key!
        var totalCreated = 0;
        var failedTargets = 0;
        for (final target in targets) {
          try {
            DmE2eePeerKey? targetPeerKey;
            if (!target.isGroup &&
                target.otherUser != null &&
                _myE2eeSecret != null &&
                _myE2eePublic != null) {
              targetPeerKey = await DmE2eeVault.instance.resolvePeerKey(
                peerUserId: target.otherUser!.id,
                api: _api,
              );
            }
            for (final item in messages) {
              if (item.isEncrypted && item.isText) {
                final plain = item.text.trim();
                if (plain.isEmpty) continue;
                final env = (targetPeerKey != null &&
                        _myE2eeSecret != null &&
                        _myE2eePublic != null)
                    ? DmE2eeVault.instance.encryptText(
                        mySecret: _myE2eeSecret!,
                        myPublicKey: _myE2eePublic!,
                        peerPublicKey: targetPeerKey.publicKeyBytes,
                        conversationId: target.id,
                        plaintext: plain,
                        keyVersion: targetPeerKey.keyVersion,
                      )
                    : null;
                await DmApi(_api).send(
                  target.id,
                  type: 'text',
                  text: env == null ? plain : null,
                  isEncrypted: env != null,
                  encryptionAlgo: env?.algorithm,
                  ciphertext: env?.ciphertextB64,
                  nonce: env?.nonceB64,
                  senderPublicKey: env?.senderPublicKeyB64,
                  recipientPublicKey: env != null ? targetPeerKey?.publicKeyB64 : null,
                  keyVersion: env?.keyVersion,
                );
                totalCreated++;
              } else {
                await DmApi(_api).forwardMessages(
                  widget.conversation.id,
                  messageIds: [item.id],
                  targetConversationIds: [target.id],
                );
                totalCreated++;
              }
            }
          } catch (_) {
            failedTargets++;
          }
        }
        if (!mounted) return;
        if (totalCreated == 0) {
          showSnack(context, 'Không chuyển tiếp được tin nhắn nào.', isError: true);
          return;
        }
        final label = targets.length == 1
            ? targets.first.title
            : '${targets.length - failedTargets} cuộc trò chuyện';
        showSnack(
          context,
          failedTargets == 0
              ? 'Đã chuyển tiếp tới $label'
              : 'Đã chuyển tiếp tới $label · $failedTargets nơi lỗi',
          isError: failedTargets > 0,
        );
        return;
      }

      final result = await DmApi(_api).forwardMessages(
        widget.conversation.id,
        messageIds: [for (final item in messages) item.id],
        targetConversationIds: [for (final target in targets) target.id],
      );
      if (!mounted) return;
      final failed = result.results.where((row) => !row.ok).length;
      if (result.totalCreated == 0) {
        showSnack(context, 'Không chuyển tiếp được tin nhắn nào.', isError: true);
        return;
      }
      final label = targets.length == 1
          ? targets.first.title
          : '${result.results.where((row) => row.ok).length} cuộc trò chuyện';
      showSnack(
        context,
        failed == 0
            ? 'Đã chuyển tiếp tới $label'
            : 'Đã chuyển tiếp tới $label · $failed nơi lỗi',
        isError: failed > 0,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(
        context,
        dmErrorText(error.code, error.friendly),
        isError: true,
      );
    }
  }

  /// Confirm, then optimistically recall (contract §2.5).
  Future<void> _unsendMessage(DmMessage message) async {
    final confirmed = await confirmUnsendMessage(context, message);
    if (!confirmed || !mounted) return;
    final index = _messages.indexWhere((item) => item.id == message.id);
    if (index < 0) return;
    final previous = _messages[index];
    final previousPins = _pins;
    setState(() {
      _messages[index] = previous.copyWith(
        deletedAt: DateTime.now(),
        text: '',
        reactions: const [],
        pinned: false,
      );
      _pins = _pins
          .where((item) => item.id != message.id)
          .toList(growable: false);
      if (_editing?.id == message.id) {
        _editing = null;
        _input.clear();
      }
      if (_replyingTo?.id == message.id) _replyingTo = null;
    });
    try {
      final updated = await DmApi(_api)
          .unsendMessage(widget.conversation.id, message.id);
      if (!mounted) return;
      setState(() => _replaceLocal(message.id, updated));
      Haptics.tap();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _messages[index] = previous;
        _pins = previousPins;
      });
      showSnack(
        context,
        dmErrorText(error.code, error.friendly),
        isError: true,
      );
    }
  }

  void _startReply(DmMessage message) {
    if (message.isDeleted) return;
    setState(() {
      _editing = null;
      _replyingTo = message;
    });
    _focus.requestFocus();
  }

  void _cancelReply() {
    if (_replyingTo == null) return;
    setState(() => _replyingTo = null);
  }

  void _startEdit(DmMessage message) {
    if (!DmMessage.canEdit(message, _myId)) {
      showSnack(context, 'Bạn chỉ có thể sửa tin nhắn văn bản của mình.');
      return;
    }
    setState(() {
      _replyingTo = null;
      _editing = message;
      _input.text = message.text;
      _input.selection = TextSelection.collapsed(offset: _input.text.length);
    });
    _focus.requestFocus();
  }

  void _cancelEdit() {
    if (_editing == null) return;
    setState(() {
      _editing = null;
      _input.clear();
    });
  }

  /// Briefly outlines a message in gold (used after jumping to a pin).
  void _flashHighlight(String messageId) {
    _highlightTimer?.cancel();
    setState(() => _highlightedMessageId = messageId);
    _highlightTimer = Timer(const Duration(milliseconds: 2200), () {
      if (!mounted) return;
      setState(() => _highlightedMessageId = null);
    });
  }

  /// Scrolls a message into view, loading older pages when necessary.
  Future<void> _revealMessage(String messageId) async {
    if (_revealing) return;
    _revealing = true;
    try {
      var found = _messages.any((item) => item.id == messageId);
      var attempts = 0;
      while (!found && _hasMore && _cursor != null && attempts < 10) {
        await _loadOlder();
        if (!mounted) return;
        attempts++;
        found = _messages.any((item) => item.id == messageId);
      }
      if (!mounted || !found) return;
      final index = _messages.indexWhere((item) => item.id == messageId);
      if (index < 0) return;
      // The list is reversed, so item N renders at timeline.length - 1 - N.
      final offset = (_messages.length - 1 - index) * 74.0;
      if (_scroll.hasClients) {
        _scroll.animateTo(
          offset.clamp(0.0, _scroll.position.maxScrollExtent),
          duration: DnkDurations.normal,
          curve: Curves.easeOut,
        );
      }
      _flashHighlight(messageId);
    } finally {
      _revealing = false;
    }
  }

  Future<void> _openPinnedSheet() async {
    final picked = await showDmPinnedSheet(
      context,
      api: DmApi(_api),
      conversationId: widget.conversation.id,
      myId: _myId,
      initial: _pins,
      decrypt: _decryptMessage,
    );
    if (picked == null || !mounted) return;
    await _revealMessage(picked.id);
  }

  // ------------------------------------------------------------------ build
  /// Builds lightweight slot descriptors (O(N) tiny value objects, ZERO widget
  /// allocations) so `ListView.builder` virtualizes message bubbles lazily.
  List<_TimelineSlot> _timelineSlots() {
    final slots = <_TimelineSlot>[];
    if (_loadingOlder) {
      slots.add(const _TimelineSlot.loadingOlder());
    } else if (!widget.conversation.isGroup && !_hasMore) {
      slots.add(const _TimelineSlot.e2eeBanner());
    }
    DmMessage? previous;
    for (var i = 0; i < _messages.length; i++) {
      final message = _messages[i];
      final next = i + 1 < _messages.length ? _messages[i + 1] : null;
      final createdAt = message.createdAt;
      final startsDay =
          createdAt != null && !dmSameDay(previous?.createdAt, createdAt);
      final first = previous == null ||
          startsDay ||
          previous.senderId != message.senderId;
      final last = next == null ||
          next.senderId != message.senderId ||
          !dmSameDay(createdAt, next.createdAt);
      if (startsDay) {
        slots.add(_TimelineSlot.day(messageId: message.id, date: createdAt));
      }
      slots.add(_TimelineSlot.message(index: i, first: first, last: last));
      previous = message;
    }
    return slots;
  }

  Widget _buildTimelineSlot(_TimelineSlot slot) {
    switch (slot.kind) {
      case _TimelineSlotKind.loadingOlder:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: DnkColors.gold,
              ),
            ),
          ),
        );
      case _TimelineSlotKind.e2eeBanner:
        return Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 12),
          child: Center(
            child: GestureDetector(
              onTap: _showE2eeSecuritySheet,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: (_e2eeReady ? DnkColors.success : DnkColors.gold)
                      .withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (_e2eeReady ? DnkColors.success : DnkColors.gold)
                        .withValues(alpha: 0.28),
                    width: 0.7,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _e2eeReady
                          ? Icons.lock_rounded
                          : (_needsE2eeRestore
                                ? Icons.key_off_rounded
                                : Icons.shield_outlined),
                      size: 12,
                      color: _e2eeReady ? DnkColors.success : DnkColors.gold,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _e2eeReady
                            ? 'Mã hóa đầu cuối X25519 · Bảo vệ quyền riêng tư 100%'
                            : (_needsE2eeRestore
                                  ? 'Đăng nhập lại bằng mật khẩu để mở khoá tin nhắn mã hoá trên thiết bị này'
                                  : 'Bảo mật E2EE sẵn sàng · Chạm xem mã an toàn'),
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10.6,
                          fontWeight: FontWeight.w600,
                          color: _e2eeReady ? DnkColors.success : DnkColors.goldBright,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      case _TimelineSlotKind.day:
        return RepaintBoundary(
          key: ValueKey<String>('day-${slot.messageId}'),
          child: DmDaySeparator(label: dmDayLabel(slot.date)),
        );
      case _TimelineSlotKind.message:
        final message = _messages[slot.messageIndex];
        return RepaintBoundary(
          key: ValueKey<String>('msg-${message.id}'),
          child: DmBubbleGrouping(
            first: slot.first,
            last: slot.last,
            child: _messageRow(
              message,
              showAvatar: slot.last,
              showSenderName: widget.conversation.isGroup && slot.first,
              tight: !slot.last,
            ),
          ),
        );
    }
  }

  String _initialsOf(String? name, {String fallback = '?'}) {
    final trimmed = (name ?? '').trim();
    if (trimmed.isEmpty) return fallback;
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'
        .toUpperCase();
  }

  Widget _messageRow(
    DmMessage message, {
    bool showAvatar = true,
    bool showSenderName = false,
    bool tight = false,
  }) {
    final mine = message.senderId == _myId;
    final other = widget.conversation.otherUser;
    final senderAvatarUrl = message.senderAvatar ?? other?.avatarUrl;
    final senderInitials = _initialsOf(
      message.senderName,
      fallback: other?.initials ?? '?',
    );
    final isMediaImage = message.isImage;
    final isVoice = message.isVoice;
    final highlighted = _highlightedMessageId == message.id;
    final replyTo = message.replyTo;
    // A recalled message renders as a muted italic strip with no media (§2.1).
    final Widget bubble;
    if (message.isDeleted) {
      bubble = DmDeletedBubble(mine: mine);
    } else if (isMediaImage) {
      bubble = DmImageBubble(
        message: message,
        mine: mine,
        peerRead: message.read,
        highlighted: highlighted,
        onLongPress: () => _openActions(message),
        onReplyTap: replyTo == null ? null : () => _revealMessage(replyTo.id),
      );
    } else if (isVoice) {
      bubble = DmVoiceBubble(
        message: message,
        mine: mine,
        peerRead: message.read,
        highlighted: highlighted,
        onLongPress: () => _openActions(message),
        onReplyTap: replyTo == null ? null : () => _revealMessage(replyTo.id),
      );
    } else if (message.isSticker) {
      bubble = DmStickerBubble(
        message: message,
        mine: mine,
        peerRead: message.read,
        highlighted: highlighted,
        onLongPress: () => _openActions(message),
        onReplyTap: replyTo == null ? null : () => _revealMessage(replyTo.id),
      );
    } else {
      bubble = DmTextBubble(
        message: message,
        mine: mine,
        peerRead: message.read,
        highlighted: highlighted,
        onLongPress: () => _openActions(message),
        onReplyTap: replyTo == null ? null : () => _revealMessage(replyTo.id),
      );
    }
    final width = MediaQuery.sizeOf(context).width;
    final row = Row(
      mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (!mine) ...[
          if (showAvatar)
            DnkAvatar(
              imageUrl: _api.absoluteUrl(senderAvatarUrl),
              initials: senderInitials,
              size: 27,
              borderColor: DnkColors.borderSoft,
            )
          else
            const SizedBox(width: 27),
          const SizedBox(width: 7),
        ],
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width * 0.76),
            child: Column(
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (!mine && showSenderName && (message.senderName ?? '').trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 2),
                    child: Text(
                      message.senderName!.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                  ),
                DmSwipeToReply(
                  mine: mine,
                  enabled: !message.isDeleted,
                  onReply: () => _startReply(message),
                  onDoubleTapHeart: () => _toggleReaction(message, '❤️'),
                  child: bubble,
                ),
                if (message.reactions.isNotEmpty)
                  DmReactionRow(
                    reactions: message.reactions,
                    mine: mine,
                    onToggle: (emoji) => _toggleReaction(message, emoji),
                    onLongPress: () => _openActions(message),
                  ),
                if (message.failed)
                  GestureDetector(
                    onTap: () => _retry(message),
                    child: const Padding(
                      padding: EdgeInsets.only(top: 3),
                      child: Text(
                        'Gửi lỗi · chạm để thử lại',
                        style: TextStyle(
                          fontSize: 9.5,
                          color: DnkColors.danger,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (mine) const SizedBox(width: 2),
      ],
    );
    return RepaintBoundary(
      child: Padding(
        padding: EdgeInsets.only(bottom: tight ? 2 : 8),
        child: row,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final other = widget.conversation.otherUser;
    final slots = _timelineSlots();
    return DmThemeScope(
      mood: _mood,
      child: Scaffold(
      backgroundColor: _mood.backdropTop,
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            DnkAvatar(
              imageUrl: _api.absoluteUrl(widget.conversation.avatarUrl),
              initials: widget.conversation.initials,
              size: 34,
              live: other?.isLive ?? false,
              onTap: other == null
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => UserProfilePage(userId: other.id),
                      ),
                    ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          widget.conversation.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                      ),
                      if ((other?.vipTier ?? 0) > 0) ...[
                        const SizedBox(width: 5),
                        VipBadge(level: other!.vipTier, compact: true),
                      ],
                    ],
                  ),
                  Row(
                    children: [
                      if (!widget.conversation.isGroup) ...[
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _peerOnline
                                ? DnkColors.success
                                : DnkColors.textTertiary.withValues(alpha: 0.55),
                            boxShadow: _peerOnline
                                ? [
                                    BoxShadow(
                                      color: DnkColors.success.withValues(alpha: 0.55),
                                      blurRadius: 6,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: ValueListenableBuilder<bool>(
                          valueListenable: _peerTyping,
                          builder: (context, typingNow, _) => Text(
                          typingNow
                              ? 'đang nhập…'
                              : widget.conversation.isGroup
                                  ? '${widget.conversation.memberCount} thành viên'
                                  : '@${other?.username ?? 'nguoi_dung'} · ${_presenceLabel()}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 10.5,
                            color: typingNow
                                ? DnkColors.goldBright
                                : (!widget.conversation.isGroup && _peerOnline)
                                    ? DnkColors.success
                                    : DnkColors.textTertiary,
                          ),
                        ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Builder(
            builder: (context) {
              final mini = context.watch<MiniPlayerState>();
              final activeRoomId = mini.hasSession ? (mini.room?.id ?? '') : '';
              if (activeRoomId.isEmpty) return const SizedBox.shrink();
              return IconButton(
                onPressed: () {
                  Haptics.impact();
                  _input.text =
                      '🎙️ Mời bạn vào nghe phòng Live cùng mình nhé! dnkradio://live/$activeRoomId';
                  unawaited(_sendText());
                },
                tooltip: 'Mời vào phòng Live đang nghe',
                icon: const Icon(
                  Icons.podcasts_rounded,
                  size: 20,
                  color: DnkColors.live,
                ),
              );
            },
          ),
          if (!widget.conversation.isGroup)
            IconButton(
              onPressed: _showE2eeSecuritySheet,
              tooltip: 'Mã hóa đầu cuối E2EE',
              icon: Icon(
                _e2eeReady ? Icons.verified_user_rounded : Icons.lock_outline_rounded,
                size: 19.5,
                color: _e2eeReady ? DnkColors.success : DnkColors.gold,
              ),
            ),
          IconButton(
            onPressed: _openThemePickerSheet,
            tooltip: 'Chủ đề trò chuyện',
            icon: Icon(
              Icons.palette_outlined,
              size: 20,
              color: _mood.accent,
            ),
          ),
          IconButton(
            onPressed: _openSearch,
            tooltip: 'Tìm tin nhắn',
            icon: const Icon(
              Icons.search_rounded,
              size: 21,
              color: DnkColors.textSecondary,
            ),
          ),
          if (other != null)
            IconButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => UserProfilePage(userId: other.id),
                ),
              ),
              tooltip: 'Hồ sơ',
              icon: const Icon(
                Icons.person_outline_rounded,
                size: 21,
                color: DnkColors.textSecondary,
              ),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_mood.backdropTop, _mood.backdropBottom],
          ),
        ),
        child: GoldArrivalFlash(
          trigger: _arrivalTick,
          child: Column(
          children: [
            if (other != null && other.isLive && (other.liveRoomId ?? '').isNotEmpty)
              InkWell(
                onTap: () {
                  Haptics.impact();
                  AppNav.push(
                    Routes.liveRoom,
                    args: LiveRoomArgs(roomId: other.liveRoomId!),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: DnkColors.live.withValues(alpha: 0.14),
                    border: Border(
                      bottom: BorderSide(color: DnkColors.live.withValues(alpha: 0.35)),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.podcasts_rounded, size: 16, color: DnkColors.live),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${other.displayName} đang phát sóng trực tiếp · Chạm để vào nghe ngay',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: DnkColors.textPrimary,
                          ),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, size: 18, color: DnkColors.goldBright),
                    ],
                  ),
                ),
              ),
            if (_pins.isNotEmpty)
              DmPinnedBanner(
                message: _pins.first,
                total: _pins.length,
                onTap: _openPinnedSheet,
              ),
            Expanded(
              child: _loading
                  ? const SkeletonList(rows: 8, leadingSize: 30)
                  : _error != null && _messages.isEmpty
                  ? ErrorPane(error: _error!, onRetry: _load)
                  : _messages.isEmpty
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const EmptyState(
                            icon: Icons.waving_hand_rounded,
                            title: 'Bắt đầu cuộc trò chuyện',
                            message: 'Gửi lời chào đầu tiên để bắt đầu cuộc trò chuyện thú vị.',
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              for (final quick in const [
                                '👋 Chào bạn!',
                                '🎙️ Hôm nay có lên phòng Live không?',
                                '🔥 Giọng bạn hay quá!',
                                '✨ Rất vui được làm quen!',
                              ])
                                ActionChip(
                                  backgroundColor: DnkColors.surface2,
                                  side: BorderSide(
                                    color: DnkColors.gold.withValues(alpha: 0.4),
                                  ),
                                  label: Text(
                                    quick,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: DnkColors.textPrimary,
                                    ),
                                  ),
                                  onPressed: () {
                                    Haptics.tap();
                                    _input.text = quick;
                                    unawaited(_sendText());
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    )
                  : Stack(
                      children: [
                        ListView.builder(
                          controller: _scroll,
                          reverse: true,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                          itemCount: slots.length + 1,
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return ValueListenableBuilder<bool>(
                                valueListenable: _peerTyping,
                                builder: (context, typing, _) => typing
                                    ? Padding(
                                        padding: const EdgeInsets.only(
                                          top: 4,
                                          bottom: 6,
                                        ),
                                        child: DmTypingBubble(
                                          name: widget
                                              .conversation.otherUser?.displayName,
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                              );
                            }
                            return _buildTimelineSlot(
                              slots[slots.length - index],
                            );
                          },
                        ),
                        if (_showJumpToBottom)
                          Positioned(
                            right: 14,
                            bottom: 12,
                            child: GestureDetector(
                              onTap: () {
                                Haptics.tap();
                                setState(() {
                                  _showJumpToBottom = false;
                                  _unreadWhileScrolled = 0;
                                });
                                _scrollToBottom();
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: DnkColors.surface.withValues(alpha: 0.95),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: DnkColors.goldBright.withValues(alpha: 0.7),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.35),
                                      blurRadius: 10,
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.arrow_downward_rounded,
                                      size: 15,
                                      color: DnkColors.goldBright,
                                    ),
                                    if (_unreadWhileScrolled > 0) ...[
                                      const SizedBox(width: 5),
                                      Text(
                                        '$_unreadWhileScrolled tin mới',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: DnkColors.goldBright,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            _composer(),
          ],
        ),
      ),
      ),
      ),
    );
  }

  Widget _composer() {
    final palette = DayPhaseScope.paletteOf(context);
    final editing = _editing;
    final replying = _replyingTo;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        decoration: BoxDecoration(
          color: palette.ink2,
          border: Border(top: BorderSide(color: palette.borderSoft)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (editing != null) _editStrip(editing),
            if (editing == null && replying != null) _replyStrip(replying),
            // Keep `_inputBar()` mounted while `_recording == true` so `dm-mic-button`
            // NEVER unmounts during a long-press hold!
            _inputBar(),
          ],
        ),
      ),
    );
  }

  /// “Đang chỉnh sửa” bar above the composer (contract §2.4).
  Widget _editStrip(DmMessage message) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, left: 2, right: 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
        decoration: BoxDecoration(
          color: DnkColors.gold.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.38)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.edit_outlined,
              size: 14,
              color: DnkColors.goldBright,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Đang chỉnh sửa',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                      color: DnkColors.goldBright,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    message.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11,
                      color: DnkColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: _cancelEdit,
              visualDensity: VisualDensity.compact,
              tooltip: 'Huỷ chỉnh sửa',
              icon: const Icon(
                Icons.close_rounded,
                size: 17,
                color: DnkColors.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Quote strip above the composer while replying (contract §2.2).
  Widget _replyStrip(DmMessage message) {
    final mine = message.senderId == _myId;
    final sender = mine ? 'Bạn' : (message.senderName ?? 'Người dùng');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, left: 2, right: 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
        decoration: BoxDecoration(
          color: DnkColors.surface2,
          borderRadius: BorderRadius.circular(10),
          // Uniform colour: Flutter asserts on a rounded box whose border
          // sides differ in colour.
          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.reply_rounded,
                        size: 11,
                        color: DnkColors.gold,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Đang trả lời $sender',
                        style: const TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.goldBright,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    dmPreview(message),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: _cancelReply,
              visualDensity: VisualDensity.compact,
              tooltip: 'Huỷ trả lời',
              icon: const Icon(
                Icons.close_rounded,
                size: 17,
                color: DnkColors.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inputBar() {
    final editing = _editing != null;
    // CRITICAL FIX: Keep `Row.children` at a CONSTANT 3-slot layout
    // `[Expanded(...), SizedBox(6), ListenableBuilder(key: ValueKey('dm-composer-action-slot'))]`
    // so flipping `_recording` false -> true NEVER unmounts `GestureDetector(key: 'dm-mic-button')`
    // mid-long-press and `onLongPressEnd` ALWAYS fires on finger release!
    return Row(
      children: [
        Expanded(
          child: _recording
              ? _recordingBar()
              : Row(
                  children: [
                    if (!editing) ...[
                      _ComposerIcon(
                        icon: Icons.add_circle_outline_rounded,
                        color: _mood.accent,
                        onTap: _openQuickActionsSheet,
                      ),
                      if (!kIsWeb)
                        _ComposerIcon(
                          icon: Icons.photo_camera_outlined,
                          color: _mood.accent,
                          onTap: () => _sendImage(camera: true),
                        ),
                      _ComposerIcon(
                        icon: Icons.photo_library_outlined,
                        color: _mood.accent,
                        onTap: () => _sendImage(camera: false),
                      ),
                      // Stickers (v3.5.0): a one-tap emoji-art picker, no upload.
                      _ComposerIcon(
                        icon: Icons.emoji_emotions_outlined,
                        color: _mood.accent,
                        onTap: _pickSticker,
                      ),
                      if (LiveRoomController.current != null &&
                          !LiveRoomController.current!.isEnded)
                        _ComposerIcon(
                          icon: Icons.podcasts_rounded,
                          color: DnkColors.live,
                          onTap: _sendActiveLiveInvite,
                        ),
                    ] else
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 7),
                        child: Icon(
                          Icons.edit_outlined,
                          size: 20,
                          color: DnkColors.goldBright,
                        ),
                      ),
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: DnkColors.surface2,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: editing
                                ? DnkColors.gold.withValues(alpha: 0.55)
                                : DnkColors.borderSoft,
                          ),
                        ),
                        child: TextField(
                          controller: _input,
                          focusNode: _focus,
                          minLines: 1,
                          maxLines: 5,
                          maxLength: 4000,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _sendText(),
                          onChanged: (value) {
                            if (value.trim().isEmpty) {
                              _stopTyping();
                            } else {
                              _signalTyping();
                            }
                          },
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 14,
                            color: DnkColors.textPrimary,
                          ),
                          cursorColor: DnkColors.gold,
                          decoration: InputDecoration(
                            hintText: editing ? 'Nhập nội dung mới…' : 'Nhắn tin…',
                            hintStyle: const TextStyle(
                              fontSize: 13.5,
                              color: DnkColors.textTertiary,
                            ),
                            counterText: '',
                            isDense: true,
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(vertical: 11),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(width: 6),
        ListenableBuilder(
          key: const ValueKey<String>('dm-composer-action-slot'),
          listenable: _input,
          builder: (context, _) => _sendMicSlot(editing),
        ),
      ],
    );
  }

  /// Send <-> mic morph. Only this slot rebuilds on keystrokes (no
  /// screen-wide setState while typing).
  Widget _sendMicSlot(bool editing) {
    final hasText = _input.text.trim().isNotEmpty;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedSwitcher(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 160),
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: animation,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: KeyedSubtree(
        key: ValueKey<int>(
          (hasText || _uploading) ? 1 : (editing ? 2 : 3),
        ),
        child: _sendMicInner(editing, hasText),
      ),
    );
  }

  Widget _sendMicInner(bool editing, bool hasText) {
    return (hasText || _uploading)
        ? GestureDetector(
            key: const ValueKey<String>('dm-send-button'),
            onTap: _uploading ? null : _sendText,
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: _mood.bubbleGradient),
              ),
              child: _uploading
                  ? Padding(
                      padding: const EdgeInsets.all(12),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          _mood.bubbleText,
                        ),
                      ),
                    )
                  : Icon(
                      editing ? Icons.check_rounded : Icons.send_rounded,
                      size: 19,
                      color: _mood.bubbleText,
                    ),
            ),
          )
        : editing
        ? const SizedBox(width: 42)
        : GestureDetector(
            key: const ValueKey<String>('dm-mic-button'),
            onTap: () {
              if (_recording) {
                unawaited(_finishRecording());
              } else {
                showSnack(
                  context,
                  'Giữ nút micro để ghi âm, thả tay để gửi · vuốt trái để huỷ.',
                );
              }
            },
            onLongPressStart: (_) => unawaited(_startRecording(isHold: true)),
            onLongPressMoveUpdate: (details) =>
                _updateRecordingDrag(details.localOffsetFromOrigin),
            onLongPressEnd: (_) {
              if (!_recordLocked) unawaited(_finishRecording());
            },
            onLongPressCancel: () {
              if (!_recordLocked) {
                _recordCancelled = true;
                unawaited(_finishRecording());
              }
            },
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _recording ? DnkColors.heart : DnkColors.surface2,
                border: Border.all(
                  color: _recording ? DnkColors.heart : DnkColors.border,
                ),
              ),
              child: Icon(
                _recording ? Icons.send_rounded : Icons.mic_rounded,
                size: 21,
                color: _recording ? Colors.white : DnkColors.goldBright,
              ),
            ),
          );
  }

  Widget _recordingBar() => ValueListenableBuilder<int>(
        valueListenable: _recordTick,
        builder: (context, _, _) => _recordingBarBody(),
      );

  Widget _recordingBarBody() {
    final progress = (_recordSeconds / 60).clamp(0.0, 1.0);
    return Row(
      children: [
        GestureDetector(
          onTap: () {
            _recordCancelled = true;
            _finishRecording();
          },
          child: const Padding(
            padding: EdgeInsets.all(8),
            child: Icon(
              Icons.delete_outline_rounded,
              color: DnkColors.danger,
              size: 22,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: DnkColors.live,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    dmDuration(_recordSeconds * 1000),
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _recordCancelled
                          ? 'Thả để huỷ'
                          : _recordLocked
                              ? '🔒 Rảnh tay · chạm Gửi'
                              : '↑ Vuốt lên khoá · ← Vuốt trái huỷ',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10,
                        color: _recordCancelled
                            ? DnkColors.danger
                            : _recordLocked
                                ? DnkColors.goldBright
                                : DnkColors.textTertiary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 3,
                  backgroundColor: DnkColors.surface3,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    DnkColors.live,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _TimelineSlotKind { loadingOlder, e2eeBanner, day, message }

class _TimelineSlot {
  const _TimelineSlot.loadingOlder()
      : kind = _TimelineSlotKind.loadingOlder,
        messageIndex = -1,
        first = false,
        last = false,
        messageId = null,
        date = null;

  const _TimelineSlot.e2eeBanner()
      : kind = _TimelineSlotKind.e2eeBanner,
        messageIndex = -1,
        first = false,
        last = false,
        messageId = null,
        date = null;

  const _TimelineSlot.day({required this.messageId, required this.date})
      : kind = _TimelineSlotKind.day,
        messageIndex = -1,
        first = false,
        last = false;

  const _TimelineSlot.message({
    required int index,
    required this.first,
    required this.last,
  })  : kind = _TimelineSlotKind.message,
        messageIndex = index,
        messageId = null,
        date = null;

  final _TimelineSlotKind kind;
  final int messageIndex;
  final bool first;
  final bool last;
  final String? messageId;
  final DateTime? date;
}

class _ComposerIcon extends StatelessWidget {
  const _ComposerIcon({
    required this.icon,
    required this.onTap,
    this.color = DnkColors.goldBright,
  });

  final IconData icon;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon, size: 21, color: color),
      ),
    );
  }
}

class _DmQuickActionSheet extends StatefulWidget {
  const _DmQuickActionSheet({
    required this.mood,
    required this.activeLive,
    required this.miniRoom,
    required this.onLoadLiveRooms,
    required this.onInviteRoom,
    required this.onSendSticker,
    required this.onSendGreeting,
    required this.onOpenTheme,
    required this.onPickPhoto,
  });

  final DmChatMood mood;
  final LiveRoomController? activeLive;
  final Room? miniRoom;
  final Future<List<Room>> Function() onLoadLiveRooms;
  final void Function(String roomId, String title) onInviteRoom;
  final ValueChanged<String> onSendSticker;
  final ValueChanged<String> onSendGreeting;
  final VoidCallback onOpenTheme;
  final ValueChanged<bool> onPickPhoto;

  @override
  State<_DmQuickActionSheet> createState() => _DmQuickActionSheetState();
}

class _DmQuickActionSheetState extends State<_DmQuickActionSheet> {
  static const List<({String id, String label})> _luxuryStickers = [
    (id: 'nv_cun_chao', label: 'Chào thân'),
    (id: 'nv_meo_vui', label: 'Tươi vui'),
    (id: 'nv_tho_hon', label: 'Yêu thương'),
    (id: 'nv_meo_dj', label: 'DJ Night'),
    (id: 'yeu_thuong', label: 'Thả tim'),
    (id: 'tim_rong', label: 'Tri kỷ'),
  ];

  static const List<String> _greetings = [
    '✨ Chúc bạn một buổi tối thật nhiều năng lượng tích cực!',
    '🎙️ Lên sóng DNK Radio cùng mình nhé!',
    '🌹 Gửi bạn ngàn hoa & lời chúc rực rỡ nhất!',
  ];

  List<Room> _liveRooms = const [];
  bool _loadingRooms = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final rooms = await widget.onLoadLiveRooms();
    if (!mounted) return;
    setState(() {
      _liveRooms = rooms;
      _loadingRooms = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentRoomId = widget.activeLive?.roomId ?? widget.miniRoom?.id;
    final currentRoomTitle = widget.activeLive?.title ?? widget.miniRoom?.title ?? 'Phòng Live';
    return Container(
      decoration: const BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
        border: Border(top: BorderSide(color: DnkColors.border)),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.paddingOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: DnkColors.borderSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 18, color: widget.mood.accent),
                const SizedBox(width: 8),
                const Text(
                  'Tác vụ nhanh & Lời chào sang trọng',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: DnkColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (currentRoomId != null && currentRoomId.isNotEmpty) ...[
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => widget.onInviteRoom(currentRoomId, currentRoomTitle),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        DnkColors.live.withValues(alpha: 0.22),
                        widget.mood.accent.withValues(alpha: 0.14),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: DnkColors.live.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.podcasts_rounded, color: DnkColors.live, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Mời vào phòng Live đang nghe',
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: DnkColors.textPrimary,
                              ),
                            ),
                            Text(
                              currentRoomTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: DnkColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.send_rounded, size: 18, color: DnkColors.goldBright),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ] else if (!_loadingRooms && _liveRooms.isNotEmpty) ...[
              const Text(
                'Mời vào phòng Live đang phát sóng',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _liveRooms.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final r = _liveRooms[i];
                    return ActionChip(
                      backgroundColor: DnkColors.surface2,
                      side: BorderSide(color: DnkColors.live.withValues(alpha: 0.45)),
                      avatar: const Icon(Icons.podcasts_rounded, size: 15, color: DnkColors.live),
                      label: Text(
                        r.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.textPrimary,
                        ),
                      ),
                      onPressed: () => widget.onInviteRoom(r.id, r.title),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
            const Text(
              'Sticker chào sang trọng (gửi ngay)',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: DnkColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _luxuryStickers.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final item = _luxuryStickers[i];
                  return GestureDetector(
                    onTap: () => widget.onSendSticker(item.id),
                    child: Container(
                      width: 78,
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: DnkColors.surface2,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: widget.mood.accent.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          DmStickerArt(stickerId: item.id, size: 54),
                          const SizedBox(height: 3),
                          Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: DnkColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final g in _greetings)
                  ActionChip(
                    backgroundColor: DnkColors.surface2,
                    side: BorderSide(color: widget.mood.accent.withValues(alpha: 0.35)),
                    label: Text(
                      g,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    onPressed: () => widget.onSendGreeting(g),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: widget.onOpenTheme,
                    icon: Icon(Icons.palette_outlined, size: 17, color: widget.mood.accent),
                    label: const Text('Chủ đề chat'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => widget.onPickPhoto(false),
                    icon: Icon(Icons.photo_library_outlined, size: 17, color: widget.mood.accent),
                    label: const Text('Gửi ảnh'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
