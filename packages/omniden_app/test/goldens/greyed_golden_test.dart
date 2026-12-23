import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/learn/learn_data.dart';
import 'package:omniden_app/ui/learn/lesson_build.dart';

import '../fake_engine.dart';
import 'golden_harness.dart';

/// A control greyed from the engine's `catalog.support` answer, in the
/// light and the dark theme: an ESP32 lesson's Install button, with the
/// reason the engine gives under it.
void main() {
  setUpGoldens();

  for (final b in Brightness.values) {
    testWidgets('the lesson Build step on an ESP32, ${b.name}', (tester) async {
      final lesson = LessonView({
        'lesson': {
          'id': 'esp32-02',
          'title': 'PWM with LEDC',
          'board': 'esp32',
          'sections': const [
            {
              'title': 'Build',
              'markdown':
                  'Plug the ESP32 in with a data cable, then upload the '
                  'sketch and open the serial monitor at 115200.',
            },
          ],
          'install': {
            'ok': false,
            'why':
                'This lesson has no program built for the ESP32 DevKitC '
                'yet, so the app cannot put it on the board. Upload the '
                'sketch from a computer, as the steps above say.',
            'layer': 'lesson',
          },
        },
      });
      await pumpGoldenScreen(
        tester,
        FakeEngine(),
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: LessonBuildSection(lesson: lesson),
          ),
        ),
        size: const Size(412, 320),
        brightness: b,
        pushed: false,
      );
      await expectGolden('greyed/lesson-build-${b.name}');
    });
  }
}
