import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Custom-drawn context-menu icon set for the deck editor (vector-painted,
/// monochrome, crisp at any size). Iconography follows the conventions of
/// PowerPoint / Figma / Sketch:
///
///  - layer order: stacked rectangles + direction arrow (filled target
///    layer distinguishes "to front"/"to back" from "forward"/"backward");
///  - boolean ops: filled silhouette of the RESULT shape (union = merged
///    outline, subtract = bottom minus top, intersect = lens only,
///    combine = both minus the overlap);
///  - group/ungroup: squares inside / outside a dashed selection box;
///  - lock/unlock: padlock with closed / open shackle;
///  - duplicate: copy icon (full rect + back L); delete: trash can.
enum MenuIconKind {
  group,
  ungroup,
  lock,
  unlock,
  bringForward,
  bringToFront,
  sendBackward,
  sendToBack,
  union,
  combine,
  subtract,
  intersect,
  duplicate,
  delete,
  arrange,
  merge,
}

class MenuIcon extends StatelessWidget {
  const MenuIcon(this.kind, {super.key, this.size = 16, this.color});

  final MenuIconKind kind;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _MenuIconPainter(
          kind,
          color ?? Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _MenuIconPainter extends CustomPainter {
  _MenuIconPainter(this.kind, this.color);

  final MenuIconKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final u = s.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.1, u * 0.085)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    // Boolean-op circles (two overlapping discs).
    Path circles() => Path()
      ..addOval(Rect.fromLTWH(u * 0.10, u * 0.24, u * 0.52, u * 0.52))
      ..addOval(Rect.fromLTWH(u * 0.38, u * 0.24, u * 0.52, u * 0.52));

    switch (kind) {
      // ---------------------------------------------------------- arrange
      case MenuIconKind.arrange:
        for (final y in [0.10, 0.38, 0.66]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(u * 0.14, u * y, u * 0.72, u * 0.24),
              Radius.circular(u * 0.06),
            ),
            stroke,
          );
        }
      case MenuIconKind.bringForward:
      case MenuIconKind.bringToFront:
      case MenuIconKind.sendBackward:
      case MenuIconKind.sendToBack:
        _layerRects(canvas, u, stroke, fill, kind);
        final front = kind == MenuIconKind.bringToFront;
        final toBack = kind == MenuIconKind.sendToBack;
        if (front) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(u * 0.36, u * 0.16, u * 0.44, u * 0.44),
              Radius.circular(u * 0.06),
            ),
            fill,
          );
        } else if (toBack) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(u * 0.08, u * 0.36, u * 0.44, u * 0.44),
              Radius.circular(u * 0.06),
            ),
            fill,
          );
        }
        _arrow(canvas, u, stroke,
          x: 0.90, from: front ? 0.70 : 0.26, to: front ? 0.26 : 0.70);
      // ------------------------------------------------------------- merge
      case MenuIconKind.merge:
        canvas.drawOval(
            Rect.fromLTWH(u * 0.10, u * 0.24, u * 0.52, u * 0.52), stroke);
        canvas.drawOval(
            Rect.fromLTWH(u * 0.38, u * 0.24, u * 0.52, u * 0.52), stroke);
      case MenuIconKind.union:
        // Filling both ovals as one path yields the merged silhouette.
        canvas.drawPath(circles(), fill);
      case MenuIconKind.combine:
        final a = Path()
          ..addOval(Rect.fromLTWH(u * 0.10, u * 0.24, u * 0.52, u * 0.52));
        final b = Path()
          ..addOval(Rect.fromLTWH(u * 0.38, u * 0.24, u * 0.52, u * 0.52));
        final merged = Path.combine(PathOperation.union, a, b);
        final overlap = Path.combine(PathOperation.intersect, a, b);
        canvas.drawPath(
            Path.combine(PathOperation.difference, merged, overlap), fill);
      case MenuIconKind.subtract:
        final a = Path()
          ..addOval(Rect.fromLTWH(u * 0.10, u * 0.24, u * 0.52, u * 0.52));
        final b = Path()
          ..addOval(Rect.fromLTWH(u * 0.38, u * 0.24, u * 0.52, u * 0.52));
        canvas.drawPath(Path.combine(PathOperation.difference, a, b), fill);
      case MenuIconKind.intersect:
        final a = Path()
          ..addOval(Rect.fromLTWH(u * 0.10, u * 0.24, u * 0.52, u * 0.52));
        final b = Path()
          ..addOval(Rect.fromLTWH(u * 0.38, u * 0.24, u * 0.52, u * 0.52));
        canvas.drawPath(Path.combine(PathOperation.intersect, a, b), fill);
      // ------------------------------------------------------ group/lock
      case MenuIconKind.group:
        for (final p in [
          const Offset(0.16, 0.16),
          const Offset(0.62, 0.16),
          const Offset(0.16, 0.62),
        ]) {
          canvas.drawRect(
            Rect.fromLTWH(u * p.dx, u * p.dy, u * 0.22, u * 0.22),
            fill,
          );
        }
        _dashedRect(canvas, u, stroke);
      case MenuIconKind.ungroup:
        for (final p in [
          const Offset(0.08, 0.10),
          const Offset(0.62, 0.28),
          const Offset(0.30, 0.62),
        ]) {
          canvas.drawRect(
            Rect.fromLTWH(u * p.dx, u * p.dy, u * 0.22, u * 0.22),
            fill,
          );
        }
      case MenuIconKind.lock:
      case MenuIconKind.unlock:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(u * 0.24, u * 0.44, u * 0.52, u * 0.42),
            Radius.circular(u * 0.08),
          ),
          stroke,
        );
        if (kind == MenuIconKind.lock) {
          canvas.drawArc(
            Rect.fromLTWH(u * 0.34, u * 0.16, u * 0.32, u * 0.36),
            math.pi,
            math.pi,
            false,
            stroke,
          );
        } else {
          // Open shackle: arc lifted off to the right side.
          canvas.drawArc(
            Rect.fromLTWH(u * 0.40, u * 0.08, u * 0.32, u * 0.36),
            math.pi * 0.9,
            math.pi * 0.8,
            false,
            stroke,
          );
        }
      // ------------------------------------------------- duplicate/delete
      case MenuIconKind.duplicate:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(u * 0.30, u * 0.30, u * 0.54, u * 0.54),
            Radius.circular(u * 0.06),
          ),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(u * 0.16, u * 0.72)
            ..lineTo(u * 0.16, u * 0.16)
            ..lineTo(u * 0.72, u * 0.16),
          stroke,
        );
      case MenuIconKind.delete:
        canvas.drawLine(
            Offset(u * 0.14, u * 0.30), Offset(u * 0.86, u * 0.30), stroke);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(u * 0.38, u * 0.12, u * 0.24, u * 0.18),
            Radius.circular(u * 0.05),
          ),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(u * 0.22, u * 0.30)
            ..lineTo(u * 0.30, u * 0.86)
            ..lineTo(u * 0.70, u * 0.86)
            ..lineTo(u * 0.78, u * 0.30),
          stroke,
        );
        canvas.drawLine(
            Offset(u * 0.42, u * 0.42), Offset(u * 0.42, u * 0.74), stroke);
        canvas.drawLine(
            Offset(u * 0.58, u * 0.42), Offset(u * 0.58, u * 0.74), stroke);
    }
  }

  /// Two overlapping rounded rects (back + front) for layer-order icons.
  void _layerRects(Canvas canvas, double u, Paint stroke, Paint fill,
      MenuIconKind kind) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(u * 0.08, u * 0.36, u * 0.44, u * 0.44),
        Radius.circular(u * 0.06),
      ),
      stroke,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(u * 0.36, u * 0.16, u * 0.44, u * 0.44),
        Radius.circular(u * 0.06),
      ),
      stroke,
    );
  }

  /// Vertical arrow at x (fractions), from y1 to y2 with an arrow head.
  void _arrow(Canvas canvas, double u, Paint stroke,
      {required double x, required double from, required double to}) {
    canvas.drawLine(
        Offset(u * x, u * from), Offset(u * x, u * to), stroke);
    final dir = to < from ? -1.0 : 1.0;
    canvas.drawLine(Offset(u * x, u * to),
        Offset(u * (x - 0.10), u * (to + dir * 0.14)), stroke);
    canvas.drawLine(Offset(u * x, u * to),
        Offset(u * (x + 0.10), u * (to + dir * 0.14)), stroke);
  }

  void _dashedRect(Canvas canvas, double u, Paint stroke) {
    const dash = 0.12, gap = 0.08;
    void edge(Offset a, Offset b) {
      final len = (b - a).distance;
      final dir = Offset((b.dx - a.dx) / len, (b.dy - a.dy) / len);
      var t = 0.0;
      while (t < len) {
        final end = math.min(t + dash * u, len);
        canvas.drawLine(
          a + dir * t,
          a + dir * end,
          stroke,
        );
        t = end + gap * u;
      }
    }
    final l = u * 0.06, r = u * 0.94, t = u * 0.06, b = u * 0.94;
    edge(Offset(l, t), Offset(r, t));
    edge(Offset(r, t), Offset(r, b));
    edge(Offset(r, b), Offset(l, b));
    edge(Offset(l, b), Offset(l, t));
  }

  @override
  bool shouldRepaint(covariant _MenuIconPainter old) =>
      old.kind != kind || old.color != color;
}
