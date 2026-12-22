/// The part a circuit brought in from another format holds for a part this
/// simulator has no model of yet. It sits on the bench, joins nothing and
/// does nothing, so the rest of the circuit still runs, and it keeps the
/// type it was brought in with.
library;

import 'part.dart';

/// The kind id of a part with no model yet.
const placeholderKindId = 'placeholder';

/// What the workbench shows on a part with no model yet:
/// `No model yet for TYPE`.
String noModelYetFor(String type) => 'No model yet for $type';

/// The kind of a part with no model yet. It is not in the part library, so
/// it is never placed by hand: only an import makes one.
final placeholderKind = PartKind(
  id: placeholderKindId,
  name: 'No model yet',
  short: 'No model',
  pins: const [],
  props: const [
    PropDef(
      'type',
      PropType.text,
      help: 'The part type the circuit was brought in with.',
    ),
  ],
  help: 'A part from another format that this simulator has no model of yet.',
  create: PlaceholderModel.new,
);

class PlaceholderModel extends PartModel {
  PlaceholderModel(super.spec, super.kind);

  String get type => '${spec.props['type'] ?? 'this part'}';

  @override
  void addElements() {}

  @override
  Map<String, Object?> get state => {'note': noModelYetFor(type)};
}
