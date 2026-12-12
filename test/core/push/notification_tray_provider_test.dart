// Phase 069 (audit L1) / 635 — the tray clearer is a no-op off Android/iOS and never
// throws, even when the native channel fails.

import 'package:beautica_mobile/core/push/notification_tray_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const MethodChannel _ch = MethodChannel(
  'com.beautica.beautica_mobile/notification_tray',
);

const List<TargetPlatform> _offPlatforms = <TargetPlatform>[
  TargetPlatform.linux,
  TargetPlatform.macOS,
  TargetPlatform.windows,
  TargetPlatform.fuchsia,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_ch, null);
  });

  test('invokes cancelAll on iOS', () async {
    final List<String> methods = <String>[];
    final List<Object?> args = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_ch, (MethodCall m) async {
          methods.add(m.method);
          args.add(m.arguments);
          return null;
        });
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(notificationTrayClearerProvider)();
    expect(methods, <String>['cancelAll']);
    expect(args, <Object?>[null]);
  });

  for (final TargetPlatform p in _offPlatforms) {
    test('clearer is a no-op on $p (channel never called)', () async {
      int calls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_ch, (_) async {
            calls++;
            return null;
          });
      debugDefaultTargetPlatformOverride = p;
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(notificationTrayClearerProvider)();
      expect(calls, 0);
    });
  }

  test('clearer swallows PlatformException on iOS', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_ch, (_) async {
          throw PlatformException(code: 'tray');
        });
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    await expectLater(c.read(notificationTrayClearerProvider)(), completes);
  });

  test('clearer swallows MissingPluginException on iOS', () async {
    // No mock handler registered -> MissingPluginException from the channel.
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    await expectLater(c.read(notificationTrayClearerProvider)(), completes);
  });

  test('invokes cancelAll on Android', () async {
    final List<String> methods = <String>[];
    final List<Object?> args = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_ch, (MethodCall m) async {
          methods.add(m.method);
          args.add(m.arguments);
          return null;
        });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(notificationTrayClearerProvider)();
    expect(methods, <String>['cancelAll']);
    expect(args, <Object?>[null]);
  });

  test('never throws when the channel fails', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_ch, (_) async {
          throw PlatformException(code: 'tray');
        });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    await expectLater(c.read(notificationTrayClearerProvider)(), completes);
  });

  group('notificationSettingsOpener («Сповіщення» switch)', () {
    test('invokes openNotificationSettings on Android', () async {
      final List<String> methods = <String>[];
      final List<Object?> args = <Object?>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_ch, (MethodCall m) async {
            methods.add(m.method);
            args.add(m.arguments);
            return null;
          });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(notificationSettingsOpenerProvider)();
      expect(methods, <String>['openNotificationSettings']);
      expect(args, <Object?>[null]);
    });

    test('invokes openNotificationSettings on iOS', () async {
      final List<String> methods = <String>[];
      final List<Object?> args = <Object?>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_ch, (MethodCall m) async {
            methods.add(m.method);
            args.add(m.arguments);
            return null;
          });
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(notificationSettingsOpenerProvider)();
      expect(methods, <String>['openNotificationSettings']);
      expect(args, <Object?>[null]);
    });

    for (final TargetPlatform p in _offPlatforms) {
      test('opener is a no-op on $p (channel never called)', () async {
        int calls = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(_ch, (_) async {
              calls++;
              return null;
            });
        debugDefaultTargetPlatformOverride = p;
        final ProviderContainer c = ProviderContainer();
        addTearDown(c.dispose);
        await c.read(notificationSettingsOpenerProvider)();
        expect(calls, 0);
      });
    }

    test('opener swallows PlatformException on iOS', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_ch, (_) async {
            throw PlatformException(code: 'settings');
          });
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await expectLater(
        c.read(notificationSettingsOpenerProvider)(),
        completes,
      );
    });

    test('opener swallows MissingPluginException on iOS', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await expectLater(
        c.read(notificationSettingsOpenerProvider)(),
        completes,
      );
    });

    test('never throws when the channel fails', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_ch, (_) async {
            throw PlatformException(code: 'settings');
          });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await expectLater(
        c.read(notificationSettingsOpenerProvider)(),
        completes,
      );
    });
  });
}
