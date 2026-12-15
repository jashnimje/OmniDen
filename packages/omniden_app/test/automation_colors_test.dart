import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/ui/automations/card_look.dart';
import 'package:omniden_app/ui/design/automation_look.dart';
import 'package:omniden_app/ui/design/design.dart';

void main() {
  test('every colour in the picker draws its own card colour', () {
    final cards = {
      for (final hex in AutomationLook.colors.keys)
        hex: automationCardColor(hex),
    };
    expect(
      cards.values.toSet(),
      hasLength(cards.length),
      reason: 'two picker colours drew the same card: $cards',
    );
  });

  test('orange and yellow are not the same card', () {
    expect(automationCardColor('#FB923C'), OmniCardColors.orange);
    expect(automationCardColor('#FACC15'), OmniCardColors.yellow);
    expect(automationCardColor('#facc15'), OmniCardColors.yellow);
  });

  test('white text reads on every card colour', () {
    for (final hex in AutomationLook.colors.keys) {
      expect(
        contrastRatio(automationCardColor(hex), OmniCardColors.onCard),
        greaterThanOrEqualTo(4.5),
        reason: hex,
      );
    }
  });
}
