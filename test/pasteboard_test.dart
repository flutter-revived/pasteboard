import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pasteboard/pasteboard.dart';

/// Method-channel-level tests for the Dart side of the plugin.
///
/// These mock the `pasteboard` [MethodChannel], so they verify the Dart
/// contract (which method is invoked, with which arguments, and how the reply
/// is mapped) — they do NOT exercise the native clipboard code. The native
/// Windows `EmptyClipboard` fix is covered end-to-end by the integration test
/// under `example/integration_test/`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('pasteboard');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final log = <MethodCall>[];

  /// Installs a mock handler that records every call and replies via [reply].
  void mockChannel(Future<Object?> Function(MethodCall call) reply) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      log.add(call);
      return reply(call);
    });
  }

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    log.clear();
  });

  group('writeFiles', () {
    test('invokes "writeFiles" with the paths and returns true on success',
        () async {
      mockChannel((_) async => null);

      final ok = await Pasteboard.writeFiles([r'C:\a.txt', r'C:\b.txt']);

      expect(ok, isTrue);
      expect(log, hasLength(1));
      expect(log.single.method, 'writeFiles');
      expect(log.single.arguments, [r'C:\a.txt', r'C:\b.txt']);
    });

    test('returns false when the platform side reports an error', () async {
      // Mirrors the native fix's failure path: a failed EmptyClipboard or
      // SetClipboardData now surfaces as result->Error("0", ...), which the
      // Dart layer catches and maps to `false` rather than throwing.
      mockChannel(
        (_) async => throw PlatformException(
          code: '0',
          message: 'failed to set clipboard data',
        ),
      );

      expect(await Pasteboard.writeFiles([r'C:\a.txt']), isFalse);
    });

    test('still forwards a single-element list', () async {
      mockChannel((_) async => null);

      await Pasteboard.writeFiles([r'C:\only.txt']);

      expect(log.single.arguments, [r'C:\only.txt']);
    });
  });

  group('files', () {
    test('returns the paths reported by the platform as List<String>',
        () async {
      mockChannel((_) async => <Object?>[r'C:\a.txt', r'C:\b.txt']);

      final files = await Pasteboard.files();

      expect(files, [r'C:\a.txt', r'C:\b.txt']);
      expect(files, isA<List<String>>());
      expect(log.single.method, 'files');
    });

    test('returns an empty list when the platform returns null', () async {
      mockChannel((_) async => null);

      expect(await Pasteboard.files(), isEmpty);
    });
  });

  group('text', () {
    // On Windows the getter reads through the native `text` channel; on other
    // platforms it uses Flutter's clipboard, which this channel mock can't
    // intercept, so these assertions are Windows-only.
    test('invokes "text" and returns the value', () async {
      mockChannel((_) async => 'hello clipboard');

      expect(await Pasteboard.text, 'hello clipboard');
      expect(log.single.method, 'text');
    }, skip: !Platform.isWindows);

    test('returns null when the platform provides no text', () async {
      mockChannel((_) async => null);

      expect(await Pasteboard.text, isNull);
    }, skip: !Platform.isWindows);
  });
}
