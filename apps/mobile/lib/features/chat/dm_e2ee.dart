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
  final Map<String, ({Uint8List cur, List<Uint8List> prev})> _keyrings =
      <String, ({Uint8List cur, List<Uint8List> prev})>{};
  final Set<String> _needsRestoreUsers = <String>{};
  final Set<String> _publishedUsers = <String>{};
  final Map<String, DmE2eePeerKey> _peerKeys = <String, DmE2eePeerKey>{};
  final Map<String, Uint8List> _sharedKeyCache = <String, Uint8List>{};
  final Map<String, String> _decryptedTextCache = <String, String>{};
  final Map<String, Future<void>> _syncInFlight = <String, Future<void>>{};

  static const int _maxPrevKeys = 8;
  static const int _backupIterations = 60000;

  String _storageKey(String userId) => 'dnk_e2ee_scalar_v1_$userId';
  String _storageKeyV2(String userId) => 'dnk_e2ee_keyring_v2_$userId';

  bool needsRestore(String userId) => _needsRestoreUsers.contains(userId);

  List<Uint8List> allSecrets(String userId) {
    final ring = _keyrings[userId];
    if (ring != null) {
      return <Uint8List>[ring.cur, ...ring.prev];
    }
    final sec = _localScalars[userId];
    return sec == null ? const <Uint8List>[] : <Uint8List>[sec];
  }

  static bool _bytesEqual(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static List<Uint8List> _dedupPrev(Uint8List cur, Iterable<Uint8List> candidates) {
    final out = <Uint8List>[];
    for (final c in candidates) {
      if (c.length != 32 || X25519.isAllZero(c)) continue;
      if (_bytesEqual(c, cur)) continue;
      if (out.any((e) => _bytesEqual(e, c))) continue;
      out.add(Uint8List.fromList(c));
      if (out.length >= _maxPrevKeys) break;
    }
    return out;
  }

  ({Uint8List cur, List<Uint8List> prev})? _readLocalKeyring(
    String userId,
    LocalStore store,
  ) {
    final mem = _keyrings[userId];
    if (mem != null) return mem;

    final rawV2 = store.getString(_storageKeyV2(userId));
    if (rawV2 != null && rawV2.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawV2);
        if (decoded is Map) {
          final curRaw = decoded['cur'];
          if (curRaw is String && curRaw.isNotEmpty) {
            final curBytes = Uint8List.fromList(base64Decode(curRaw));
            if (curBytes.length == 32 && !X25519.isAllZero(curBytes)) {
              final prevRaw = decoded['prev'];
              final prevList = <Uint8List>[];
              if (prevRaw is List) {
                for (final item in prevRaw) {
                  if (item is String && item.isNotEmpty) {
                    try {
                      final b = Uint8List.fromList(base64Decode(item));
                      if (b.length == 32) prevList.add(b);
                    } catch (_) {}
                  }
                }
              }
              final ring = (
                cur: curBytes,
                prev: _dedupPrev(curBytes, prevList),
              );
              _keyrings[userId] = ring;
              _localScalars[userId] = ring.cur;
              _localPubs[userId] = X25519.publicKeyFromSecret(ring.cur);
              return ring;
            }
          }
        }
      } catch (_) {}
    }

    final storedB64 = store.getString(_storageKey(userId));
    if (storedB64 != null && storedB64.isNotEmpty) {
      try {
        final decoded = base64Decode(storedB64);
        if (decoded.length == 32) {
          final cur = Uint8List.fromList(decoded);
          final ring = (cur: cur, prev: <Uint8List>[]);
          _keyrings[userId] = ring;
          _localScalars[userId] = cur;
          _localPubs[userId] = X25519.publicKeyFromSecret(cur);
          return ring;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<void> _saveLocalKeyring(
    String userId,
    Uint8List cur,
    List<Uint8List> prev,
    LocalStore store,
  ) async {
    final cleanPrev = _dedupPrev(cur, prev);
    final ring = (cur: Uint8List.fromList(cur), prev: cleanPrev);
    final pub = X25519.publicKeyFromSecret(ring.cur);
    _keyrings[userId] = ring;
    _localScalars[userId] = ring.cur;
    _localPubs[userId] = pub;
    final payload = jsonEncode(<String, dynamic>{
      'v': 2,
      'cur': base64Encode(ring.cur),
      'prev': cleanPrev.map(base64Encode).toList(growable: false),
    });
    try {
      await store.setString(_storageKeyV2(userId), payload);
      await store.setString(_storageKey(userId), base64Encode(ring.cur));
    } catch (_) {
      // Best-effort persistence on restricted browser storage.
    }
  }

  /// Loads or creates the caller's X25519 identity scalar locally (never leaves device!).
  Future<({Uint8List secret, Uint8List publicKey, String publicKeyB64})> ensureLocalIdentity({
    required String userId,
    required LocalStore store,
  }) async {
    final existing = _readLocalKeyring(userId, store);
    if (existing != null) {
      // Ensure v2 format is persisted if migrated from v1.
      if ((store.getString(_storageKeyV2(userId)) ?? '').isEmpty) {
        await _saveLocalKeyring(userId, existing.cur, existing.prev, store);
      }
      final pub = _localPubs[userId]!;
      return (secret: existing.cur, publicKey: pub, publicKeyB64: base64Encode(pub));
    }

    final secret = X25519.generateSecretScalar();
    await _saveLocalKeyring(userId, secret, const <Uint8List>[], store);
    final pub = _localPubs[userId]!;
    return (secret: secret, publicKey: pub, publicKeyB64: base64Encode(pub));
  }

  /// Async PBKDF2-HMAC-SHA256 yielding periodically so Web main thread stays responsive.
  static Future<Uint8List> _pbkdf2Sha256({
    required String password,
    required Uint8List salt,
    int iterations = _backupIterations,
    int length = 32,
  }) async {
    final pwBytes = utf8.encode(password);
    final hmac = crypto.Hmac(crypto.sha256, pwBytes);
    final blocks = (length / 32).ceil();
    final out = BytesBuilder(copy: false);

    for (var blockIndex = 1; blockIndex <= blocks; blockIndex++) {
      final saltBlock = Uint8List(salt.length + 4)
        ..setAll(0, salt)
        ..[salt.length] = (blockIndex >> 24) & 0xFF
        ..[salt.length + 1] = (blockIndex >> 16) & 0xFF
        ..[salt.length + 2] = (blockIndex >> 8) & 0xFF
        ..[salt.length + 3] = blockIndex & 0xFF;

      var u = Uint8List.fromList(hmac.convert(saltBlock).bytes);
      final t = Uint8List.fromList(u);

      for (var iter = 2; iter <= iterations; iter++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (var j = 0; j < 32; j++) {
          t[j] ^= u[j];
        }
        if (iter % 2000 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      out.add(t);
    }
    return Uint8List.sublistView(out.toBytes(), 0, length);
  }

  static Future<String> _sealBackup({
    required String userId,
    required String password,
    required Uint8List cur,
    required List<Uint8List> prev,
  }) async {
    final rng = math.Random.secure();
    final salt = Uint8List(16);
    for (var i = 0; i < salt.length; i++) {
      salt[i] = rng.nextInt(256);
    }
    final nonce = Uint8List(12);
    for (var i = 0; i < nonce.length; i++) {
      nonce[i] = rng.nextInt(256);
    }
    final key32 = await _pbkdf2Sha256(
      password: password,
      salt: salt,
      iterations: _backupIterations,
      length: 32,
    );
    final plainJson = jsonEncode(<String, dynamic>{
      'v': 2,
      'cur': base64Encode(cur),
      'prev': prev.map(base64Encode).toList(growable: false),
    });
    final aad = Uint8List.fromList(utf8.encode('dnk-e2ee-backup-v1:$userId'));
    final sealed = ChaCha20Poly1305.seal(
      key32: key32,
      nonce12: nonce,
      plaintext: Uint8List.fromList(utf8.encode(plainJson)),
      aad: aad,
    );
    return jsonEncode(<String, dynamic>{
      'v': 1,
      'kdf': 'pbkdf2-sha256',
      'it': _backupIterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'ct': base64Encode(sealed),
    });
  }

  static Future<({Uint8List cur, List<Uint8List> prev})?> _openBackup({
    required String userId,
    required String password,
    required String rawBackup,
  }) async {
    try {
      final decoded = jsonDecode(rawBackup);
      if (decoded is! Map) return null;
      if (decoded['kdf'] != 'pbkdf2-sha256') return null;
      final it = (decoded['it'] as num?)?.toInt() ?? 0;
      if (it < 1000 || it > 500000) return null;
      final salt = Uint8List.fromList(base64Decode('${decoded['salt'] ?? ''}'));
      final nonce = Uint8List.fromList(base64Decode('${decoded['nonce'] ?? ''}'));
      final ct = Uint8List.fromList(base64Decode('${decoded['ct'] ?? ''}'));
      if (salt.length < 8 || nonce.length != 12 || ct.length < 16) return null;

      final key32 = await _pbkdf2Sha256(
        password: password,
        salt: salt,
        iterations: it,
        length: 32,
      );
      final aad = Uint8List.fromList(utf8.encode('dnk-e2ee-backup-v1:$userId'));
      final plainBytes = ChaCha20Poly1305.open(
        key32: key32,
        nonce12: nonce,
        combined: ct,
        aad: aad,
      );
      if (plainBytes == null) return null;

      final inner = jsonDecode(utf8.decode(plainBytes));
      if (inner is! Map) return null;
      final curBytes = Uint8List.fromList(base64Decode('${inner['cur'] ?? ''}'));
      if (curBytes.length != 32 || X25519.isAllZero(curBytes)) return null;
      final prevList = <Uint8List>[];
      final rawPrev = inner['prev'];
      if (rawPrev is List) {
        for (final item in rawPrev) {
          if (item is String && item.isNotEmpty) {
            try {
              final b = Uint8List.fromList(base64Decode(item));
              if (b.length == 32) prevList.add(b);
            } catch (_) {}
          }
        }
      }
      return (cur: curBytes, prev: _dedupPrev(curBytes, prevList));
    } catch (_) {
      return null;
    }
  }

  /// Restores & merges encrypted keyring backup using the user's password on
  /// login/register/password-change, uploads updates if needed, and publishes `cur`.
  Future<void> waitForSync(String userId) =>
      _syncInFlight[userId] ?? Future<void>.value();

  Future<void> syncBackupWithPassword({
    required String userId,
    required String password,
    required ApiClient api,
    required LocalStore store,
  }) {
    if (userId.isEmpty || password.isEmpty) return Future<void>.value();
    final run = _doSyncBackupWithPassword(
      userId: userId,
      password: password,
      api: api,
      store: store,
    ).whenComplete(() {
      _syncInFlight.remove(userId);
    });
    _syncInFlight[userId] = run;
    return run;
  }

  Future<void> _doSyncBackupWithPassword({
    required String userId,
    required String password,
    required ApiClient api,
    required LocalStore store,
  }) async {
    final local = _readLocalKeyring(userId, store);

    String? remoteRaw;
    try {
      remoteRaw = await api.getE2eeBackup();
    } catch (_) {
      remoteRaw = null;
    }

    ({Uint8List cur, List<Uint8List> prev})? remoteRing;
    if (remoteRaw != null && remoteRaw.isNotEmpty) {
      remoteRing = await _openBackup(
        userId: userId,
        password: password,
        rawBackup: remoteRaw,
      );
    }

    Uint8List finalCur;
    List<Uint8List> finalPrev;
    bool shouldUpload = false;

    if (remoteRing != null) {
      finalCur = remoteRing.cur;
      final candidates = <Uint8List>[
        ...remoteRing.prev,
        if (local != null) local.cur,
        if (local != null) ...local.prev,
      ];
      finalPrev = _dedupPrev(finalCur, candidates);
      await _saveLocalKeyring(userId, finalCur, finalPrev, store);
      _needsRestoreUsers.remove(userId);

      // Re-upload if local contributed extra prior keys not yet in remote prev.
      if (finalPrev.length > remoteRing.prev.length ||
          (local != null &&
              !_bytesEqual(local.cur, remoteRing.cur) &&
              !remoteRing.prev.any((p) => _bytesEqual(p, local.cur)))) {
        shouldUpload = true;
      }
    } else {
      final id = await ensureLocalIdentity(userId: userId, store: store);
      final ring = _keyrings[userId] ?? (cur: id.secret, prev: const <Uint8List>[]);
      finalCur = ring.cur;
      finalPrev = ring.prev;
      _needsRestoreUsers.remove(userId);
      shouldUpload = true;
    }

    if (shouldUpload) {
      try {
        final sealed = await _sealBackup(
          userId: userId,
          password: password,
          cur: finalCur,
          prev: finalPrev,
        );
        await api.putE2eeBackup(sealed);
      } catch (_) {
        // Offline / rate-limit: local keyring still works and retries next login.
      }
    }

    _publishedUsers.remove(userId);
    final pubB64 = base64Encode(X25519.publicKeyFromSecret(finalCur));
    try {
      await api.registerE2eePublicKey(
        publicKey: pubB64,
        algorithm: kDmE2eeAlgorithm,
      );
      _publishedUsers.add(userId);
    } catch (_) {}
  }

  /// Checks whether local keyring matches server public key; ONLY generates &
  /// publishes a fresh key when the user has never registered any key on server.
  Future<String?> publishPublicKeyIfNeeded({
    required String userId,
    required ApiClient api,
    required LocalStore store,
  }) async {
    if (userId.isEmpty) return null;
    await waitForSync(userId);
    final local = _readLocalKeyring(userId, store);
    if (_publishedUsers.contains(userId) && local != null) {
      return base64Encode(X25519.publicKeyFromSecret(local.cur));
    }

    try {
      final serverKey = await api.getE2eePublicKey(userId);
      final serverPub = (serverKey?['publicKey'] ?? '').toString().trim();
      if (serverPub.isNotEmpty) {
        if (local == null) {
          _needsRestoreUsers.add(userId);
          return null;
        }
        final localPubB64 = base64Encode(X25519.publicKeyFromSecret(local.cur));
        if (localPubB64 != serverPub) {
          _needsRestoreUsers.add(userId);
          return null;
        }
        _needsRestoreUsers.remove(userId);
        _publishedUsers.add(userId);
        return localPubB64;
      }
    } catch (_) {
      // Server check failed (offline): fall back to local key if present without clobbering.
      if (local != null) {
        return base64Encode(X25519.publicKeyFromSecret(local.cur));
      }
      return null;
    }

    // Server has no public key yet -> safe to ensure & publish local identity.
    final id = await ensureLocalIdentity(userId: userId, store: store);
    _needsRestoreUsers.remove(userId);
    try {
      await api.registerE2eePublicKey(
        publicKey: id.publicKeyB64,
        algorithm: kDmE2eeAlgorithm,
      );
      _publishedUsers.add(userId);
    } catch (_) {
      // Offline or older backend: retry later.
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
    _keyrings.clear();
    _needsRestoreUsers.clear();
    _publishedUsers.clear();
    _peerKeys.clear();
    _sharedKeyCache.clear();
    _decryptedTextCache.clear();
  }
}
