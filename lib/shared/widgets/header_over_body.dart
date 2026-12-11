import 'package:flutter/widgets.dart';

/// A header above a scrolling body, laid out like a Column but painted the
/// other way round: the header paints last, so the shadows of its raised
/// buttons and pills fall over the body instead of being cut off where the
/// body begins.
class HeaderOverBody extends StatelessWidget {
  final Widget header;
  final Widget body;

  const HeaderOverBody({super.key, required this.header, required this.body});

  @override
  Widget build(BuildContext context) {
    return CustomMultiChildLayout(
      delegate: _HeaderOverBodyLayout(),
      children: [
        LayoutId(id: _HeaderOverBodyLayout.body, child: body),
        LayoutId(id: _HeaderOverBodyLayout.header, child: header),
      ],
    );
  }
}

class _HeaderOverBodyLayout extends MultiChildLayoutDelegate {
  static const header = 'header';
  static const body = 'body';

  @override
  void performLayout(Size size) {
    // Unbounded height, as a Column gives its non-flex children, so the
    // header takes only the height of its content. With a height limit, a
    // header built from a Column fills it and leaves the body no room.
    final headerSize = layoutChild(
      header,
      BoxConstraints(minWidth: size.width, maxWidth: size.width),
    );
    positionChild(header, Offset.zero);
    final bodyHeight = (size.height - headerSize.height).clamp(
      0.0,
      size.height,
    );
    layoutChild(body, BoxConstraints.tight(Size(size.width, bodyHeight)));
    positionChild(body, Offset(0, headerSize.height));
  }

  @override
  bool shouldRelayout(_HeaderOverBodyLayout oldDelegate) => false;
}
