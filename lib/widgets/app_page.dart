import 'package:flutter/material.dart';

import 'footer.dart';

/// Standard content page: scrollable content with the app footer at the
/// bottom, mirroring the web layout (content in document flow + Footer).
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.child,
    this.showFooter = true,
    this.maxContentWidth,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final bool showFooter;
  final double? maxContentWidth;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: padding,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxContentWidth ?? double.infinity,
              ),
              child: child,
            ),
          ),
        ),
        if (showFooter) const AppFooter(),
      ],
    );

    return ScrollConfiguration(
      behavior: const _NoGlowScrollBehavior(),
      child: SingleChildScrollView(
        padding: EdgeInsets.zero,
        child: content,
      ),
    );
  }
}

/// The web app hides scrollbars on some pages; keep Flutter subtle.
class _NoGlowScrollBehavior extends ScrollBehavior {
  const _NoGlowScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
      BuildContext context, Widget child, ScrollableDetails details) {
    return child;
  }
}
