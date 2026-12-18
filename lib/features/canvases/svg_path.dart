import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show Offset;

/// Minimal SVG path-data parser → dart:ui [ui.Path], for `path` canvas
/// elements (boolean-merge results store an SVG `d` in local coordinates
/// 0..width, 0..height, same wire format as the web app).
///
/// Supported commands: M/m L/l H/h V/v C/c S/s Q/q T/t A/a Z/z. Elliptical
/// arcs (A) are approximated with cubic Béziers (standard endpoint→center
/// conversion), which is visually exact enough for merged-shape outlines —
/// the web renderer relies on the browser's native SVG arc handling.
///
/// No external SVG package is used (project constraint).

/// Parses [d] into a [ui.Path] with even-odd fill (matching the web's
/// `fillRule="evenodd"` on path elements). Coordinates are used as-is — the
/// caller renders the path in the element's own 0..width × 0..height space.
ui.Path parseSvgPath(String d) {
  final path = ui.Path()..fillType = ui.PathFillType.evenOdd;
  final tokens = _tokenize(d);
  var i = 0;

  Offset current = Offset.zero;
  Offset start = Offset.zero;
  Offset? lastControl; // for S/T reflection
  String lastCmd = '';
  String prevCmd = ''; // command before lastCmd (for S/T reflection)

  double num() {
    if (i >= tokens.length) return 0;
    // Malformed path data must not crash the painter — fall back to 0.
    final v = double.tryParse(tokens[i++]);
    return v ?? 0;
  }

  while (i < tokens.length) {
    final cmd = tokens[i];
    final isCmd = _isCommand(cmd);
    if (!isCmd) {
      // Repeated parameters without a new command letter repeat the previous
      // command (with implicit lineto after moveto, per SVG spec).
      if (lastCmd == 'M') {
        lastCmd = 'L';
      } else if (lastCmd == 'm') {
        lastCmd = 'l';
      }
    } else {
      prevCmd = lastCmd;
      lastCmd = cmd;
      i++;
    }
    final upper = lastCmd.toUpperCase();
    final relative = lastCmd != upper;

    switch (upper) {
      case 'M':
        final x = num(), y = num();
        current = relative ? current.translate(x, y) : Offset(x, y);
        start = current;
        lastControl = null;
        path.moveTo(current.dx, current.dy);
      case 'L':
        final x = num(), y = num();
        current = relative ? current.translate(x, y) : Offset(x, y);
        lastControl = null;
        path.lineTo(current.dx, current.dy);
      case 'H':
        final x = num();
        current = Offset(relative ? current.dx + x : x, current.dy);
        lastControl = null;
        path.lineTo(current.dx, current.dy);
      case 'V':
        final y = num();
        current = Offset(current.dx, relative ? current.dy + y : y);
        lastControl = null;
        path.lineTo(current.dx, current.dy);
      case 'C':
        final x1 = num(), y1 = num(), x2 = num(), y2 = num(), x = num(), y = num();
        final c1 = relative
            ? current.translate(x1, y1)
            : Offset(x1, y1);
        final c2 = relative
            ? current.translate(x2, y2)
            : Offset(x2, y2);
        final end = relative ? current.translate(x, y) : Offset(x, y);
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
        lastControl = c2;
        current = end;
      case 'S':
        final x2 = num(), y2 = num(), x = num(), y = num();
        final c2 = relative
            ? current.translate(x2, y2)
            : Offset(x2, y2);
        final end = relative ? current.translate(x, y) : Offset(x, y);
        // Reflection of the previous cubic control point around `current`
        // (only after C/c/S/s per the SVG spec).
        final Offset c1;
        final prevUpper = prevCmd.toUpperCase();
        if (lastControl != null && (prevUpper == 'C' || prevUpper == 'S')) {
          c1 = current * 2 - lastControl!;
        } else {
          c1 = current;
        }
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
        lastControl = c2;
        current = end;
      case 'Q':
        final x1 = num(), y1 = num(), x = num(), y = num();
        final c = relative ? current.translate(x1, y1) : Offset(x1, y1);
        final end = relative ? current.translate(x, y) : Offset(x, y);
        path.quadraticBezierTo(c.dx, c.dy, end.dx, end.dy);
        lastControl = c;
        current = end;
      case 'T':
        final x = num(), y = num();
        final end = relative ? current.translate(x, y) : Offset(x, y);
        final Offset c;
        final prevUpper = prevCmd.toUpperCase();
        if (lastControl != null && (prevUpper == 'Q' || prevUpper == 'T')) {
          c = current * 2 - lastControl!;
        } else {
          c = current;
        }
        path.quadraticBezierTo(c.dx, c.dy, end.dx, end.dy);
        lastControl = c;
        current = end;
      case 'A':
        final rx = num(), ry = num(), rot = num(), laf = num(), sf = num();
        final x = num(), y = num();
        final end = relative ? current.translate(x, y) : Offset(x, y);
        _arcToCubics(path, current, end, rx, ry, rot, laf != 0, sf != 0);
        lastControl = null;
        current = end;
      case 'Z':
        path.close();
        current = start;
        lastControl = null;
      default:
        // Unknown command letter — skip it defensively.
        i++;
    }
  }
  return path;
}

bool _isCommand(String s) =>
    s.length == 1 && 'MmLlHhVvCcSsQqTtAaZz'.contains(s);

/// Splits path data into command letters and numeric tokens (including
/// exponents and signs, e.g. `1e-3`, `-.5`, `+2`). Commas/whitespace are
/// separators.
List<String> _tokenize(String d) {
  final out = <String>[];
  var i = 0;
  final n = d.length;
  while (i < n) {
    final c = d[i];
    if (c == ' ' || c == ',' || c == '\t' || c == '\n' || c == '\r') {
      i++;
      continue;
    }
    if (_isCommand(c)) {
      out.add(c);
      i++;
      continue;
    }
    // Number: optional sign, digits, optional fraction/exponent. Also allow
    // implicit separators like "10-20" (minus starts a new number).
    final sb = StringBuffer();
    if (c == '-' || c == '+') {
      sb.write(c);
      i++;
    }
    var seenDigit = false;
    while (i < n && _isDigit(d[i])) {
      sb.write(d[i]);
      i++;
      seenDigit = true;
    }
    if (i < n && d[i] == '.') {
      sb.write('.');
      i++;
      while (i < n && _isDigit(d[i])) {
        sb.write(d[i]);
        i++;
        seenDigit = true;
      }
    }
    if (seenDigit && i < n && (d[i] == 'e' || d[i] == 'E')) {
      sb.write(d[i]);
      i++;
      if (i < n && (d[i] == '-' || d[i] == '+')) {
        sb.write(d[i]);
        i++;
      }
      while (i < n && _isDigit(d[i])) {
        sb.write(d[i]);
        i++;
      }
    }
    if (sb.isEmpty || sb.toString() == '-' || sb.toString() == '+') {
      // Stray character — skip.
      i++;
      continue;
    }
    out.add(sb.toString());
  }
  return out;
}

bool _isDigit(String c) => c.codeUnitAt(0) ^ 0x30 <= 9;

/// Converts an SVG elliptical arc to one or more cubic Bézier segments
/// (endpoint → center parameterization), appending them to [path] from
/// [from] to [to].
void _arcToCubics(
  ui.Path path,
  Offset from,
  Offset to,
  double rxIn,
  double ryIn,
  double angleDeg,
  bool largeArc,
  bool sweep,
) {
  if (from == to) return;
  final rx = rxIn.abs();
  final ry = ryIn.abs();
  if (rx == 0 || ry == 0) {
    path.lineTo(to.dx, to.dy);
    return;
  }
  final phi = angleDeg * math.pi / 180.0;
  final cosP = math.cos(phi);
  final sinP = math.sin(phi);

  // Step 1: endpoint to center parameterization.
  final dx = (from.dx - to.dx) / 2;
  final dy = (from.dy - to.dy) / 2;
  final x1p = cosP * dx + sinP * dy;
  final y1p = -sinP * dx + cosP * dy;

  var rx2 = rx * rx;
  var ry2 = ry * ry;
  final x1p2 = x1p * x1p;
  final y1p2 = y1p * y1p;

  // Correct out-of-range radii.
  final lambda = x1p2 / rx2 + y1p2 / ry2;
  if (lambda > 1) {
    final s = math.sqrt(lambda);
    rx2 = (s * rx) * (s * rx);
    ry2 = (s * ry) * (s * ry);
  }

  final numSign = (largeArc == sweep) ? -1.0 : 1.0;
  final coef = numSign *
      math.sqrt((((rx2 * ry2) - (rx2 * y1p2) - (ry2 * x1p2)) /
              ((rx2 * y1p2) + (ry2 * x1p2)))
          .clamp(0.0, double.infinity));
  final cxp = coef * ((rx * y1p) / ry);
  final cyp = coef * -((ry * x1p) / rx);

  final cx = cosP * cxp - sinP * cyp + (from.dx + to.dx) / 2;
  final cy = sinP * cxp + cosP * cyp + (from.dy + to.dy) / 2;

  // Step 2: center to parameterization (start angle + signed sweep).
  final ux = (x1p - cxp) / rx;
  final uy = (y1p - cyp) / ry;
  final vx = (-x1p - cxp) / rx;
  final vy = (-y1p - cyp) / ry;
  final n1 = math.sqrt(ux * ux + uy * uy);
  final angle1 = n1 == 0 ? 0.0 : math.acos((ux / n1).clamp(-1.0, 1.0));
  final cross = ux * vy - uy * vx;
  final dot = ux * vx + uy * vy;
  var angleDelta = math.atan2(cross, dot);
  if (!sweep && angleDelta > 0) {
    angleDelta -= 2 * math.pi;
  } else if (sweep && angleDelta < 0) {
    angleDelta += 2 * math.pi;
  }

  // Split into segments of at most 90°.
  final segs = (angleDelta.abs() / (math.pi / 2)).ceil();
  final delta = angleDelta / segs;
  var t1 = angle1;
  for (var s = 0; s < segs; s++) {
    final t2 = t1 + delta;
    _arcSegmentToCubic(path, cx, cy, rx, ry, cosP, sinP, t1, t2);
    t1 = t2;
  }
}

/// One ≤90° elliptical arc segment → cubic Bézier.
void _arcSegmentToCubic(
  ui.Path path,
  double cx,
  double cy,
  double rx,
  double ry,
  double cosP,
  double sinP,
  double t1,
  double t2,
) {
  // End points in the rotated ellipse frame.
  final e1x = cx + rx * math.cos(t1) * cosP - ry * math.sin(t1) * sinP;
  final e1y = cy + rx * math.cos(t1) * sinP + ry * math.sin(t1) * cosP;
  final e2x = cx + rx * math.cos(t2) * cosP - ry * math.sin(t2) * sinP;
  final e2y = cy + rx * math.cos(t2) * sinP + ry * math.sin(t2) * cosP;

  // Tangent-derived control handles (kappa approximation).
  final d1x = -rx * math.sin(t1) * cosP - ry * math.cos(t1) * sinP;
  final d1y = -rx * math.sin(t1) * sinP + ry * math.cos(t1) * cosP;
  final d2x = -rx * math.sin(t2) * cosP - ry * math.cos(t2) * sinP;
  final d2y = -rx * math.sin(t2) * sinP + ry * math.cos(t2) * cosP;

  final k = (4 / 3) * (1 - math.cos((t2 - t1) / 2)) / math.sin((t2 - t1) / 2);
  path.cubicTo(
    e1x + k * d1x,
    e1y + k * d1y,
    e2x - k * d2x,
    e2y - k * d2y,
    e2x,
    e2y,
  );
}
