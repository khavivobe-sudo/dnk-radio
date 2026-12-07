/// Pure Dart RFC-compliant End-to-End Encryption (E2EE) engine for DNK Radio
/// Private Messaging (DM):
///  - X25519 Elliptic-Curve Diffie-Hellman key agreement (RFC 7748)
///  - HKDF-SHA256 domain-separated key derivation (RFC 5869)
///  - ChaCha20-Poly1305 Authenticated Encryption with Associated Data (RFC 8439)
///  - 60-digit Safety Number verification fingerprint (Signal-style)
///
/// Server Zero-Knowledge Guarantee:
///  - Plaintext NEVER leaves the sender's device once peer public key is known.
///  - The backend only relays opaque `ciphertext`, `nonce`, and `senderPublicKey`.
///  - Any tampering with ciphertext, nonce, tag, or conversation AAD fails AEAD verification.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../../core/api/api_client.dart';
import '../../core/storage/local_store.dart';

const String kDmE2eeAlgorithm = 'x25519-chacha20poly1305-v1';

// ============================================================================
// 1. X25519 (RFC 7748 §5) — Montgomery Ladder over GF(2^255 - 19)
// ============================================================================

class X25519 {
  X25519._();

  static final BigInt _p = (BigInt.one << 255) - BigInt.from(19);
  static final BigInt _pMinus2 = _p - BigInt.two;
  static final BigInt _a24 = BigInt.from(121665);

  static final Uint8List basepoint = Uint8List(32)..[0] = 9;

  /// Generates a fresh cryptographically random 32-byte clamped scalar.
  static Uint8List generateSecretScalar([math.Random? rng]) {
    final random = rng ?? math.Random.secure();
    final bytes = Uint8List(32);
    for (var i = 0; i < 32; i++) {
      bytes[i] = random.nextInt(256);
    }
    return clampScalar(bytes);
  }

  /// Applies RFC 7748 §5 clamping to a 32-byte scalar.
  static Uint8List clampScalar(Uint8List scalar) {
    if (scalar.length != 32) {
      throw ArgumentError('X25519 scalar must be 32 bytes');
    }
    final out = Uint8List.fromList(scalar);
    out[0] &= 248;
    out[31] &= 127;
    out[31] |= 64;
    return out;
  }

  /// Derives the 32-byte X25519 public key from a 32-byte secret scalar.
  static Uint8List publicKeyFromSecret(Uint8List secretScalar) =>
      scalarMult(secretScalar, basepoint);

  /// Computes X25519(k, u) per RFC 7748 §5.
  static Uint8List scalarMult(Uint8List kBytes, Uint8List uBytes) {
    if (kBytes.length != 32 || uBytes.length != 32) {
      throw ArgumentError('X25519 inputs must be 32 bytes');
    }
    final k = _decodeLittleEndian(clampScalar(kBytes));
    final uClean = Uint8List.fromList(uBytes);
    uClean[31] &= 127; // Mask unused MSB per RFC 7748 §5
    final x1 = _decodeLittleEndian(uClean) % _p;

    var x2 = BigInt.one;
    var z2 = BigInt.zero;
    var x3 = x1;
    var z3 = BigInt.one;
    var swap = 0;

    for (var t = 254; t >= 0; t--) {
      final kt = ((k >> t) & BigInt.one).toInt();
      swap ^= kt;
      if (swap == 1) {
        final tx = x2;
        x2 = x3;
        x3 = tx;
        final tz = z2;
        z2 = z3;
        z3 = tz;
      }
      swap = kt;

      final a = _modP(x2 + z2);
      final aa = _modP(a * a);
      final b = _modP(x2 - z2);
      final bb = _modP(b * b);
      final e = _modP(aa - bb);
      final c = _modP(x3 + z3);
      final d = _modP(x3 - z3);
      final da = _modP(d * a);
      final cb = _modP(c * b);
      final sumDaCb = _modP(da + cb);
      final diffDaCb = _modP(da - cb);
      x3 = _modP(sumDaCb * sumDaCb);
      z3 = _modP(x1 * _modP(diffDaCb * diffDaCb));
      x2 = _modP(aa * bb);
      z2 = _modP(e * _modP(aa + _modP(_a24 * e)));
    }

    if (swap == 1) {
      final tx = x2;
      x2 = x3;
      x3 = tx;
      final tz = z2;
      z2 = z3;
      z3 = tz;
    }

    final result = _modP(x2 * z2.modPow(_pMinus2, _p));
    return _encodeLittleEndian32(result);
  }

  /// Checks whether a 32-byte shared secret is all zeros (low-order point).
  static bool isAllZero(Uint8List bytes) {
    var acc = 0;
    for (final b in bytes) {
      acc |= b;
    }
    return acc == 0;
  }

  static BigInt _modP(BigInt v) {
    final r = v % _p;
    return r.isNegative ? r + _p : r;
  }

  static BigInt _decodeLittleEndian(Uint8List bytes) {
    var res = BigInt.zero;
    for (var i = bytes.length - 1; i >= 0; i--) {
      res = (res << 8) | BigInt.from(bytes[i]);
    }
    return res;
  }

  static Uint8List _encodeLittleEndian32(BigInt v) {
    final out = Uint8List(32);
    var cur = v;
    for (var i = 0; i < 32; i++) {
      out[i] = (cur & BigInt.from(0xFF)).toInt();
      cur = cur >> 8;
    }
    return out;
  }
}

// ============================================================================
// 2. HKDF-SHA256 (RFC 5869)
// ============================================================================

Uint8List hkdfSha256({
  required Uint8List ikm,
  required Uint8List salt,
  required Uint8List info,
  int length = 32,
}) {
  final actualSalt = salt.isEmpty ? Uint8List(32) : salt;
  final prk = crypto.Hmac(crypto.sha256, actualSalt).convert(ikm).bytes;
  final out = BytesBuilder(copy: false);
  List<int> prev = const [];
  var counter = 1;
  while (out.length < length) {
    final input = BytesBuilder(copy: false)
      ..add(prev)
      ..add(info)
      ..addByte(counter);
    prev = crypto.Hmac(crypto.sha256, prk).convert(input.toBytes()).bytes;
    out.add(prev);
    counter++;
  }
  return Uint8List.sublistView(out.toBytes(), 0, length);
}

// ============================================================================
// 3. ChaCha20-Poly1305 AEAD (RFC 8439 §2.8)
// ============================================================================

class ChaCha20Poly1305 {
  ChaCha20Poly1305._();

  static final BigInt _polyP = (BigInt.one << 130) - BigInt.from(5);
  static final BigInt _mask128 = (BigInt.one << 128) - BigInt.one;
  static final BigInt _rClamp = BigInt.parse('0ffffffc0ffffffc0ffffffc0fffffff', radix: 16);

  static const int _m32 = 0xFFFFFFFF;

  static int _rotl32(int v, int shift) =>
      (((v & _m32) << shift) | ((v & _m32) >>> (32 - shift))) & _m32;

  static void _quarterRound(Uint32List s, int a, int b, int c, int d) {
    s[a] = (s[a] + s[b]) & _m32;
    s[d] = _rotl32(s[d] ^ s[a], 16);
    s[c] = (s[c] + s[d]) & _m32;
    s[b] = _rotl32(s[b] ^ s[c], 12);
    s[a] = (s[a] + s[b]) & _m32;
    s[d] = _rotl32(s[d] ^ s[a], 8);
    s[c] = (s[c] + s[d]) & _m32;
    s[b] = _rotl32(s[b] ^ s[c], 7);
  }

  static int _le32(Uint8List b, int off) =>
      b[off] | (b[off + 1] << 8) | (b[off + 2] << 16) | (b[off + 3] << 24);

  /// Generates one 64-byte ChaCha20 keystream block per RFC 8439 §2.3.
  static Uint8List chacha20Block(Uint8List key, int counter, Uint8List nonce) {
    final init = Uint32List(16);
    init[0] = 0x61707865; // "expa"
    init[1] = 0x3320646e; // "nd 3"
    init[2] = 0x79622d32; // "2-by"
    init[3] = 0x6b206574; // "te k"
    for (var i = 0; i < 8; i++) {
      init[4 + i] = _le32(key, i * 4);
    }
    init[12] = counter & _m32;
    init[13] = _le32(nonce, 0);
    init[14] = _le32(nonce, 4);
    init[15] = _le32(nonce, 8);

    final work = Uint32List.fromList(init);
    for (var i = 0; i < 10; i++) {
      // Column rounds
      _quarterRound(work, 0, 4, 8, 12);
      _quarterRound(work, 1, 5, 9, 13);
      _quarterRound(work, 2, 6, 10, 14);
      _quarterRound(work, 3, 7, 11, 15);
      // Diagonal rounds
      _quarterRound(work, 0, 5, 10, 15);
      _quarterRound(work, 1, 6, 11, 12);
      _quarterRound(work, 2, 7, 8, 13);
      _quarterRound(work, 3, 4, 9, 14);
    }

    final out = Uint8List(64);
    for (var i = 0; i < 16; i++) {
      final word = (work[i] + init[i]) & _m32;
      out[i * 4] = word & 0xFF;
      out[i * 4 + 1] = (word >> 8) & 0xFF;
      out[i * 4 + 2] = (word >> 16) & 0xFF;
      out[i * 4 + 3] = (word >> 24) & 0xFF;
    }
    return out;
  }

  static Uint8List _chacha20Xor(Uint8List key, int startCounter, Uint8List nonce, Uint8List data) {
    final out = Uint8List(data.length);
    var counter = startCounter;
    for (var off = 0; off < data.length; off += 64) {
      final block = chacha20Block(key, counter++, nonce);
      final end = math.min(64, data.length - off);
      for (var i = 0; i < end; i++) {
        out[off + i] = data[off + i] ^ block[i];
      }
    }
    return out;
  }

  static BigInt _leBigInt(Uint8List bytes, int start, int len) {
    var acc = BigInt.zero;
    for (var i = len - 1; i >= 0; i--) {
      acc = (acc << 8) | BigInt.from(bytes[start + i]);
    }
    return acc;
  }

  /// Computes RFC 8439 §2.5 Poly1305 16-byte authentication tag.
  static Uint8List poly1305Mac(Uint8List otk32, Uint8List msg) {
    final r = _leBigInt(otk32, 0, 16) & _rClamp;
    final s = _leBigInt(otk32, 16, 16);
    var acc = BigInt.zero;

    for (var off = 0; off < msg.length; off += 16) {
      final len = math.min(16, msg.length - off);
      var n = _leBigInt(msg, off, len);
      n |= BigInt.one << (8 * len);
      acc = ((acc + n) * r) % _polyP;
    }

    final tagInt = (acc + s) & _mask128;
    final tag = Uint8List(16);
    var cur = tagInt;
    for (var i = 0; i < 16; i++) {
      tag[i] = (cur & BigInt.from(0xFF)).toInt();
      cur = cur >> 8;
    }
    return tag;
  }

  static Uint8List _buildMacInput(Uint8List aad, Uint8List ciphertext) {
    final aadPad = (16 - (aad.length % 16)) % 16;
    final ctPad = (16 - (ciphertext.length % 16)) % 16;
    final b = BytesBuilder(copy: false)
      ..add(aad)
      ..add(Uint8List(aadPad))
      ..add(ciphertext)
      ..add(Uint8List(ctPad));
    void addLe64(int v) {
      var x = v;
      for (var i = 0; i < 8; i++) {
        b.addByte(x & 0xFF);
        x = x >> 8;
      }
    }
    addLe64(aad.length);
    addLe64(ciphertext.length);
    return b.toBytes();
  }

  /// Encrypts [plaintext] returning `ciphertext || 16-byte Poly1305 tag`.
  static Uint8List seal({
    required Uint8List key32,
    required Uint8List nonce12,
    required Uint8List plaintext,
    Uint8List? aad,
  }) {
    if (key32.length != 32) throw ArgumentError('Key must be 32 bytes');
    if (nonce12.length != 12) throw ArgumentError('Nonce must be 12 bytes');
    final actualAad = aad ?? Uint8List(0);
    final otkBlock = chacha20Block(key32, 0, nonce12);
    final otk = Uint8List.sublistView(otkBlock, 0, 32);
    final ct = _chacha20Xor(key32, 1, nonce12, plaintext);
    final tag = poly1305Mac(otk, _buildMacInput(actualAad, ct));
    final combined = Uint8List(ct.length + 16)
      ..setAll(0, ct)
      ..setAll(ct.length, tag);
    return combined;
  }

  /// Authenticates and decrypts `ciphertext || 16-byte tag`.
  /// Returns `null` if authentication fails (tampered/wrong key/wrong AAD).
  static Uint8List? open({
    required Uint8List key32,
    required Uint8List nonce12,
    required Uint8List combined,
    Uint8List? aad,
  }) {
    if (key32.length != 32 || nonce12.length != 12 || combined.length < 16) {
      return null;
    }
    final actualAad = aad ?? Uint8List(0);
    final ctLen = combined.length - 16;
    final ct = Uint8List.sublistView(combined, 0, ctLen);
    final receivedTag = Uint8List.sublistView(combined, ctLen);
    final otkBlock = chacha20Block(key32, 0, nonce12);
    final otk = Uint8List.sublistView(otkBlock, 0, 32);
    final expectedTag = poly1305Mac(otk, _buildMacInput(actualAad, ct));

    // Constant-time tag verification
    var diff = 0;
    for (var i = 0; i < 16; i++) {
      diff |= expectedTag[i] ^ receivedTag[i];
    }
    if (diff != 0) return null;
    return _chacha20Xor(key32, 1, nonce12, ct);
  }
}

// ============================================================================
// 4. High-Level DM E2EE Vault (Key Lifecycle, Peer Cache & Memoized Decrypt)
// ============================================================================

class DmE2eePeerKey {
  const DmE2eePeerKey({
    required this.userId,
    required this.publicKeyB64,
    required this.publicKeyBytes,
    required this.fingerprintHex,
    this.keyVersion = 1,
  });

  final String userId;
  final String publicKeyB64;
  final Uint8List publicKeyBytes;
  final String fingerprintHex;
  final int keyVersion;
}

class DmE2eeCipherEnvelope {
  const DmE2eeCipherEnvelope({
    required this.ciphertextB64,
    required this.nonceB64,
    required this.senderPublicKeyB64,
    this.algorithm = kDmE2eeAlgorithm,
    this.keyVersion = 1,
  });

  final String ciphertextB64;
  final String nonceB64;
  final String senderPublicKeyB64;
  final String algorithm;
  final int keyVersion;
}

/// Manages local device X25519 identity keys, peer public key resolution,
/// Safety Number generation, and zero-jank memoized message decryption.
class DmE2eeVault {
  DmE2eeVault._();

  static final DmE2eeVault instance = DmE2eeVault._();

  static final Uint8List _hkdfSalt = Uint8List.fromList(utf8.encode('dnk-radio-e2ee-v1'));

  final Map<String, Uint8List> _localScalars = <String, Uint8List>{};
  final Map<String, Uint8List> _localPubs = <String, Uint8List>{};
  final Set<String> _publishedUsers = <String>{};
  final Map<String, DmE2eePeerKey> _peerKeys = <String, DmE2eePeerKey>{};
  final Map<String, Uint8List> _sharedKeyCache = <String, Uint8List>{};
  final Map<String, String> _decryptedTextCache = <String, String>{};

  String _storageKey(String userId) => 'dnk_e2ee_scalar_v1_$userId';

  /// Loads or creates the caller's X25519 identity scalar locally (never leaves device!).
  Future<({Uint8List secret, Uint8List publicKey, String publicKeyB64})> ensureLocalIdentity({
    required String userId,
    required LocalStore store,
  }) async {
    final cachedSec = _localScalars[userId];
    final cachedPub = _localPubs[userId];
    if (cachedSec != null && cachedPub != null) {
      return (secret: cachedSec, publicKey: cachedPub, publicKeyB64: base64Encode(cachedPub));
    }

    Uint8List? loaded;
    final storedB64 = store.getString(_storageKey(userId));
    if (storedB64 != null && storedB64.isNotEmpty) {
      try {
        final decoded = base64Decode(storedB64);
        if (decoded.length == 32) loaded = Uint8List.fromList(decoded);
      } catch (_) {}
    }

    final secret = loaded ?? X25519.generateSecretScalar();
    if (loaded == null) {
      await store.setString(_storageKey(userId), base64Encode(secret));
    }
    final pub = X25519.publicKeyFromSecret(secret);
    _localScalars[userId] = secret;
    _localPubs[userId] = pub;
    return (secret: secret, publicKey: pub, publicKeyB64: base64Encode(pub));
  }

  /// Ensures local identity key exists and publishes the PUBLIC key to the backend once.
  Future<String?> publishPublicKeyIfNeeded({
    required String userId,
    required ApiClient api,
    required LocalStore store,
  }) async {
    if (userId.isEmpty) return null;
    final id = await ensureLocalIdentity(userId: userId, store: store);
    if (_publishedUsers.contains(userId)) return id.publicKeyB64;
    try {
      await api.registerE2eePublicKey(
        publicKey: id.publicKeyB64,
        algorithm: kDmE2eeAlgorithm,
      );
      _publishedUsers.add(userId);
    } catch (_) {
      // Offline or older backend: keep local identity ready and retry later.
    }
    return id.publicKeyB64;
  }

  /// Fetches (and caches) a peer's X25519 public key from the backend.
  Future<DmE2eePeerKey?> resolvePeerKey({
    required String peerUserId,
    required ApiClient api,
    bool forceRefresh = false,
  }) async {
    if (peerUserId.isEmpty) return null;
    if (!forceRefresh && _peerKeys.containsKey(peerUserId)) {
      return _peerKeys[peerUserId];
    }
    try {
      final raw = await api.getE2eePublicKey(peerUserId);
      if (raw == null) return null;
      final pubB64 = (raw['publicKey'] ?? '').toString().trim();
      if (pubB64.isEmpty) return null;
      final bytes = Uint8List.fromList(base64Decode(pubB64));
      if (bytes.length != 32 || X25519.isAllZero(bytes)) return null;
      final peer = DmE2eePeerKey(
        userId: peerUserId,
        publicKeyB64: pubB64,
        publicKeyBytes: bytes,
        fingerprintHex: (raw['keyFingerprint'] ?? '').toString(),
        keyVersion: (raw['keyVersion'] as num?)?.toInt() ?? 1,
      );
      _peerKeys[peerUserId] = peer;
      return peer;
    } catch (_) {
      return _peerKeys[peerUserId];
    }
  }

  DmE2eePeerKey? cachedPeerKey(String peerUserId) => _peerKeys[peerUserId];

  Uint8List? _deriveConversationKey({
    required Uint8List mySecret,
    required Uint8List peerPublic,
    required String conversationId,
  }) {
    final secretDigest = crypto.sha256.convert(mySecret).toString();
    final cacheId = '$secretDigest|${base64Encode(peerPublic)}|$conversationId';
    final cached = _sharedKeyCache[cacheId];
    if (cached != null) return cached;

    final shared = X25519.scalarMult(mySecret, peerPublic);
    if (X25519.isAllZero(shared)) return null;
    final key = hkdfSha256(
      ikm: shared,
      salt: _hkdfSalt,
      info: Uint8List.fromList(utf8.encode('dm-conv:$conversationId:msg')),
      length: 32,
    );
    _sharedKeyCache[cacheId] = key;
    return key;
  }

  /// Encrypts a plaintext DM message for [peerPublicKeyBytes] in [conversationId].
  DmE2eeCipherEnvelope? encryptText({
    required Uint8List mySecret,
    required Uint8List myPublicKey,
    required Uint8List peerPublicKey,
    required String conversationId,
    required String plaintext,
    int keyVersion = 1,
  }) {
    final convKey = _deriveConversationKey(
      mySecret: mySecret,
      peerPublic: peerPublicKey,
      conversationId: conversationId,
    );
    if (convKey == null) return null;

    final rng = math.Random.secure();
    final nonce = Uint8List(12);
    for (var i = 0; i < 12; i++) {
      nonce[i] = rng.nextInt(256);
    }
    final aad = Uint8List.fromList(utf8.encode('dnk-dm-v1:$conversationId'));
    final sealed = ChaCha20Poly1305.seal(
      key32: convKey,
      nonce12: nonce,
      plaintext: Uint8List.fromList(utf8.encode(plaintext)),
      aad: aad,
    );
    return DmE2eeCipherEnvelope(
      ciphertextB64: base64Encode(sealed),
      nonceB64: base64Encode(nonce),
      senderPublicKeyB64: base64Encode(myPublicKey),
      keyVersion: keyVersion,
    );
  }

  /// Decrypts an E2EE DM message (memoized by messageId + ciphertext for 0ms scroll!).
  String? decryptText({
    required String messageId,
    required Uint8List mySecret,
    required Uint8List counterpartPublicKey,
    required String conversationId,
    required String ciphertextB64,
    required String nonceB64,
  }) {
    final cacheKey = '$messageId:$nonceB64:${ciphertextB64.length}';
    final hit = _decryptedTextCache[cacheKey];
    if (hit != null) return hit;

    try {
      final convKey = _deriveConversationKey(
        mySecret: mySecret,
        peerPublic: counterpartPublicKey,
        conversationId: conversationId,
      );
      if (convKey == null) return null;
      final combined = Uint8List.fromList(base64Decode(ciphertextB64));
      final nonce = Uint8List.fromList(base64Decode(nonceB64));
      final aad = Uint8List.fromList(utf8.encode('dnk-dm-v1:$conversationId'));
      final plainBytes = ChaCha20Poly1305.open(
        key32: convKey,
        nonce12: nonce,
        combined: combined,
        aad: aad,
      );
      if (plainBytes == null) return null;
      final text = utf8.decode(plainBytes);
      if (_decryptedTextCache.length > 2000) _decryptedTextCache.clear();
      _decryptedTextCache[cacheKey] = text;
      return text;
    } catch (_) {
      return null;
    }
  }

  /// Computes a symmetric 60-digit Safety Number (`12 × 5 digits`) identical on
  /// both devices so users can verify zero Man-In-The-Middle interception.
  static String safetyNumber(Uint8List pubA, Uint8List pubB) {
    final aHex = base64Encode(pubA);
    final bHex = base64Encode(pubB);
    final first = aHex.compareTo(bHex) <= 0 ? pubA : pubB;
    final second = aHex.compareTo(bHex) <= 0 ? pubB : pubA;

    final h1 = crypto.sha256.convert([...utf8.encode('dnk-safety-v1'), ...first, ...second]).bytes;
    final h2 = crypto.sha256.convert([...h1, ...second, ...first]).bytes;
    final combined = [...h1, ...h2];

    final groups = <String>[];
    for (var i = 0; i < 12; i++) {
      final off = i * 5;
      final chunk = ((combined[off] << 24) |
              (combined[off + 1] << 16) |
              (combined[off + 2] << 8) |
              combined[off + 3]) &
          0x7FFFFFFF;
      final five = (chunk % 100000).toString().padLeft(5, '0');
      groups.add(five);
    }
    return groups.join(' ');
  }

  /// Clears in-memory session caches (used on logout or tests).
  void clearMemoryCache() {
    _localScalars.clear();
    _localPubs.clear();
    _publishedUsers.clear();
    _peerKeys.clear();
    _sharedKeyCache.clear();
    _decryptedTextCache.clear();
  }
}
