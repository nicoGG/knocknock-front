import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:nocknock/features/notes/data/e2ee_crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nocknock/features/notes/data/e2ee_account_recovery.dart';

class _MemoryStorage implements SecureKeyValueStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

GoogleDriveE2eeAccountRecoveryIdentityStore _fixture(
  _MemoryDriveAppDataClient drive,
) {
  final storage = _MemoryStorage();
  return GoogleDriveE2eeAccountRecoveryIdentityStore(
    client: drive,
    storage: storage,
    devices: E2eeKeyStore(storage: storage),
    recoveryCode: (_, _) async => 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
  );
}

void main() {
  test(
    'persists one recovery identity in the private Drive app folder',
    () async {
      final drive = _MemoryDriveAppDataClient();
      final firstStore = _fixture(drive);
      final secondStore = _fixture(drive);

      final first = await firstStore.loadOrCreateIdentity('firebase-user-1');
      final second = await secondStore.loadOrCreateIdentity('firebase-user-1');

      expect(first, isNotNull);
      expect(second!.deviceId, first!.deviceId);
      expect(await second.publicKeyEncoded(), await first.publicKeyEncoded());
      expect(drive.createdFiles, 1);
      expect(drive.contents.values.single, isNot(contains('privateKey')));
      expect(drive.contents.values.single, isNot(contains('firebase-user-1')));
    },
  );

  test(
    'does not rotate recovery identity when the cloud copy is corrupt',
    () async {
      final drive = _MemoryDriveAppDataClient()
        ..addRawFile(
          GoogleDriveE2eeAccountRecoveryIdentityStore.fileName,
          '{invalid-json',
        );
      final store = _fixture(drive);

      await expectLater(
        store.loadOrCreateIdentity('firebase-user-1'),
        throwsFormatException,
      );
      expect(drive.createdFiles, 0);
    },
  );

  test(
    'migrates an existing identity only after reading back the encrypted copy',
    () async {
      const uid = 'owner';
      final identity = await E2eeKeyStore(storage: _MemoryStorage())
          .loadOrCreateIdentity(uid);
      final raw = jsonEncode({
        'version': 1,
        'userBinding': encodeBase64Url(
          (await Sha256().hash(utf8.encode('nocknock-recovery-v1:$uid'))).bytes,
        ),
        'deviceId': identity.deviceId,
        'privateKey': encodeBase64Url(
          await identity.keyPair.extractPrivateKeyBytes(),
        ),
        'publicKey': await identity.publicKeyEncoded(),
      });
      final drive = _MemoryDriveAppDataClient()
        ..addRawFile(GoogleDriveE2eeAccountRecoveryIdentityStore.fileName, raw);
      await expectLater(
        _fixture(_MemoryDriveAppDataClient()).restore(uid),
        throwsA(isA<EncryptionRecoveryUnavailable>()),
      );
      final restored = await _fixture(drive).restore(uid);
      expect(restored!.deviceId, identity.deviceId);
      expect(
        drive.contents.values.any((v) => v.contains('privateKey')),
        isFalse,
      );
      final second = await _fixture(drive).restore(uid);
      expect(
        await second!.keyPair.extractPrivateKeyBytes(),
        await identity.keyPair.extractPrivateKeyBytes(),
      );
    },
  );

  test('an incorrect code does not replace the encrypted backup', () async {
    final drive = _MemoryDriveAppDataClient();
    await _fixture(drive).loadOrCreateIdentity('owner');
    final previous = Map.of(drive.contents);
    final locked = GoogleDriveE2eeAccountRecoveryIdentityStore(
      client: drive,
      storage: _MemoryStorage(),
      recoveryCode: (_, _) async => encodeBase64Url(List.filled(32, 1)),
    );
    await expectLater(
      locked.restore('owner'),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
    expect(drive.contents, previous);
  });

  test('binds a recovery identity to the matching Firebase user', () async {
    final drive = _MemoryDriveAppDataClient();
    final store = _fixture(drive);
    await store.loadOrCreateIdentity('firebase-user-1');

    await expectLater(
      store.loadOrCreateIdentity('firebase-user-2'),
      throwsA(isA<Exception>()),
    );
    expect(drive.createdFiles, 1);
    expect(drive.contents.values.single, isNot(contains('privateKey')));
  });
}

class _MemoryDriveAppDataClient implements GoogleDriveAppDataClient {
  final contents = <String, String>{};
  final names = <String, String>{};
  final createdAt = <String, DateTime>{};
  int createdFiles = 0;

  @override
  Future<void> replaceFile(String id, String value) async {
    contents[id] = value;
  }

  void addRawFile(String name, String contents) {
    final id = 'file-${this.contents.length + 1}';
    this.contents[id] = contents;
    names[id] = name;
    createdAt[id] = DateTime.utc(
      2026,
      8,
      12,
    ).add(Duration(seconds: this.contents.length));
  }

  @override
  Future<void> createFile({
    required String name,
    required String contents,
  }) async {
    createdFiles++;
    addRawFile(name, contents);
  }

  @override
  Future<List<GoogleDriveAppDataFile>> listFiles(String name) async {
    final files = names.entries
        .where((entry) => entry.value == name)
        .map(
          (entry) => GoogleDriveAppDataFile(
            id: entry.key,
            createdAt: createdAt[entry.key]!,
          ),
        )
        .toList();
    files.sort((left, right) => left.createdAt.compareTo(right.createdAt));
    return files;
  }

  @override
  Future<String> readFile(String id) async => contents[id]!;
}
