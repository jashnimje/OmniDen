import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/engine_client.dart';
import '../api/removed_calls.dart';
import 'providers.dart';

/// Removes something at once and says so with Undo, as principle 8 of
/// docs/design/ui-system-design.md has it: the engine keeps what it
/// removes in Recently removed, and the reply's `undo` puts it back.
///
/// [command] and [args] remove it, [what] names it in the message
/// ("Removed Study"). [after] refreshes what shows it, once the remove is
/// done and again after Undo: it must not read a widget's `ref`, since the
/// page may be gone by the time Undo is tapped. [orUndo] is the put back
/// to offer when the reply carries none, for a kind the app knows the
/// engine keeps. Returns whether it was removed.
Future<bool> removeWithUndo(
  WidgetRef ref, {
  required String command,
  required Json args,
  required String what,
  Future<void> Function()? after,
  UndoCall? orUndo,
}) => removeWithUndoOn(
  ref.read(engineClientProvider),
  command: command,
  args: args,
  what: what,
  after: after,
  orUndo: orUndo,
);

/// [removeWithUndo] through [client].
Future<bool> removeWithUndoOn(
  EngineClient client, {
  required String command,
  required Json args,
  required String what,
  Future<void> Function()? after,
  UndoCall? orUndo,
}) async {
  final Json reply;
  try {
    reply = await client.call(command, args);
  } on Object {
    showMessage('$what was not removed. Try again.');
    return false;
  }
  if (reply['ok'] != true) {
    showMessage(errorMessage(reply));
    return false;
  }
  await after?.call();
  final undo = undoOf(reply) ?? orUndo;
  if (undo == null) {
    showMessage('Removed $what');
    return true;
  }
  showUndo('Removed $what', undo, client: client, what: what, after: after);
  return true;
}

/// Shows [text] with Undo, which runs [undo] and then [after].
void showUndo(
  String text,
  UndoCall undo, {
  required EngineClient client,
  required String what,
  Future<void> Function()? after,
}) => showMessage(
  text,
  action: 'Undo',
  onAction: () async {
    Json r;
    try {
      r = await client.call(undo.command, undo.args);
    } on Object {
      r = const {'ok': false};
    }
    // The engine says why when it cannot, such as a room of that name
    // added since.
    if (r['ok'] != true) {
      showMessage(
        r['error'] is Map ? errorMessage(r) : '$what could not be put back',
      );
    }
    await after?.call();
  },
);
