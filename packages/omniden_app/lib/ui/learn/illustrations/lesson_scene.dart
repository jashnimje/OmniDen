/// A lesson scene in its card: the drawing, the values it reads, a control
/// for each live value, and a sentence for a screen reader. What it shows
/// comes from the engine's `lessonSceneModel`, a pure function the app
/// imports, so a slider answers at once; a timing scene's pin history comes
/// from `learn.trace`, a run of the lesson in the simulator.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:omniden_engine/omniden_engine.dart';
import 'package:omniden_sim/omniden_sim.dart'
    show formatSi, parseSi, logScale, sliderPosition, sliderValue;

import '../../../api/learn_calls.dart';
import '../../../state/providers.dart';
import '../../design/design.dart';
import '../code_view.dart' show codeStyle;
import 'pinout_card.dart';
import 'scene_canvas.dart';

/// How long a scene plays when it is drawn, or Play is pressed.
const sceneRun = Duration(seconds: 8);

/// What a lesson's scenes draw from: its board, its circuit and its id,
/// put round the lesson page so every scene line in its text finds them.
class LessonSceneScope extends InheritedWidget {
  const LessonSceneScope({
    super.key,
    required this.lesson,
    required this.board,
    required this.circuit,
    required super.child,
  });

  final String lesson;
  final String board;
  final String circuit;

  static LessonSceneScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LessonSceneScope>();

  @override
  bool updateShouldNotify(LessonSceneScope old) =>
      old.lesson != lesson || old.board != board || old.circuit != circuit;
}

/// What a scene drawn from the lesson's run gets from `learn.trace`: the
/// pin history, an SPI byte, LED frames or the GATT table. The key is the
/// lesson and the engine's ask as JSON, so equal asks share one run.
final lessonTraceProvider = FutureProvider.autoDispose
    .family<Json, ({String id, String ask})>((ref, key) async {
      final r = await ref
          .read(engineClientProvider)
          .call(
            LearnCalls.trace,
            LearnCalls.sceneTraceArgs(
              key.id,
              (jsonDecode(key.ask) as Map).cast<String, Object?>(),
            ),
          );
      if (r['ok'] != true) throw StateError(errorMessage(r));
      return r;
    });

/// One scene line, drawn. [line] is the `### Scene:` line as the lesson
/// wrote it.
class LessonSceneView extends ConsumerStatefulWidget {
  const LessonSceneView({super.key, required this.line, this.index = 0});

  final String line;

  /// Its place among the scenes of its section, for keys.
  final int index;

  @override
  ConsumerState<LessonSceneView> createState() => _LessonSceneViewState();
}

class _LessonSceneViewState extends ConsumerState<LessonSceneView>
    with SingleTickerProviderStateMixin {
  /// The values the learner set with the controls.
  final _values = <String, Object?>{};
  late final _clock = AnimationController(vsync: this, duration: sceneRun)
    ..addStatusListener((_) {
      if (mounted) setState(() {});
    });

  /// Whether the scene has played once since it was built.
  var _played = false;

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _set(String name, Object? value) =>
      setState(() => _values[name] = value);

  @override
  Widget build(BuildContext context) {
    final spec = parseLessonSceneLine(widget.line);
    final scope = LessonSceneScope.of(context);
    final palette = OmniPalette.of(context);
    if (spec == null || !lessonSceneKinds.containsKey(spec.kind)) {
      return Text(
        'This drawing could not be read: ${widget.line}',
        style: OmniText.captionOf(context),
      );
    }
    Json? trace;
    Object? traceError;
    final ask = scope == null
        ? null
        : lessonSceneTraceArgs(
            spec,
            board: scope.board,
            circuit: scope.circuit,
          );
    if (ask != null) {
      final t = ref.watch(
        lessonTraceProvider((id: scope!.lesson, ask: jsonEncode(ask))),
      );
      trace = t.value;
      traceError = t.error;
    }
    final m = lessonSceneModel(
      spec,
      board: scope?.board ?? 'uno',
      circuit: scope?.circuit,
      values: _values,
      lessonTrace: trace,
    );
    final kind = spec.kind;
    final reduced = OmniMotion.reduced(context);
    final moves = m['animated'] == true && !reduced;
    if (reduced && _clock.isAnimating) _clock.stop();
    // A scene plays once when it is first drawn, for a few seconds, then
    // rests on its still. Play runs it again; nothing moves for ever.
    if (moves && !_played) {
      _played = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _clock.forward(from: 0);
      });
    }
    final animated = moves && _clock.isAnimating;
    final describe = '${m['describe']}';
    final readouts = [
      for (final r in m['readouts'] as List? ?? const [])
        (r as Map).cast<String, Object?>(),
    ];
    final controls = [
      for (final c in m['controls'] as List? ?? const [])
        (c as Map).cast<String, Object?>(),
    ];
    final ink = SceneInk(
      palette,
      MediaQuery.textScalerOf(context),
      base: DefaultTextStyle.of(context).style,
    );
    Widget drawing;
    if (kind == 'pinout') {
      drawing = PinoutCard(model: m);
    } else if (m['pending'] == true) {
      drawing = Padding(
        padding: OmniInset.card,
        child: Text(
          traceError == null
              ? 'Running the lesson in the simulator to draw it…'
              : 'The lesson did not run: $traceError',
          key: ValueKey('scene-pending-$kind'),
          style: OmniText.captionOf(context),
        ),
      );
    } else {
      drawing = LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final height = sceneHeight(m, width, ink);
          final size = Size(width, height);
          Widget paint(double? phase) => CustomPaint(
            key: ValueKey('scene-paint-$kind'),
            size: size,
            painter: scenePainter(m, ink, phase),
          );
          Widget canvas = animated
              ? AnimatedBuilder(
                  animation: _clock,
                  builder: (_, _) =>
                      paint(_clock.value * sceneRun.inMilliseconds / 1000),
                )
              : paint(null);
          if (kind == 'breadboard') {
            canvas = GestureDetector(
              onTapUp: (d) {
                final hole = breadboardHoleAt(m, size, d.localPosition);
                if (hole != null) _set('hole', hole);
              },
              child: canvas,
            );
          }
          return SizedBox(width: width, height: height, child: canvas);
        },
      );
    }
    return Container(
      key: ValueKey('scene-$kind-${widget.index}'),
      decoration: OmniDepth.surface(
        color: palette.raised,
        radius: BorderRadius.circular(OmniRadii.field),
      ),
      padding: OmniInset.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    '${m['title']}',
                    style: OmniText.bodyStrong.copyWith(color: palette.text),
                  ),
                ),
              ),
              if (moves)
                OmniIconAction(
                  key: ValueKey('scene-play-$kind'),
                  icon: _clock.isAnimating
                      ? Symbols.pause_rounded
                      : OmniIcons.play,
                  label: _clock.isAnimating
                      ? 'Pause the drawing'
                      : 'Play the drawing',
                  onPressed: () => _clock.isAnimating
                      ? _clock.stop()
                      : _clock.forward(from: 0),
                ),
            ],
          ),
          const SizedBox(height: OmniGap.inline),
          Semantics(
            key: ValueKey('scene-canvas-$kind'),
            container: true,
            image: true,
            liveRegion: true,
            label: describe,
            child: ExcludeSemantics(child: drawing),
          ),
          if (readouts.isNotEmpty) ...[
            const SizedBox(height: OmniGap.item),
            ExcludeSemantics(
              child: Wrap(
                spacing: OmniGap.inline,
                runSpacing: OmniGap.inline,
                children: [
                  for (final (i, r) in readouts.indexed)
                    _Readout(
                      key: ValueKey('scene-readout-$kind-$i'),
                      label: '${r['label']}',
                      value: '${r['text']}',
                      tone: r['tone'] as String?,
                    ),
                ],
              ),
            ),
          ],
          if (m['sum'] case final String sum) ...[
            const SizedBox(height: OmniGap.inline),
            Text(
              sum,
              key: ValueKey('scene-sum-$kind'),
              style: codeStyle(context).copyWith(color: palette.text),
            ),
          ],
          for (final c in controls)
            if (_control(c, kind) case final w?) ...[
              const SizedBox(height: OmniGap.inline),
              w,
            ],
        ],
      ),
    );
  }

  Widget? _control(Json c, String kind) {
    final name = '${c['name']}';
    final label = '${c['label']}';
    final key = ValueKey('scene-control-$kind-$name');
    switch (c['type']) {
      case 'flag':
        final on = const {'yes', 'true'}.contains('${c['value']}');
        return OmniSwitchRow(
          key: key,
          title: label,
          value: on,
          onChanged: (v) => _set(name, v ? 'yes' : 'no'),
        );
      case 'choice':
        final choices = [for (final x in c['choices'] as List) '$x'];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: OmniText.captionOf(context)),
            const SizedBox(height: OmniGap.text),
            OmniSegmented<String>(
              key: key,
              segments: [for (final x in choices) OmniSegment(x, x)],
              selected: '${c['value']}',
              onChanged: (v) => _set(name, v),
            ),
          ],
        );
      case 'number':
        final min = (c['min'] as num).toDouble();
        final max = (c['max'] as num).toDouble();
        final value = (parseSi('${c['value']}') ?? min).toDouble();
        final log = logScale(min, max);
        final unit = c['unit'] as String?;
        String show(num v) => unit == '%'
            ? '${v.round()} %'
            : formatSi(v, unit == 'Ohm' ? ' Ohm' : unit).replaceAll('  ', ' ');
        return OmniLabelledSlider(
          key: key,
          label: label,
          min: log ? 0 : min,
          max: log ? 1 : max,
          value: log ? sliderPosition(value, min, max) : value.clamp(min, max),
          format: (p) => show(log ? sliderValue(p, min, max) : p),
          onChanged: (p) => _set(
            name,
            '${log ? sliderValue(p, min, max) : _round(p, max - min)}',
          ),
          onChangeEnd: (p) => _set(
            name,
            '${log ? sliderValue(p, min, max) : _round(p, max - min)}',
          ),
        );
    }
    return null;
  }

  num _round(double v, double span) =>
      span >= 20 ? v.round() : (v * 100).round() / 100;
}

class _Readout extends StatelessWidget {
  const _Readout({
    super.key,
    required this.label,
    required this.value,
    this.tone,
  });

  final String label;
  final String value;
  final String? tone;

  @override
  Widget build(BuildContext context) {
    final palette = OmniPalette.of(context);
    final (bg, fg) = switch (tone) {
      'bad' => (palette.badSoft, palette.bad),
      'warn' => (palette.warnSoft, palette.text),
      _ => (palette.card, palette.text),
    };
    return Container(
      decoration: OmniDepth.surface(
        color: bg,
        radius: BorderRadius.circular(OmniRadii.field),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: OmniSpace.sm,
        vertical: OmniSpace.xs,
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label  ',
              style: OmniText.labelSmall.copyWith(color: palette.muted),
            ),
            TextSpan(
              text: value,
              style: OmniText.label.copyWith(color: fg),
            ),
          ],
        ),
      ),
    );
  }
}
