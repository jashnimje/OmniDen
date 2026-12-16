import 'package:flutter/material.dart';

import 'buttons.dart';

/// A yes or no question, true when the user picks [action]. [destructive]
/// fills the action red ([OmniButtonKind.destructive]), for a step that
/// deletes or cannot be undone, and [body] says what is lost.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            key: const ValueKey('confirm-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          OmniButton(
            key: const ValueKey('confirm'),
            label: action,
            expand: false,
            kind: destructive
                ? OmniButtonKind.destructive
                : OmniButtonKind.primary,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ) ==
    true;

/// One answer of [askChoice]: its label, what it returns, its look and its
/// key.
typedef ChoiceAnswer<T> = ({
  String label,
  T value,
  OmniButtonKind kind,
  Key key,
});

/// A question with more than two answers, such as Keep editing, Save as
/// draft or Discard. The first answer is the quiet one that changes
/// nothing, and it is also what back or a tap outside gives.
Future<T> askChoice<T>(
  BuildContext context, {
  required String title,
  required String body,
  required List<ChoiceAnswer<T>> answers,
}) async =>
    await showDialog<T>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actionsOverflowDirection: VerticalDirection.up,
        actions: [
          for (final (i, a) in answers.indexed)
            i == 0
                ? TextButton(
                    key: a.key,
                    onPressed: () => Navigator.of(context).pop(a.value),
                    child: Text(a.label),
                  )
                : OmniButton(
                    key: a.key,
                    label: a.label,
                    expand: false,
                    kind: a.kind,
                    onPressed: () => Navigator.of(context).pop(a.value),
                  ),
        ],
      ),
    ) ??
    answers.first.value;
