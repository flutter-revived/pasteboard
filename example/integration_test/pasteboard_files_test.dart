import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pasteboard/pasteboard.dart';

/// End-to-end tests that drive the REAL system clipboard through the native
/// plugin. Unlike the mocked unit tests under `test/`, these actually exercise
/// the Windows `writeFiles` path (CF_HDROP + the `EmptyClipboard` ownership
/// fix), so they must run on a desktop device:
///
///   cd example && flutter test integration_test -d windows
///
/// (Also valid on macOS/Linux for the basic round-trip; the ownership
/// regression is Windows-specific.)
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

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

  // Paths can come back with different drive-letter / 8.3 casing on Windows,
  // so compare case-insensitively.
  Matcher pathEquals(String expected) =>
      equalsIgnoringCase(expected);

  // The native `files` handler opens the clipboard with no retry (unlike
  // `writeFiles`), so a read issued immediately after a write can transiently
  // hit "open clipboard failed" when another process briefly holds the
  // clipboard. Retry here so the round-trip assertions aren't flaky.
  Future<List<String>> readClipboardFiles({int attempts = 10}) async {
    for (var i = 0;; i++) {
      try {
        return await Pasteboard.files();
      } on PlatformException {
        if (i >= attempts - 1) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  }

  final desktop =
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  testWidgets(
    'files() returns exactly what writeFiles() wrote',
    (tester) async {
      expect(await Pasteboard.writeFiles([fileA.path]), isTrue);

      final files = await readClipboardFiles();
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

      final files = await readClipboardFiles();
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

      final files = await readClipboardFiles();
      expect(files, hasLength(1));
      expect(files.single, pathEquals(fileB.path));
    },
    skip: !desktop,
  );

  testWidgets(
    'writeFiles() handles multiple files',
    (tester) async {
      expect(await Pasteboard.writeFiles([fileA.path, fileB.path]), isTrue);

      final files = await readClipboardFiles();
      expect(files, hasLength(2));
      expect(
        files.map((f) => f.toLowerCase()),
        containsAll([fileA.path.toLowerCase(), fileB.path.toLowerCase()]),
      );
    },
    skip: !desktop,
  );
}
