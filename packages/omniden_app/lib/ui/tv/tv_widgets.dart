import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_engine/omniden_engine.dart' show appLabelFor;

import '../../api/tv_calls.dart';
import '../design/design.dart';
import 'tv_controller.dart';

String formatBytes(int? bytes) {
  if (bytes == null) return '';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return unit == 0
      ? '$bytes B'
      : '${value.toStringAsFixed(value < 10 ? 1 : 0)} ${units[unit]}';
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// A file date as the mockups write it: "3 Nov", with the year when it is
/// not this year.
String formatDate(DateTime? time, {DateTime? now}) {
  if (time == null) return '';
  final t = time.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  final day = '${t.day} ${_months[t.month - 1]}';
  return t.year == today.year ? day : '$day ${t.year}';
}

/// What an app is called: the label the TV gave, else the engine's name
/// for its package, never the bare package.
String appNameOf(String package, {String? label}) =>
    appLabelFor(package, label: label);

/// The colour an app's badge wears.
Color appColourOf(String package) => AppBadgeColours.of(package);

/// The coloured square with an app's first letter, as on the Apps tab:
/// [size] is the icon box of a row by default, larger in the app row.
class AppBadge extends StatelessWidget {
  const AppBadge({
    super.key,
    required this.package,
    required this.name,
    this.size = OmniIconSize.box,
  });

  final String package;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colour = appColourOf(package);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colour,
          borderRadius: BorderRadius.circular(OmniRadii.iconBox),
        ),
        // The letter fills six tenths of the badge whatever its size.
        child: FractionallySizedBox(
          heightFactor: 0.6,
          child: FittedBox(
            child: Text(
              name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              style: OmniText.reading.copyWith(
                color: AppBadgeColours.letterOn(colour),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The running transfer as a card with its progress, hidden when nothing
/// runs. [onCancel] stops a batch after the file in flight.
class TransferProgress extends StatelessWidget {
  const TransferProgress({super.key, required this.tv, this.onCancel});

  final TvController tv;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: tv,
    builder: (context, _) {
      final p = tv.progress;
      if (p == null) return const SizedBox.shrink();
      final total = p.total;
      final fraction = total == null || total <= 0
          ? null
          : (p.done / total).clamp(0.0, 1.0);
      final what = [progressLabel(p.op), ?tv.progressName].join(' ');
      return OmniCard(
        key: const ValueKey('tv-progress'),
        title: what,
        trailing: fraction == null
            ? null
            : Text(
                '${(fraction * 100).round()}%',
                style: OmniText.captionOf(context),
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: OmniSpace.xs),
            OmniProgressBar(value: fraction, semanticLabel: what),
            Row(
              children: [
                Expanded(
                  child: Text(
                    p.done <= 0
                        ? 'Starting'
                        : total == null
                        ? formatBytes(p.done)
                        : '${formatBytes(p.done)} of ${formatBytes(total)}',
                    key: const ValueKey('tv-progress-text'),
                    style: OmniText.captionOf(context),
                  ),
                ),
                if (onCancel != null)
                  TextButton(
                    key: const ValueKey('tv-progress-cancel'),
                    onPressed: onCancel,
                    child: const Text('Stop after this file'),
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

String progressLabel(String op) => switch (op) {
  TvCalls.install || 'install' || 'push' => 'Installing',
  TvCalls.filesDownload || 'download' || 'recv' => 'Downloading',
  TvCalls.filesUpload || 'upload' || 'send' => 'Uploading',
  TvCalls.filesCopy || 'copy' => 'Copying',
  TvCalls.filesMove || 'move' => 'Moving',
  TvCalls.filesDelete || 'delete' => 'Deleting',
  _ => 'Working',
};

/// A list that failed to load: the template's error banner, with what
/// could not be read from which device ([noun] is "TV" or "phone").
class TvLoadError extends StatelessWidget {
  const TvLoadError({
    super.key,
    required this.what,
    required this.reason,
    required this.noun,
    this.onRetry,
  });

  /// "The apps", "The settings": what could not be read.
  final String what;
  final String reason;
  final String noun;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: OmniSpace.md),
    child: OmniErrorBanner(
      '$what could not be read from the $noun: $reason',
      onRetry: onRetry,
    ),
  );
}

/// Asks for one line of text (or a few with [multiline]) in a sheet,
/// null when the user cancels. The keys `ask-text` and `ask-text-ok` are
/// the field and the action.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  required String action,
  String? Function(String text)? validate,
  bool multiline = false,
}) => SheetTemplate.show<String>(
  context,
  builder: (_) => _TextSheet(
    title: title,
    label: label,
    initial: initial,
    action: action,
    validate: validate,
    multiline: multiline,
  ),
);

class _TextSheet extends StatefulWidget {
  const _TextSheet({
    required this.title,
    required this.label,
    required this.initial,
    required this.action,
    required this.validate,
    required this.multiline,
  });

  final String title;
  final String label;
  final String initial;
  final String action;
  final String? Function(String text)? validate;
  final bool multiline;

  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.validate?.call(_text.text);
    void save() => Navigator.of(context).pop(_text.text);
    return SheetTemplate(
      title: widget.title,
      primaryLabel: widget.action,
      primaryKey: const ValueKey('ask-text-ok'),
      onPrimary: error == null ? save : null,
      children: (context) => [
        OmniTextField(
          fieldKey: const ValueKey('ask-text'),
          label: widget.label,
          controller: _text,
          autofocus: true,
          kind: widget.multiline ? OmniFieldKind.multiline : OmniFieldKind.text,
          textInputAction: widget.multiline
              ? TextInputAction.newline
              : TextInputAction.done,
          onSubmitted: widget.multiline || error != null ? null : (_) => save(),
          error: error,
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}

/// Icons of the TV control centre that the design system does not name.
abstract final class TvIcons {
  static const mic = Symbols.mic_rounded;
  static const back = Symbols.arrow_back_rounded;
  static const menu = Symbols.menu_rounded;
  static const info = Symbols.info_rounded;
  static const volumeUp = Symbols.volume_up_rounded;
  static const volumeDown = Symbols.volume_down_rounded;
  static const volumeOff = Symbols.volume_off_rounded;
  static const previous = Symbols.skip_previous_rounded;
  static const playPause = Symbols.play_pause_rounded;
  static const next = Symbols.skip_next_rounded;
  static const rewind = Symbols.fast_rewind_rounded;
  static const stop = Symbols.stop_rounded;
  static const forward = Symbols.fast_forward_rounded;
  static const up = Symbols.keyboard_arrow_up_rounded;
  static const down = Symbols.keyboard_arrow_down_rounded;
  static const left = Symbols.keyboard_arrow_left_rounded;
  static const right = Symbols.keyboard_arrow_right_rounded;
  static const backspace = Symbols.backspace_rounded;
  static const enter = Symbols.keyboard_return_rounded;
  static const input = Symbols.input_rounded;
  static const guide = Symbols.calendar_view_week_rounded;
  static const captions = Symbols.closed_caption_rounded;
  static const sleep = Symbols.bedtime_rounded;
  static const wake = Symbols.wb_sunny_rounded;
  static const lastChannel = OmniIcons.history;
  static const recents = Symbols.view_carousel_rounded;
  static const send = Symbols.send_rounded;
  static const touchpad = Symbols.touch_app_rounded;
  static const dpad = Symbols.gamepad_rounded;
  static const numbers = Symbols.dialpad_rounded;
  static const keyboard = Symbols.keyboard_rounded;
  static const folder = Symbols.folder_rounded;
  static const video = Symbols.movie_rounded;
  static const image = Symbols.image_rounded;
  static const apk = Symbols.android_rounded;
  static const audio = Symbols.audio_file_rounded;
  static const archive = Symbols.folder_zip_rounded;
  static const text = Symbols.description_rounded;
  static const file = Symbols.draft_rounded;
  static const link = Symbols.link_rounded;
  static const copy = Symbols.content_copy_rounded;
  static const cut = Symbols.content_cut_rounded;
  static const download = Symbols.download_rounded;
  static const upload = Symbols.upload_rounded;
  static const rename = Symbols.drive_file_rename_outline_rounded;
  static const newFolder = Symbols.create_new_folder_rounded;
  static const paste = Symbols.content_paste_rounded;
  static const checked = Symbols.check_box_rounded;
  static const unchecked = Symbols.check_box_outline_blank_rounded;
  static const open = Symbols.play_arrow_rounded;
  static const forceStop = Symbols.stop_circle_rounded;
  static const cache = Symbols.cleaning_services_rounded;
  static const data = Symbols.delete_sweep_rounded;
  static const disable = Symbols.block_rounded;
  static const enable = Symbols.check_circle_rounded;
  static const history = OmniIcons.history;
  static const run = Symbols.play_arrow_rounded;
  static const clear = Symbols.clear_all_rounded;
}
