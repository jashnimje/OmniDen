/// One part's count, price, supplier, part number and note, for My parts or
/// for a project's own list, and the picker of part kinds both add from.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../state/providers.dart';
import '../design/design.dart';
import 'project_data.dart';

/// What the sheet gives back: the fields as the engine takes them.
typedef PartFields = Json;

/// Picks a part kind from the catalogue, or a part of the maker's own by
/// name. Gives `{kind}` or `{name}`, or null when the maker backs out.
Future<Json?> pickPartKind(BuildContext context, WidgetRef ref) async {
  final kinds = await ref.read(partKindsProvider.future);
  if (!context.mounted) return null;
  var own = false;
  final picked = await showPickerSheet<String>(
    context,
    title: 'Add a part',
    sections: [
      PickerSection(title: 'Parts', [
        for (final k in kinds.where((k) => k['group'] != 'board'))
          PickerItem(
            key: ValueKey('part-kind-${k['kind']}'),
            value: '${k['kind']}',
            title: '${k['name']}',
            icon: Symbols.memory_rounded,
          ),
      ]),
      PickerSection(title: 'Boards', [
        for (final k in kinds.where((k) => k['group'] == 'board'))
          PickerItem(
            key: ValueKey('part-kind-${k['kind']}'),
            value: '${k['kind']}',
            title: '${k['name']}',
            icon: OmniIcons.board,
          ),
      ]),
    ],
    addLabel: 'A part of my own',
    onAdd: () => own = true,
  );
  if (picked != null) return {'kind': picked};
  // A part of my own closes the picker with nothing picked, then asks for
  // its name.
  if (own && context.mounted) return namePart(context);
  return null;
}

/// Asks for the name of a part the catalogue does not have.
Future<Json?> namePart(BuildContext context) async {
  final name = await showPromptSheet(
    context,
    title: 'A part of your own',
    label: 'Name',
    hint: '9 V battery clip',
    action: 'Add',
  );
  return name == null || name.isEmpty ? null : {'name': name};
}

/// What the sheet gives back when the maker takes the part off the list.
const removePart = {'remove': true};

/// Opens the sheet for one part. [count] asks for how many: on hand for My
/// parts, needed for a project. Gives the fields to send, [removePart]
/// when [removable] and the maker takes it off, or null.
Future<PartFields?> showPartSheet(
  BuildContext context, {
  required String title,
  required String countLabel,
  int? count,
  num? price,
  String? supplier,
  String? supplierPart,
  String? note,
  bool removable = false,
}) => SheetTemplate.show<PartFields>(
  context,
  builder: (_) => _PartSheet(
    title: title,
    countLabel: countLabel,
    count: count,
    price: price,
    supplier: supplier,
    supplierPart: supplierPart,
    note: note,
    removable: removable,
  ),
);

class _PartSheet extends StatefulWidget {
  const _PartSheet({
    required this.title,
    required this.countLabel,
    this.count,
    this.price,
    this.supplier,
    this.supplierPart,
    this.note,
    this.removable = false,
  });

  final bool removable;
  final String title;
  final String countLabel;
  final int? count;
  final num? price;
  final String? supplier;
  final String? supplierPart;
  final String? note;

  @override
  State<_PartSheet> createState() => _PartSheetState();
}

class _PartSheetState extends State<_PartSheet> {
  late int _count = widget.count ?? 1;
  late final _price = TextEditingController(
    text: widget.price == null ? '' : money(widget.price!),
  );
  late final _supplier = TextEditingController(text: widget.supplier);
  late final _part = TextEditingController(text: widget.supplierPart);
  late final _note = TextEditingController(text: widget.note);

  @override
  void dispose() {
    for (final c in [_price, _supplier, _part, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() => Navigator.of(context).pop<PartFields>({
    'count': _count,
    'price': num.tryParse(_price.text.trim()),
    'supplier': _supplier.text.trim(),
    'supplierPart': _part.text.trim(),
    'note': _note.text.trim(),
  });

  @override
  Widget build(BuildContext context) => SheetTemplate(
    title: widget.title,
    primaryLabel: 'Save',
    primaryKey: const ValueKey('part-save'),
    onPrimary: _save,
    secondaryLabel: widget.removable ? 'Take it off' : null,
    onSecondary: widget.removable
        ? () => Navigator.of(context).pop<PartFields>(removePart)
        : null,
    children: (context) => [
      OmniFormRow.stepper(
        key: const ValueKey('part-count'),
        label: widget.countLabel,
        value: '$_count',
        onLess: _count > 0 ? () => setState(() => _count--) : null,
        onMore: () => setState(() => _count++),
      ),
      OmniTextField(
        label: 'Price of one',
        fieldKey: const ValueKey('part-price'),
        controller: _price,
        kind: OmniFieldKind.number,
      ),
      OmniTextField(
        label: 'Supplier',
        fieldKey: const ValueKey('part-supplier'),
        controller: _supplier,
      ),
      OmniTextField(
        label: 'Supplier part number',
        fieldKey: const ValueKey('part-number'),
        controller: _part,
      ),
      OmniTextField(
        label: 'Note',
        fieldKey: const ValueKey('part-note'),
        controller: _note,
      ),
    ],
  );
}
