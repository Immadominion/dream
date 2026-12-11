import 'package:dream/shared/widgets/header_over_body.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A header built from a plain Column (MainAxisSize.max) must take only the
  // height of its content and leave the rest to the body. On 11 Dec the body
  // got zero height on device and every tab drew blank.
  testWidgets('a Column header leaves the body the remaining height', (
    tester,
  ) async {
    const bodyKey = Key('body');
    const headerKey = Key('header');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 400,
            height: 500,
            child: HeaderOverBody(
              header: const Column(
                key: headerKey,
                children: [SizedBox(height: 120)],
              ),
              body: const SizedBox.expand(key: bodyKey),
            ),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(headerKey)).height, 120);
    expect(tester.getSize(find.byKey(bodyKey)), const Size(400, 380));
    expect(
      tester.getTopLeft(find.byKey(bodyKey)).dy -
          tester.getTopLeft(find.byKey(headerKey)).dy,
      120,
    );
  });

  testWidgets('the header paints after the body', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: HeaderOverBody(
          header: SizedBox(height: 50, child: Text('header')),
          body: Text('body'),
        ),
      ),
    );
    final layout = tester.widget<CustomMultiChildLayout>(
      find.byType(CustomMultiChildLayout),
    );
    final ids = layout.children.map((c) => (c as LayoutId).id).toList();
    expect(ids.last, 'header');
  });
}
