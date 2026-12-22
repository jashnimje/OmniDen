/// The one wiring check on a circuit before any program runs, for
/// `sim.check` and `learn.wiring`.
library;

import 'package:omniden_sim/omniden_sim.dart';

/// The problems [circuit] has as it is wired, before a program runs: the
/// simulator's static checks on the built wiring, with no chip, no clock
/// running and no network.
List<Problem> circuitProblems(Circuit circuit) {
  final log = ProblemLog();
  final wiring = Wiring.build(circuit, clock: SimClock(), problems: log);
  Checks(wiring).runStatic();
  return log.all;
}
