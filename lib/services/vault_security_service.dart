import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class VaultSecurityConfig {
  final bool isSecurityEnabled;
  final bool requireVaultEntryLock;
  final bool useBiometric;
  final int autoLockSeconds;
  final String? saltB64;
  final String? verifierB64;

  const VaultSecurityConfig({
    this.isSecurityEnabled = false,
    this.requireVaultEntryLock = false,
    this.useBiometric = true,
    this.autoLockSeconds = 60,
    this.saltB64,
    this.verifierB64,
  });

  bool get hasPassphraseConfigured =>
      (saltB64 ?? '').isNotEmpty && (verifierB64 ?? '').isNotEmpty;

  VaultSecurityConfig copyWith({
    bool? isSecurityEnabled,
    bool? requireVaultEntryLock,
    bool? useBiometric,
    int? autoLockSeconds,
    String? saltB64,
    String? verifierB64,
  }) {
    return VaultSecurityConfig(
      isSecurityEnabled: isSecurityEnabled ?? this.isSecurityEnabled,
      requireVaultEntryLock: requireVaultEntryLock ?? this.requireVaultEntryLock,
      useBiometric: useBiometric ?? this.useBiometric,
      autoLockSeconds: autoLockSeconds ?? this.autoLockSeconds,
      saltB64: saltB64 ?? this.saltB64,
      verifierB64: verifierB64 ?? this.verifierB64,
    );
  }

  Map<String, dynamic> toJson() => {
        'isSecurityEnabled': isSecurityEnabled,
        'requireVaultEntryLock': requireVaultEntryLock,
        'useBiometric': useBiometric,
        'autoLockSeconds': autoLockSeconds,
        'saltB64': saltB64,
        'verifierB64': verifierB64,
      };

  factory VaultSecurityConfig.fromJson(Map<String, dynamic> json) => VaultSecurityConfig(
        isSecurityEnabled: json['isSecurityEnabled'] == true,
        requireVaultEntryLock: json['requireVaultEntryLock'] == true,
        useBiometric: json['useBiometric'] != false,
        autoLockSeconds: (json['autoLockSeconds'] as num?)?.toInt() ?? 60,
        saltB64: json['saltB64']?.toString(),
        verifierB64: json['verifierB64']?.toString(),
      );
}

/// Handles Vault security settings, Biometric + Master PIN/Passphrase unlock,
/// auto-lock timers, and authenticated AES-256-CTR + HMAC-SHA256 encryption.
class VaultSecurityService extends ChangeNotifier {
  VaultSecurityService._internal();
  static final VaultSecurityService instance = VaultSecurityService._internal();

  static const String _prefConfigKey = 'vault_security_config_v1';
  static const String _prefBioKeyWrap = 'vault_bio_key_wrap_v1';
  static const String _encPrefix = 'ENC:v1:';
  static const int _pbkdf2Iterations = 10000;

  final LocalAuthentication _localAuth = LocalAuthentication();

  VaultSecurityConfig _config = const VaultSecurityConfig();
  VaultSecurityConfig get config => _config;

  Uint8List? _activeAesKey;
  Uint8List? _activeHmacKey;
  Timer? _autoLockTimer;
  bool _loaded = false;

  bool get isSecurityEnabled => _config.isSecurityEnabled;
  bool get hasPassphraseConfigured =>
      (_config.saltB64 ?? '').isNotEmpty && (_config.verifierB64 ?? '').isNotEmpty;
  bool get isUnlocked => !isSecurityEnabled || (_activeAesKey != null && _activeHmacKey != null);

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    await reloadConfig();
  }

  Future<void> reloadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefConfigKey);
      if (raw != null && raw.isNotEmpty) {
        _config = VaultSecurityConfig.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map),
        );
      } else {
        _config = const VaultSecurityConfig();
      }
      _loaded = true;
      notifyListeners();
    } catch (_) {
      _loaded = true;
    }
  }

  Future<void> saveConfig(VaultSecurityConfig next, {bool clearBioWrapIfDisabled = true}) async {
    _config = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefConfigKey, jsonEncode(next.toJson()));
    if (clearBioWrapIfDisabled && (!next.isSecurityEnabled || !next.useBiometric)) {
      await prefs.remove(_prefBioKeyWrap);
    }
    notifyListeners();
  }

  Future<bool> canUseBiometrics() async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      return supported || canCheck;
    } catch (_) {
      return false;
    }
  }

  /// Configures or updates the Master Passphrase/PIN and unlocks the session.
  Future<void> setupMasterPassphrase({
    required String passphrase,
    required bool requireVaultEntryLock,
    required bool useBiometric,
    required int autoLockSeconds,
  }) async {
    final salt = _randomBytes(16);
    final keys = _deriveKeys(passphrase, salt);
    final verifier = _computeVerifier(keys.hmacKey);

    _activeAesKey = keys.aesKey;
    _activeHmacKey = keys.hmacKey;

    final next = VaultSecurityConfig(
      isSecurityEnabled: true,
      requireVaultEntryLock: requireVaultEntryLock,
      useBiometric: useBiometric,
      autoLockSeconds: autoLockSeconds,
      saltB64: base64Encode(salt),
      verifierB64: base64Encode(verifier),
    );
    await saveConfig(next, clearBioWrapIfDisabled: true);
    if (useBiometric) {
      await _storeBiometricKeyWrap(keys.aesKey, keys.hmacKey);
    }
    _resetAutoLockTimer();
  }

  /// Verifies [passphrase] and unlocks the Vault session in memory.
  Future<bool> unlockWithPassphrase(String passphrase) async {
    await ensureLoaded();
    if (!hasPassphraseConfigured) return false;
    final salt = base64Decode(_config.saltB64!);
    final expectedVerifier = base64Decode(_config.verifierB64!);
    final keys = _deriveKeys(passphrase, salt);
    final actualVerifier = _computeVerifier(keys.hmacKey);

    if (!_constantTimeEquals(actualVerifier, expectedVerifier)) {
      return false;
    }
    _activeAesKey = keys.aesKey;
    _activeHmacKey = keys.hmacKey;
    if (_config.useBiometric) {
      await _storeBiometricKeyWrap(keys.aesKey, keys.hmacKey);
    }
    _resetAutoLockTimer();
    notifyListeners();
    return true;
  }

  /// Attempts biometric unlock using `local_auth` and device-stored key material.
  Future<bool> unlockWithBiometric() async {
    await ensureLoaded();
    if (!_config.useBiometric || !isSecurityEnabled) return false;
    final prefs = await SharedPreferences.getInstance();
    final wrapped = prefs.getString(_prefBioKeyWrap);
    if (wrapped == null || wrapped.isEmpty) return false;

    bool authenticated = false;
    try {
      authenticated = await _localAuth.authenticate(
        localizedReason: 'Authenticate to unlock Vault',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
        ),
      );
    } catch (_) {
      return false;
    }
    if (!authenticated) return false;

    try {
      final bytes = base64Decode(wrapped);
      if (bytes.length != 64) return false;
      _activeAesKey = Uint8List.fromList(bytes.sublist(0, 32));
      _activeHmacKey = Uint8List.fromList(bytes.sublist(32, 64));
      _resetAutoLockTimer();
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> hasSavedBiometricUnlock() async {
    if (!_config.useBiometric) return false;
    final prefs = await SharedPreferences.getInstance();
    final wrapped = prefs.getString(_prefBioKeyWrap);
    return wrapped != null && wrapped.isNotEmpty;
  }

  Future<void> _storeBiometricKeyWrap(Uint8List aesKey, Uint8List hmacKey) async {
    final prefs = await SharedPreferences.getInstance();
    final combined = Uint8List(64)
      ..setRange(0, 32, aesKey)
      ..setRange(32, 64, hmacKey);
    await prefs.setString(_prefBioKeyWrap, base64Encode(combined));
  }

  /// Disables Vault security (call only after verifying/unlocking if locked).
  Future<void> disableSecurity() async {
    _autoLockTimer?.cancel();
    _activeAesKey = null;
    _activeHmacKey = null;
    await saveConfig(
      _config.copyWith(
        isSecurityEnabled: false,
        requireVaultEntryLock: false,
      ),
    );
  }

  void lockNow() {
    _autoLockTimer?.cancel();
    if (!isSecurityEnabled) return;
    _activeAesKey = null;
    _activeHmacKey = null;
    notifyListeners();
  }

  void touchActivity() {
    if (!isSecurityEnabled || !isUnlocked) return;
    _resetAutoLockTimer();
  }

  void _resetAutoLockTimer() {
    _autoLockTimer?.cancel();
    if (!isSecurityEnabled || _config.autoLockSeconds <= 0) return;
    _autoLockTimer = Timer(Duration(seconds: _config.autoLockSeconds), lockNow);
  }

  static bool isEncryptedString(String value) => value.startsWith(_encPrefix);

  String encryptString(String plaintext) {
    final aesKey = _activeAesKey;
    final hmacKey = _activeHmacKey;
    if (aesKey == null || hmacKey == null) {
      throw StateError('Vault must be unlocked before encrypting.');
    }
    final iv = _randomBytes(16);
    final plainBytes = Uint8List.fromList(utf8.encode(plaintext));
    final cipherBytes = _aes256Ctr(plainBytes, aesKey, iv);
    final macInput = Uint8List(iv.length + cipherBytes.length)
      ..setRange(0, iv.length, iv)
      ..setRange(iv.length, iv.length + cipherBytes.length, cipherBytes);
    final mac = Uint8List.fromList(Hmac(sha256, hmacKey).convert(macInput).bytes);
    return '$_encPrefix${base64Encode(iv)}:${base64Encode(mac)}:${base64Encode(cipherBytes)}';
  }

  String? tryDecryptString(String payload) {
    if (!isEncryptedString(payload)) return payload;
    final aesKey = _activeAesKey;
    final hmacKey = _activeHmacKey;
    if (aesKey == null || hmacKey == null) return null;

    try {
      final rest = payload.substring(_encPrefix.length);
      final parts = rest.split(':');
      if (parts.length != 3) return null;
      final iv = base64Decode(parts[0]);
      final mac = base64Decode(parts[1]);
      final cipherBytes = base64Decode(parts[2]);
      if (iv.length != 16) return null;

      final macInput = Uint8List(iv.length + cipherBytes.length)
        ..setRange(0, iv.length, iv)
        ..setRange(iv.length, iv.length + cipherBytes.length, cipherBytes);
      final expectedMac = Uint8List.fromList(Hmac(sha256, hmacKey).convert(macInput).bytes);
      if (!_constantTimeEquals(mac, expectedMac)) return null;

      final plainBytes = _aes256Ctr(cipherBytes, aesKey, iv);
      return utf8.decode(plainBytes);
    } catch (_) {
      return null;
    }
  }

  /// For testing and clean resets.
  @visibleForTesting
  void resetSessionForTest() {
    _autoLockTimer?.cancel();
    _activeAesKey = null;
    _activeHmacKey = null;
    _config = const VaultSecurityConfig();
    _loaded = false;
  }

  static Uint8List _randomBytes(int length) {
    final rng = Random.secure();
    return Uint8List.fromList(List<int>.generate(length, (_) => rng.nextInt(256)));
  }

  static Uint8List _computeVerifier(Uint8List hmacKey) {
    final digest = Hmac(sha256, hmacKey).convert(utf8.encode('VAULT_VERIFIER_V1')).bytes;
    return Uint8List.fromList(digest);
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static ({Uint8List aesKey, Uint8List hmacKey}) _deriveKeys(
    String passphrase,
    List<int> salt,
  ) {
    final derived = _pbkdf2HmacSha256(
      utf8.encode(passphrase),
      salt,
      _pbkdf2Iterations,
      64,
    );
    return (
      aesKey: Uint8List.fromList(derived.sublist(0, 32)),
      hmacKey: Uint8List.fromList(derived.sublist(32, 64)),
    );
  }

  static Uint8List _pbkdf2HmacSha256(
    List<int> password,
    List<int> salt,
    int iterations,
    int keyLength,
  ) {
    final hmac = Hmac(sha256, password);
    const hashLen = 32;
    final numBlocks = (keyLength + hashLen - 1) ~/ hashLen;
    final out = Uint8List(numBlocks * hashLen);

    for (var block = 1; block <= numBlocks; block++) {
      final init = Uint8List(salt.length + 4)
        ..setRange(0, salt.length, salt)
        ..[salt.length] = (block >> 24) & 0xff
        ..[salt.length + 1] = (block >> 16) & 0xff
        ..[salt.length + 2] = (block >> 8) & 0xff
        ..[salt.length + 3] = block & 0xff;

      var u = Uint8List.fromList(hmac.convert(init).bytes);
      final t = Uint8List.fromList(u);
      for (var i = 1; i < iterations; i++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (var j = 0; j < hashLen; j++) {
          t[j] ^= u[j];
        }
      }
      out.setRange((block - 1) * hashLen, block * hashLen, t);
    }
    return Uint8List.fromList(out.sublist(0, keyLength));
  }

  // Standard FIPS-197 AES-256 CTR mode
  static Uint8List _aes256Ctr(Uint8List input, Uint8List key, Uint8List iv) {
    final roundKeys = _expandAes256Key(key);
    final counter = Uint8List.fromList(iv);
    final output = Uint8List(input.length);
    final keystream = Uint8List(16);

    for (var offset = 0; offset < input.length; offset += 16) {
      _aesEncryptBlock(counter, roundKeys, keystream);
      final blockLen = min(16, input.length - offset);
      for (var i = 0; i < blockLen; i++) {
        output[offset + i] = input[offset + i] ^ keystream[i];
      }
      // Increment 128-bit big-endian counter
      for (var i = 15; i >= 0; i--) {
        counter[i] = (counter[i] + 1) & 0xff;
        if (counter[i] != 0) break;
      }
    }
    return output;
  }

  static const List<int> _sbox = [
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
  ];

  static const List<int> _rcon = [0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40];

  static Uint8List _expandAes256Key(Uint8List key) {
    final w = Uint8List(240); // 60 words * 4 bytes (14 rounds + 1)
    w.setRange(0, 32, key);
    var bytesGen = 32;
    var rconIdx = 0;
    final temp = Uint8List(4);

    while (bytesGen < 240) {
      temp.setRange(0, 4, w.sublist(bytesGen - 4, bytesGen));
      if (bytesGen % 32 == 0) {
        final t0 = temp[0];
        temp[0] = _sbox[temp[1]] ^ _rcon[rconIdx++];
        temp[1] = _sbox[temp[2]];
        temp[2] = _sbox[temp[3]];
        temp[3] = _sbox[t0];
      } else if (bytesGen % 32 == 16) {
        for (var i = 0; i < 4; i++) {
          temp[i] = _sbox[temp[i]];
        }
      }
      for (var i = 0; i < 4; i++) {
        w[bytesGen + i] = w[bytesGen - 32 + i] ^ temp[i];
      }
      bytesGen += 4;
    }
    return w;
  }

  static int _xtime(int x) => ((x << 1) ^ (((x >> 7) & 1) * 0x1b)) & 0xff;

  static void _aesEncryptBlock(Uint8List input, Uint8List roundKeys, Uint8List output) {
    final s = Uint8List.fromList(input);
    for (var i = 0; i < 16; i++) {
      s[i] ^= roundKeys[i];
    }

    for (var round = 1; round <= 14; round++) {
      // SubBytes
      for (var i = 0; i < 16; i++) {
        s[i] = _sbox[s[i]];
      }
      // ShiftRows
      var t = s[1];
      s[1] = s[5];
      s[5] = s[9];
      s[9] = s[13];
      s[13] = t;

      t = s[2];
      s[2] = s[10];
      s[10] = t;
      t = s[6];
      s[6] = s[14];
      s[14] = t;

      t = s[15];
      s[15] = s[11];
      s[11] = s[7];
      s[7] = s[3];
      s[3] = t;

      // MixColumns (skip in final round)
      if (round < 14) {
        for (var c = 0; c < 4; c++) {
          final i = c * 4;
          final a0 = s[i];
          final a1 = s[i + 1];
          final a2 = s[i + 2];
          final a3 = s[i + 3];
          final xorAll = a0 ^ a1 ^ a2 ^ a3;
          s[i] ^= xorAll ^ _xtime(a0 ^ a1);
          s[i + 1] ^= xorAll ^ _xtime(a1 ^ a2);
          s[i + 2] ^= xorAll ^ _xtime(a2 ^ a3);
          s[i + 3] ^= xorAll ^ _xtime(a3 ^ a0);
        }
      }

      // AddRoundKey
      final rkOffset = round * 16;
      for (var i = 0; i < 16; i++) {
        s[i] ^= roundKeys[rkOffset + i];
      }
    }
    output.setRange(0, 16, s);
  }
}
