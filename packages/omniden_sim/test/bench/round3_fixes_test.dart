import 'dart:io';

import 'package:omniden_sim/omniden_sim.dart';
import 'package:test/test.dart';

bool _overlap(BenchPart a, BenchPart b) {
  final x = partGround(a), y = partGround(b);
  return x.l <= y.r && y.l <= x.r && x.t <= y.b && y.t <= x.b;
}

void main() {
  group('a part with no free strip', () {
    test('lands on open ground, never on another part', () {
      final doc = BenchDoc(board: 'uno', breadboard: 'half');
      final s = BenchSession(doc);
      // Modules too big for the breadboard, placed with no spot asked.
      for (var i = 1; i <= 5; i++) {
        s.apply('add', {'kind': 'relay_module', 'part': 'rm$i'});
      }
      for (final a in doc.parts) {
        for (final b in doc.parts) {
          if (a.id == b.id) continue;
          expect(_overlap(a, b), isFalse, reason: '${a.id} on ${b.id}');
        }
        // Nor on the board, with its corners.
        final g = partGround(a);
        final board = (
          l: doc.boardAt.x - 1,
          t: doc.boardAt.y - 1,
          r: doc.boardAt.x + benchBoardWidth + 1,
          b: doc.boardAt.y + benchBoardHeight(doc.boardSpec) + 2,
        );
        final onBoard =
            g.l <= board.r &&
            board.l <= g.r &&
            g.t <= board.b &&
            board.t <= g.b;
        expect(onBoard, isFalse, reason: '${a.id} on the board');
      }
    });

    test('openGroundNear keeps off the breadboard, the board and the parts '
        'near it', () {
      final doc = BenchDoc(board: 'uno', breadboard: 'half');
      final s = BenchSession(doc)
        ..apply('add', {
          'kind': 'servo',
          'part': 's1',
          'at': [30, 5],
        });
      final servo = doc.part('s1')!;
      final next = BenchPart(id: '#', kind: 'servo', rot: servo.rot);
      final at = openGroundNear(doc, next, servo.at);
      expect(at, isNot(servo.at));
      expect(_overlap(next.copyWith(at: at), servo), isFalse);
      final g = partGround(next.copyWith(at: at));
      final onBreadboard =
          g.l <= Breadboard.right &&
          Breadboard.left <= g.r &&
          g.t <= doc.bb.bottom &&
          doc.bb.top <= g.b;
      expect(onBreadboard, isFalse);
      expect(s.canUndo, isTrue);
    });
  });

  group('a diagram.json on a board with no model', () {
    for (final name in ['docs_attiny_serial', 'docs_mega_serial']) {
      test('$name says so once, and not as a second board', () {
        final text = File('test/fixtures/diagram/$name.json')
            .readAsStringSync();
        final r = importDiagramText(text);
        final codes = [for (final w in r.warnings) w.code];
        expect(codes, contains('unknown_board'));
        expect(codes, isNot(contains('extra_board')));
        expect(r.doc.board, 'uno');
        // Still written back as it came.
        final back = exportDiagram(r.doc);
        expect(
          '${back.json}',
          contains(name.contains('mega') ? 'mega' : 'attiny'),
        );
      });
    }
  });
}
