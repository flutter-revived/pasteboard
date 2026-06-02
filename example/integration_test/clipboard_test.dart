import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pasteboard/pasteboard.dart';

/// End-to-end tests that drive the REAL system clipboard through the native
/// plugin. Unlike the mocked unit tests under `test/`, these exercise the
/// Windows native handlers (CF_HDROP / CF_UNICODETEXT + the ScopedClipboard
/// ownership/retry logic), so they must run on a desktop device:
///
///   cd example && flutter test integration_test -d windows
///
/// Everything lives in this single entrypoint on purpose: running multiple
/// integration_test files in one invocation relaunches the app per file, which
/// is flaky on Windows desktop ("Unable to start the app on the device").
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final desktop =
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  // Paths can come back with different drive-letter / 8.3 casing on Windows,
  // so compare case-insensitively.
  Matcher pathEquals(String expected) => equalsIgnoringCase(expected);

  group('files', () {
    late Directory tempDir;
    late File fileA;
    late File fileB;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('pasteboard_it');
      fileA = await File('${tempDir.path}${Platform.pathSeparator}a.txt')
          .writeAsString('a');
      fileB = await File('${tempDir.path}${Platform.pathSeparator}b.txt')
          .writeAsString('b');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets(
      'files() returns exactly what writeFiles() wrote',
      (tester) async {
        expect(await Pasteboard.writeFiles([fileA.path]), isTrue);

        final files = await Pasteboard.files();
        expect(files, hasLength(1));
        expect(files.single, pathEquals(fileA.path));
      },
      skip: !desktop,
    );

    testWidgets(
      'writeFiles() wins when another writer already owns the clipboard',
      (tester) async {
        // This is the original bug. Flutter's own Clipboard.setData takes
        // ownership of the clipboard under the engine window. Before the
        // EmptyClipboard fix, the plugin's SetClipboardData then silently failed
        // (a non-owner cannot set data), leaving the previous contents in place —
        // so pasting a file-history item pasted whatever was copied last instead.
        await Clipboard.setData(
          const ClipboardData(text: 'another app owns the clipboard'),
        );

        expect(await Pasteboard.writeFiles([fileB.path]), isTrue);

        final files = await Pasteboard.files();
        expect(files, hasLength(1));
        expect(files.single, pathEquals(fileB.path));
      },
      skip: !Platform.isWindows,
    );

    testWidgets(
      'a later writeFiles() fully replaces an earlier one',
      (tester) async {
        expect(await Pasteboard.writeFiles([fileA.path]), isTrue);
        expect(await Pasteboard.writeFiles([fileB.path]), isTrue);

        final files = await Pasteboard.files();
        expect(files, hasLength(1));
        expect(files.single, pathEquals(fileB.path));
      },
      skip: !desktop,
    );

    testWidgets(
      'writeFiles() handles multiple files',
      (tester) async {
        expect(await Pasteboard.writeFiles([fileA.path, fileB.path]), isTrue);

        final files = await Pasteboard.files();
        expect(files, hasLength(2));
        expect(
          files.map((f) => f.toLowerCase()),
          containsAll([fileA.path.toLowerCase(), fileB.path.toLowerCase()]),
        );
      },
      skip: !desktop,
    );
  });

  group('text', () {
    testWidgets(
      'reads CF_UNICODETEXT placed on the clipboard',
      (tester) async {
        // Clipboard.setData both seeds the text AND takes clipboard ownership
        // under the engine window — so this also exercises the native handler's
        // acquire-with-retry path, the same contention that needed it for files.
        await Clipboard.setData(
          const ClipboardData(text: 'pasteboard text round-trip'),
        );

        expect(await Pasteboard.text, 'pasteboard text round-trip');
      },
      skip: !Platform.isWindows,
    );

    testWidgets(
      'reads unicode text correctly',
      (tester) async {
        const value = 'café — 日本語 — 🚀';
        await Clipboard.setData(const ClipboardData(text: value));

        expect(await Pasteboard.text, value);
      },
      skip: !Platform.isWindows,
    );
  });
}
