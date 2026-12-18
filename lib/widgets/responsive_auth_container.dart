import 'package:flutter/material.dart';

import '../utils/responsive.dart';

/// Centers and constrains page cards cleanly across Mobile, Tablet, and Web.
class ResponsiveAuthContainer extends StatelessWidget {
  const ResponsiveAuthContainer({
    super.key,
    required this.child,
    this.maxWidth = Responsive.maxAuthCardWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: Responsive.pagePadding(context),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Card(
              child: Padding(
                padding: EdgeInsets.all(Responsive.cardPadding(context)),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
