import 'dart:convert';
import 'package:daily_finance_app/screens/vault_screen.dart';
import 'package:daily_finance_app/services/vault_security_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    VaultSecurityService.instance.resetSessionForTest();
  });

  test('VaultSecurityService encrypts, locks, rejects wrong PIN, and decrypts with right PIN', () async {
    final sec = VaultSecurityService.instance;
    await sec.setupMasterPassphrase(
      passphrase: 'my-secret-pin',
      requireVaultEntryLock: false,
      useBiometric: false,
      autoLockSeconds: 60,
    );

    expect(sec.isSecurityEnabled, isTrue);
    expect(sec.isUnlocked, isTrue);

    final cipher = sec.encryptString('{"f1":"top-secret-password"}');
    expect(VaultSecurityService.isEncryptedString(cipher), isTrue);
    expect(cipher.contains('top-secret-password'), isFalse);
    expect(sec.tryDecryptString(cipher), '{"f1":"top-secret-password"}');

    sec.lockNow();
    expect(sec.isUnlocked, isFalse);
    expect(sec.tryDecryptString(cipher), isNull);

    expect(await sec.unlockWithPassphrase('wrong-pin'), isFalse);
    expect(sec.isUnlocked, isFalse);

    expect(await sec.unlockWithPassphrase('my-secret-pin'), isTrue);
    expect(sec.isUnlocked, isTrue);
    expect(sec.tryDecryptString(cipher), '{"f1":"top-secret-password"}');
  });

  testWidgets('VaultScreen collapsible side menu switches forms and gates only locked form', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await VaultSecurityService.instance.setupMasterPassphrase(
      passphrase: '1234',
      requireVaultEntryLock: false,
      useBiometric: false,
      autoLockSeconds: 60,
    );
    final cipher = VaultSecurityService.instance.encryptString(jsonEncode({'f2': 'secret-val'}));
    VaultSecurityService.instance.lockNow();

    SharedPreferences.setMockInitialValues({
      'vault_security_config_v1': jsonEncode(VaultSecurityService.instance.config.toJson()),
      'vault_templates_v1': jsonEncode([
        {
          'id': 't_open',
          'title': 'Public Notes',
          'isLocked': false,
          'fields': [
            {'id': 'f1', 'label': 'Title', 'type': 'Text'}
          ],
        },
        {
          'id': 't_locked',
          'title': 'Bank Logins',
          'isLocked': true,
          'fields': [
            {'id': 'f2', 'label': 'Password', 'type': 'Secret'}
          ],
        },
      ]),
      'vault_records_v1': jsonEncode([
        {
          'id': 'r1',
          'templateId': 't_open',
          'values': {'f1': 'Open Entry'},
          'isEncrypted': false,
          'createdAt': DateTime(2026, 12, 7).toIso8601String(),
        },
        {
          'id': 'r2',
          'templateId': 't_locked',
          'values': {},
          'encryptedPayload': cipher,
          'isEncrypted': true,
          'createdAt': DateTime(2026, 12, 7).toIso8601String(),
        },
      ]),
    });
    await VaultSecurityService.instance.reloadConfig();

    await tester.pumpWidget(const MaterialApp(home: VaultScreen()));
    await tester.pumpAndSettle();

    // Unlocked form is immediately accessible
    expect(find.text('Open Entry'), findsWidgets);
    expect(find.text('Bank Logins'), findsOneWidget);

    // Switch to locked form via collapsible side menu
    await tester.tap(find.text('Bank Logins'));
    await tester.pumpAndSettle();
    expect(find.text('Bank Logins is Locked'), findsOneWidget);

    // Collapse & re-expand side menu
    await tester.tap(find.byKey(const Key('vault_side_menu_toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('vault_side_menu_toggle')));
    await tester.pumpAndSettle();
  });
}
