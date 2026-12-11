import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dream/core/theme/app_colors.dart';
import 'package:dream/features/agents/presentation/widgets/agent_sparkline.dart';

import 'agents_harness.dart';

void main() {
  Future<AgentSparklinePainter?> painterFor(
    WidgetTester tester,
    List<double>? curve,
  ) async {
    await pumpAgents(
      tester,
      Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            child: AgentSparkline(curve: curve, height: 68),
          ),
        ),
      ),
    );
    final paints = find.descendant(
      of: find.byType(AgentSparkline),
      matching: find.byType(CustomPaint),
    );
    if (paints.evaluate().isEmpty) return null;
    return tester.widget<CustomPaint>(paints.first).painter
        as AgentSparklinePainter?;
  }

  testWidgets('draws the curve at its height, green when it ends up', (
    tester,
  ) async {
    final painter = await painterFor(tester, const [0, 12, 8, 30, 21, 44]);
    expect(painter, isNotNull);
    expect(painter!.color, AppColors.bullish);
    expect(painter.points.last, 44);
    expect(tester.getSize(find.byType(AgentSparkline)).height, 68);
    expect(tester.takeException(), isNull);
  });

  testWidgets('red when it ends down, even after a high', (tester) async {
    final painter = await painterFor(tester, const [0, 40, 25, -3.5]);
    expect(painter!.color, AppColors.bearish);
  });

  testWidgets('a flat curve draws without dividing by zero', (tester) async {
    final painter = await painterFor(tester, const [0, 0, 0]);
    expect(painter, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no curve or one point draws nothing', (tester) async {
    expect(await painterFor(tester, null), isNull);
    expect(tester.getSize(find.byType(AgentSparkline)).height, 0);
    expect(await painterFor(tester, const [5]), isNull);
    expect(await painterFor(tester, const []), isNull);
    expect(tester.takeException(), isNull);
  });
}
