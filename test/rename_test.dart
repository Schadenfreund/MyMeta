import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymeta/core/rename/rename_executor.dart';
import 'package:mymeta/core/rename/rename_journal.dart';
import 'package:mymeta/core/rename/rename_planner.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('mymeta_rename_'));
  tearDown(() => dir.deleteSync(recursive: true));

  String f(String name, [String content = '']) {
    final path = p.join(dir.path, name);
    File(path).writeAsStringSync(content.isEmpty ? name : content);
    return path;
  }

  String read(String name) => File(p.join(dir.path, name)).readAsStringSync();
  List<String> names() =>
      dir.listSync().map((e) => p.basename(e.path)).toList()..sort();

  List<RenameOutcome> run(List<RenameRequest> reqs,
          {FileOps fs = const RealFileOps()}) =>
      RenameExecutor(fs: fs).execute(RenamePlanner.plan(reqs));

  group('RenamePlanner', () {
    test('existing file on disk is never overwritten — suffix added', () {
      final a = f('a.mkv', 'A');
      f('Movie (2019).mkv', 'EXISTING');
      final out = run([RenameRequest(a, 'Movie (2019).mkv')]);
      expect(out.single.renamed, isTrue);
      expect(out.single.suffixed, isTrue);
      expect(p.basename(out.single.finalPath), 'Movie (2019) (2).mkv');
      expect(read('Movie (2019).mkv'), 'EXISTING');
      expect(read('Movie (2019) (2).mkv'), 'A');
    });

    test('two files wanting the same name both survive', () {
      final a = f('a.mkv', 'A');
      final b = f('b.mkv', 'B');
      final c = f('c.mkv', 'C');
      final out = run([
        RenameRequest(a, 'Show.mkv'),
        RenameRequest(b, 'Show.mkv'),
        RenameRequest(c, 'Show.mkv'),
      ]);
      expect(out.every((o) => o.renamed), isTrue);
      expect(names(), ['Show (2).mkv', 'Show (3).mkv', 'Show.mkv']);
      expect(read('Show.mkv'), 'A');
      expect(read('Show (2).mkv'), 'B');
      expect(read('Show (3).mkv'), 'C');
    });

    test('swap A<->B works without suffixes or loss', () {
      final a = f('A.mkv', 'contentA');
      final b = f('B.mkv', 'contentB');
      final out = run([RenameRequest(a, 'B.mkv'), RenameRequest(b, 'A.mkv')]);
      expect(out.every((o) => o.renamed && !o.suffixed), isTrue);
      expect(read('B.mkv'), 'contentA');
      expect(read('A.mkv'), 'contentB');
    });

    test('chain A->B, B->C', () {
      final a = f('A.mkv', 'a');
      final b = f('B.mkv', 'b');
      run([RenameRequest(a, 'B.mkv'), RenameRequest(b, 'C.mkv')]);
      expect(names(), ['B.mkv', 'C.mkv']);
      expect(read('B.mkv'), 'a');
      expect(read('C.mkv'), 'b');
    });

    test('unchanged file keeps its name and blocks others from taking it', () {
      final a = f('Keep.mkv', 'keep');
      final b = f('other.mkv', 'other');
      final out = run([RenameRequest(b, 'Keep.mkv'), RenameRequest(a, 'Keep.mkv')]);
      expect(out[1].renamed, isFalse);
      expect(out[1].failed, isFalse);
      expect(read('Keep.mkv'), 'keep');
      expect(read('Keep (2).mkv'), 'other');
    });

    test('missing source is reported, nothing else affected', () {
      final out = run([RenameRequest(p.join(dir.path, 'ghost.mkv'), 'x.mkv')]);
      expect(out.single.failed, isTrue);
      expect(names(), isEmpty);
    });

    test('case-only rename is applied', () {
      final a = f('movie.mkv', 'm');
      final out = run([RenameRequest(a, 'Movie.mkv')]);
      expect(out.single.renamed, isTrue);
      expect(out.single.suffixed, isFalse);
      expect(names(), ['Movie.mkv']);
    }, skip: !Platform.isWindows && !Platform.isMacOS ? false : null);

    test('suffix goes before the extension', () {
      expect(
          p.basename(RenamePlanner.withSuffix(p.join('x', 'A B.mp4'), 3)),
          'A B (3).mp4');
    });

    test('planner works with an injected exists() (case-insensitive)', () {
      final existing = {'c:\\m\\target.mkv'};
      final plan = RenamePlanner.plan(
        [const RenameRequest('C:\\m\\src.mkv', 'TARGET.mkv')],
        exists: (path) =>
            path.toLowerCase() == 'c:\\m\\src.mkv' ||
            existing.contains(path.toLowerCase()),
        caseInsensitive: true,
      );
      expect(plan.single.suffixed, isTrue);
    }, skip: !Platform.isWindows);
  });

  group('RenameExecutor failures', () {
    test('locked file is reported and left in place; others continue', () {
      final a = f('a.mkv', 'A');
      final b = f('b.mkv', 'B');
      final fs = _FailingOps(failFrom: a);
      final out = run([RenameRequest(a, 'X.mkv'), RenameRequest(b, 'Y.mkv')],
          fs: fs);
      expect(out[0].failed, isTrue);
      expect(out[0].finalPath, a);
      expect(out[1].renamed, isTrue);
      expect(names(), ['Y.mkv', 'a.mkv']);
    });

    test('failure in phase 2 restores the original name', () {
      final a = f('a.mkv', 'A');
      final fs = _FailingOps(failTo: p.join(dir.path, 'X.mkv'));
      final out = run([RenameRequest(a, 'X.mkv')], fs: fs);
      expect(out.single.failed, isTrue);
      expect(out.single.finalPath, a);
      expect(names(), ['a.mkv']);
      expect(read('a.mkv'), 'A');
    });

    test('a file that cannot move away does not get overwritten by another', () {
      final a = f('a.mkv', 'A');
      final b = f('b.mkv', 'B');
      // a wants to become c; b wants a's old name. a is locked.
      final fs = _FailingOps(failFrom: a);
      run([RenameRequest(a, 'c.mkv'), RenameRequest(b, 'a.mkv')], fs: fs);
      expect(read('a.mkv'), 'A');
      expect(read('a (2).mkv'), 'B');
    });
  });

  group('RenameJournal', () {
    test('undo restores names and survives a "restart"', () {
      final journalPath = p.join(dir.path, 'journal', 'rename_journal.json');
      final a = f('a.mkv', 'A');
      final b = f('b.mkv', 'B');
      final out = run([RenameRequest(a, 'New A.mkv'), RenameRequest(b, 'New B.mkv')]);
      RenameJournal(journalPath).record(out);

      // New instance = fresh app start.
      final journal = RenameJournal(journalPath);
      expect(journal.hasEntries, isTrue);
      final undone = journal.undo();
      expect(undone.every((o) => o.renamed), isTrue);
      expect(names(), ['a.mkv', 'b.mkv', 'journal']);
      expect(journal.hasEntries, isFalse);
    });

    test('undo never overwrites a file that took the original name', () {
      final journalPath = p.join(dir.path, 'j.json');
      final a = f('a.mkv', 'A');
      final out = run([RenameRequest(a, 'New.mkv')]);
      RenameJournal(journalPath).record(out);
      f('a.mkv', 'NEWCOMER');
      RenameJournal(journalPath).undo();
      expect(read('a.mkv'), 'NEWCOMER');
      expect(read('a (2).mkv'), 'A');
    });

    test('corrupt journal is ignored', () {
      final journalPath = p.join(dir.path, 'j.json');
      File(journalPath).writeAsStringSync('{not json');
      expect(RenameJournal(journalPath).load(), isEmpty);
    });
  });
}

class _FailingOps extends RealFileOps {
  final String? failFrom;
  final String? failTo;
  const _FailingOps({this.failFrom, this.failTo});

  @override
  void rename(String from, String to) {
    if (from == failFrom || to == failTo) {
      throw const FileSystemException('simulated lock',
          '', OSError('The process cannot access the file', 32));
    }
    super.rename(from, to);
  }
}
