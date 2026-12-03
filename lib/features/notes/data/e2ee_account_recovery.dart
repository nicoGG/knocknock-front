import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:nocknock/features/notes/data/e2ee_crypto.dart';
import 'package:uuid/uuid.dart';

abstract interface class E2eeAccountRecoveryIdentityStore {
  /// Returns an account-scoped identity, or null when cloud authorization is
  /// unavailable. The private key never passes through the NockNock backend.
  Future<E2eeDeviceIdentity?> loadOrCreateIdentity(String userId);
}

class GoogleDriveAppDataFile {
  const GoogleDriveAppDataFile({required this.id, required this.createdAt});

  final String id;
  final DateTime createdAt;
}

abstract interface class GoogleDriveAppDataClient {
  Future<List<GoogleDriveAppDataFile>> listFiles(String name);

  Future<String> readFile(String id);

  Future<void> createFile({required String name, required String contents});
  Future<void> replaceFile(String id, String contents);
}

typedef GoogleAuthorizationHeadersProvider =
    Future<Map<String, String>?> Function();

class DioGoogleDriveAppDataClient implements GoogleDriveAppDataClient {
  DioGoogleDriveAppDataClient({
    required this.authorizationHeadersProvider,
    Dio? dio,
  }) : _dio = dio ?? Dio();

  static const _filesUrl = 'https://www.googleapis.com/drive/v3/files';
  static const _uploadUrl = 'https://www.googleapis.com/upload/drive/v3/files';

  final GoogleAuthorizationHeadersProvider authorizationHeadersProvider;
  final Dio _dio;

  @override
  Future<List<GoogleDriveAppDataFile>> listFiles(String name) async {
    final headers = await _requireHeaders();
    final escapedName = name.replaceAll("'", r"\'");
    final response = await _dio.get<Map<String, dynamic>>(
      _filesUrl,
      queryParameters: {
        'spaces': 'appDataFolder',
        'q': "name = '$escapedName' and trashed = false",
        'fields': 'files(id,createdTime)',
        'orderBy': 'createdTime asc',
        'pageSize': 100,
      },
      options: Options(headers: headers),
    );
    final files = response.data?['files'];
    if (files is! List) return const [];
    final result = <GoogleDriveAppDataFile>[];
    for (final value in files) {
      if (value is! Map) continue;
      final item = Map<String, dynamic>.from(value);
      final id = item['id'];
      final createdAt = DateTime.tryParse(item['createdTime'] as String? ?? '');
      if (id is String && id.isNotEmpty && createdAt != null) {
        result.add(GoogleDriveAppDataFile(id: id, createdAt: createdAt));
      }
    }
    result.sort((left, right) => left.createdAt.compareTo(right.createdAt));
    return result;
  }

  @override
  Future<String> readFile(String id) async {
    final headers = await _requireHeaders();
    final response = await _dio.get<String>(
      '$_filesUrl/${Uri.encodeComponent(id)}',
      queryParameters: const {'alt': 'media'},
      options: Options(headers: headers, responseType: ResponseType.plain),
    );
    return response.data ?? '';
  }

  @override
  Future<void> createFile({
    required String name,
    required String contents,
  }) async {
    final headers = await _requireHeaders();
    final boundary = const Uuid().v4();
    final metadata = jsonEncode({
      'name': name,
      'parents': ['appDataFolder'],
      'mimeType': 'application/json',
    });
    await _dio.post<void>(
      _uploadUrl,
      data: utf8.encode(
        '--$boundary\r\nContent-Type: application/json\r\n\r\n$metadata\r\n--$boundary\r\nContent-Type: application/json\r\n\r\n$contents\r\n--$boundary--\r\n',
      ),
      queryParameters: const {'uploadType': 'multipart'},
      options: Options(
        headers: headers,
        contentType: 'multipart/related; boundary=$boundary',
      ),
    );
  }

  @override
  Future<void> replaceFile(String id, String contents) async {
    final headers = await _requireHeaders();
    await _dio.patch<void>(
      '$_uploadUrl/${Uri.encodeComponent(id)}',
      data: utf8.encode(contents),
      queryParameters: const {'uploadType': 'media'},
      options: Options(
        headers: headers,
        contentType: 'application/json; charset=utf-8',
      ),
    );
  }

  Future<Map<String, String>> _requireHeaders() async {
    final headers = await authorizationHeadersProvider();
    if (headers == null || headers['Authorization']?.isNotEmpty != true) {
      throw const GoogleDriveAuthorizationUnavailable();
    }
    return headers;
  }
}

class GoogleDriveAuthorizationUnavailable implements Exception {
  const GoogleDriveAuthorizationUnavailable();
}

class GoogleDriveE2eeAccountRecoveryIdentityStore
    implements E2eeAccountRecoveryIdentityStore {
  GoogleDriveE2eeAccountRecoveryIdentityStore({
    required this.client,
    required this.recoveryCode,
    SecureKeyValueStore? storage,
    E2eeKeyStore? devices,
    X25519? x25519,
    Sha256? sha256,
  }) : _storage = storage ?? FlutterSecureKeyValueStore(),
       _devices = devices ?? E2eeKeyStore(),
       _x25519 = x25519 ?? X25519(),
       _sha256 = sha256 ?? Sha256();

  static const fileName = 'nocknock-e2ee-account-recovery-v1.json';

  static const encryptedFileName = 'nocknock-e2ee-account-recovery-v2.json';
  final Future<String?> Function(String uid, String? suggested) recoveryCode;
  final SecureKeyValueStore _storage;
  final E2eeKeyStore _devices;
  final _cipher = AesGcm.with256bits();
  final _requests = <String, Future<E2eeDeviceIdentity?>>{};
  final GoogleDriveAppDataClient client;
  final X25519 _x25519;
  final Sha256 _sha256;

  @override
  Future<E2eeDeviceIdentity?> loadOrCreateIdentity(String userId) =>
      _request(userId, false);

  Future<E2eeDeviceIdentity?> restore(String userId) => _request(userId, true);

  Future<E2eeDeviceIdentity?> _request(String uid, bool restoreOnly) {
    final slot = '$uid/$restoreOnly';
    return _requests.putIfAbsent(
      slot,
      () => _load(uid, restoreOnly).whenComplete(() {
        _requests.remove(slot);
      }),
    );
  }

  Future<E2eeDeviceIdentity?> _load(String uid, bool restoreOnly) async {
    final binding = await _userBinding(uid);
    final storageKey = 'recovery.code.v2.$binding';
    final files = await client.listFiles(encryptedFileName);
    final legacy = await client.listFiles(fileName);
    if (restoreOnly && files.isEmpty && legacy.isEmpty) {
      throw const EncryptionRecoveryUnavailable();
    }
    String? code = await _storage.read(storageKey);
    final suggested = files.isEmpty
        ? encodeBase64Url(await (await _cipher.newSecretKey()).extractBytes())
        : null;
    code ??= await recoveryCode(uid, suggested);
    if (code == null) return null;
    final key = SecretKey(decodeBase64Url(code));

    if (files.isEmpty) {
      E2eeDeviceIdentity? identity;
      for (final file in legacy) {
        identity = await _legacyIdentity(file.id, binding);
        if (identity != null) break;
      }
      if (legacy.isNotEmpty && identity == null) {
        throw const FormatException('Respaldo incompatible.');
      }
      identity ??= await _devices.loadOrCreateIdentity(uid);
      final encrypted = await _seal(identity, binding, key);
      await client.createFile(name: encryptedFileName, contents: encrypted);
    }
    // Read the canonical copy back from Drive before retiring any legacy copy.
    final canonical = files.isEmpty
        ? await client.listFiles(encryptedFileName)
        : files;
    if (canonical.isEmpty) {
      throw const FormatException('No se pudo verificar el respaldo.');
    }
    final encoded = await client.readFile(canonical.first.id);
    final opened = await _open(encoded, binding, key);
    await _storage.write(storageKey, code);
    for (final file in legacy) {
      final old = await _legacyIdentity(file.id, binding);
      if (old == null) continue;
      final replacement = await _seal(old, binding, key);
      final verified = await _open(replacement, binding, key);
      if (verified.deviceId != old.deviceId) throw const FormatException();
      await client.replaceFile(file.id, replacement);
    }
    return opened;
  }

  Future<E2eeDeviceIdentity?> _legacyIdentity(
    String fileId,
    String binding,
  ) async {
    final contents = await client.readFile(fileId);
    try {
      return await _decodeIdentity(contents, binding);
    } on FormatException {
      return null;
    }
  }

  Future<String> _seal(
    E2eeDeviceIdentity identity,
    String binding,
    SecretKey key,
  ) async {
    final plain = await _encodeIdentity(identity, binding);
    final box = await _cipher.encrypt(
      utf8.encode(plain),
      secretKey: key,
      aad: utf8.encode(binding),
    );
    return jsonEncode({
      'version': 2,
      'box': encodeBase64Url(box.concatenation()),
    });
  }

  Future<E2eeDeviceIdentity> _open(
    String encoded,
    String binding,
    SecretKey key,
  ) async {
    final data = jsonDecode(encoded);
    if (data is! Map || data['version'] != 2 || data['box'] is! String) {
      throw const FormatException();
    }
    final box = SecretBox.fromConcatenation(
      decodeBase64Url(data['box'] as String),
      nonceLength: _cipher.nonceLength,
      macLength: _cipher.macAlgorithm.macLength,
    );
    final plain = await _cipher.decrypt(
      box,
      secretKey: key,
      aad: utf8.encode(binding),
    );
    return await _decodeIdentity(utf8.decode(plain), binding) ??
        (throw const FormatException());
  }

  Future<String> _encodeIdentity(
    E2eeDeviceIdentity identity,
    String userBinding,
  ) async {
    final privateKey = await identity.keyPair.extractPrivateKeyBytes();
    final publicKey = await identity.keyPair.extractPublicKey();
    return jsonEncode({
      'version': 1,
      'userBinding': userBinding,
      'deviceId': identity.deviceId,
      'privateKey': encodeBase64Url(privateKey),
      'publicKey': encodeBase64Url(publicKey.bytes),
    });
  }

  Future<E2eeDeviceIdentity?> _decodeIdentity(
    String contents,
    String expectedUserBinding,
  ) async {
    final value = jsonDecode(contents);
    if (value is! Map) return null;
    final json = Map<String, dynamic>.from(value);
    if (json['version'] != 1 ||
        json['userBinding'] != expectedUserBinding ||
        json['deviceId'] is! String ||
        json['privateKey'] is! String ||
        json['publicKey'] is! String) {
      return null;
    }
    final deviceId = json['deviceId'] as String;
    final privateKey = decodeBase64Url(json['privateKey'] as String);
    final publicKey = decodeBase64Url(json['publicKey'] as String);
    if (deviceId.length < 8 ||
        deviceId.length > 128 ||
        privateKey.length != 32 ||
        publicKey.length != 32) {
      return null;
    }
    final derived = await _x25519.newKeyPairFromSeed(privateKey);
    final derivedPublicKey = await derived.extractPublicKey();
    if (!_sameBytes(publicKey, derivedPublicKey.bytes)) return null;
    return E2eeDeviceIdentity(
      deviceId: deviceId,
      keyPair: SimpleKeyPairData(
        privateKey,
        publicKey: SimplePublicKey(publicKey, type: KeyPairType.x25519),
        type: KeyPairType.x25519,
      ),
    );
  }

  Future<String> _userBinding(String userId) async {
    final hash = await _sha256.hash(
      utf8.encode('nocknock-recovery-v1:$userId'),
    );
    return encodeBase64Url(hash.bytes);
  }

  bool _sameBytes(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left[index] ^ right[index];
    }
    return difference == 0;
  }
}

class EncryptionRecoveryUnavailable implements Exception {
  const EncryptionRecoveryUnavailable();
  @override
  String toString() =>
      'Abre NockNock en un dispositivo de confianza y guarda tu código de recuperación.';
}
