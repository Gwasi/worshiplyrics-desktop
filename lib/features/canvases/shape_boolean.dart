import 'dart:math' as math;
import 'dart:ui' show Offset;

import '../../models/canvas.dart';

/// Port of src/lib/shapeBoolean.ts — boolean merge (union / combine /
/// subtract / intersect) of shape & path elements into a [CanvasPathElement].
///
/// The web app uses the `polygon-clipping` npm package (Vatti algorithm).
/// No Dart equivalent package is available (project constraint: no new
/// packages), so this is a self-contained Greiner–Hormann clipping
/// implementation over polygon rings:
///
/// - Every input element is flattened to rings in absolute slide coordinates
///   (circles → 64-gon, rounded rects → 8-segment corners, path elements →
///   parsed `d` rings), exactly like the web's `shapeToMultiPoly`.
/// - Operations fold pairwise across the selection in document order, so
///   "subtract" removes the top shapes from the bottom one (web comment).
/// - Only proper crossings are handled; touching/collinear edges are skipped
///   (Greiner–Hormann degeneracy). When clipping bails out, [mergeElements]
///   returns null and the editor shows the same "Shapes do not overlap /
///   nothing left" toast the web shows for empty results.
///
/// Result rings are serialized back to an SVG `d` string (M/L/Z, 2 decimals)
/// in the merged element's local coordinates, matching the web wire format.
/// Multi-ring results (holes, disjoint parts) are emitted as several M…Z
/// rings; the renderer fills with even-odd, so holes work regardless of
/// winding.

enum BooleanOp { union, combine, subtract, intersect }

const booleanOps = <({BooleanOp value, String label})>[
  (value: BooleanOp.union, label: 'Union'),
  (value: BooleanOp.combine, label: 'Combine'),
  (value: BooleanOp.subtract, label: 'Subtract'),
  (value: BooleanOp.intersect, label: 'Intersect'),
];

const int _circleSteps = 64;
const int _cornerSteps = 8;

typedef Ring = List<Offset>;

// ---------------------------------------------------------------------------
// Geometry helpers
// ---------------------------------------------------------------------------

double _signedArea(Ring ring) {
  var a = 0.0;
  for (var i = 0; i < ring.length; i++) {
    final p = ring[i];
    final q = ring[(i + 1) % ring.length];
    a += p.dx * q.dy - q.dx * p.dy;
  }
  return a / 2;
}

/// Normalize winding so the shoelace area is positive; then the interior of
/// the ring lies to the LEFT of each edge direction (perp(d) = (-dy, dx)).
Ring _ensureCcw(Ring ring) {
  return _signedArea(ring) < 0 ? ring.reversed.toList() : List.of(ring);
}

bool _pointInRing(Offset p, Ring ring) {
  var inside = false;
  for (int i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final a = ring[i], b = ring[j];
    if ((a.dy > p.dy) != (b.dy > p.dy) &&
        p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}

double _cross(Offset u, Offset v) => u.dx * v.dy - u.dy * v.dx;

// ---------------------------------------------------------------------------
// Element → ring flattening (web shapeToMultiPoly / pathToMultiPoly)
// ---------------------------------------------------------------------------

/// Approximate a shape element as an absolute-coordinate ring.
Ring shapeToRing(CanvasShapeElement el) {
  final x = el.x, y = el.y, w = el.width, h = el.height;
  if (el.shape == ShapeKind.circle) {
    final cx = x + w / 2, cy = y + h / 2;
    final rx = w / 2, ry = h / 2;
    return [
      for (var i = 0; i < _circleSteps; i++)
        Offset(
          cx + rx * math.cos(i / _circleSteps * 2 * math.pi),
          cy + ry * math.sin(i / _circleSteps * 2 * math.pi),
        ),
    ];
  }
  if (el.shape == ShapeKind.roundedRectangle) {
    final r = math.min(el.radius ?? 24, math.min(w / 2, h / 2));
    final ring = <Offset>[];
    final corners = <(double, double, double)>[
      (x + w - r, y + h - r, 0),
      (x + r, y + h - r, math.pi / 2),
      (x + r, y + r, math.pi),
      (x + w - r, y + r, 3 * math.pi / 2),
    ];
    for (final (cx, cy, start) in corners) {
      for (var i = 0; i <= _cornerSteps; i++) {
        final a = start + (i / _cornerSteps) * (math.pi / 2);
        ring.add(Offset(cx + r * math.cos(a), cy + r * math.sin(a)));
      }
    }
    return ring;
  }
  return [
    Offset(x, y),
    Offset(x + w, y),
    Offset(x + w, y + h),
    Offset(x, y + h),
  ];
}

/// Parse the rings of a merged path element's `d` (web pathToMultiPoly —
/// merged output only contains M/L/Z commands).
List<Ring> pathToRings(CanvasPathElement el) {
  final rings = <Ring>[];
  for (final chunk in el.d.split('M').skip(1)) {
    final nums = chunk
        .replaceAll(RegExp(r'[ZzLl]'), ' ')
        .trim()
        .split(RegExp(r'[\s,]+'))
        .map(double.tryParse)
        .whereType<double>()
        .toList();
    final ring = <Offset>[];
    for (var i = 0; i + 1 < nums.length; i += 2) {
      ring.add(Offset(el.x + nums[i], el.y + nums[i + 1]));
    }
    if (ring.length >= 3) rings.add(ring);
  }
  return rings;
}

/// All rings of a mergeable element in absolute coordinates.
List<Ring> elementRings(CanvasElement el) {
  if (el is CanvasPathElement) return pathToRings(el);
  if (el is CanvasShapeElement) return [shapeToRing(el)];
  return const [];
}

// ---------------------------------------------------------------------------
// Greiner–Hormann core
// ---------------------------------------------------------------------------

class _V {
  _V(this.p);
  final Offset p;
  _V? next;
  _V? prev;
  bool isInter = false;

  /// True when THIS polygon's boundary enters the other polygon's interior
  /// at this intersection (the partner polygon exits — the two flags are
  /// complementary for a transversal crossing).
  bool entered = false;

  /// Portal partner: the same point in the other polygon's list.
  _V? link;
  bool visited = false;
}

class _Hit {
  _Hit(this.p, this.enteredA);
  final Offset p;
  final bool enteredA;
  bool get enteredB => !enteredA;
  _V? va;
  _V? vb;
}

/// One crossing stored per edge bucket with its parametric position along
/// that edge (used to splice vertices in boundary order).
class _EdgeHit {
  _EdgeHit(this.hit, this.t);
  final _Hit hit;
  final double t;
}

/// Traces one closed contour from [seed].
///
/// Hop rule at intersection vertices:
///  - union:      hop when [entered], keep direction (forward).
///  - intersect:  hop when NOT [entered] (exit vertices), forward.
///  - subtract / combine: hop when [entered] and TOGGLE direction each hop
///    (A-forward → B-backward → A-forward …; this traces A ∩ ¬B for
///    subtract, and both families for combine).
///
/// Marks visited vertices as it goes; returns null on degeneracy (broken
/// chain, runaway loop, or re-entering a completed contour).
Ring? _traceContour(
  _V seed,
  bool Function(bool entered) shouldHop,
  bool toggle,
) {
  final ring = <Offset>[];
  var cur = seed;
  var forward = true;
  const maxSteps = 8192;
  var steps = 0;
  while (true) {
    cur.visited = true;
    ring.add(cur.p);
    if (++steps > maxSteps) return null;
    if (cur.isInter && cur.link != null && shouldHop(cur.entered)) {
      cur = cur.link!;
      if (toggle) forward = !forward;
      continue;
    }
    final nxt = forward ? cur.next : cur.prev;
    if (nxt == null) return null;
    if (nxt == seed) break;
    if (nxt.visited && !nxt.isInter) return null;
    cur = nxt;
  }
  return ring;
}

/// Splices intersection vertices into a circular vertex list built from
/// [ring], in edge order. [enteredOf] picks the per-polygon entry flag; the
/// created vertices are recorded on each hit (`va` for list A, `vb` for list
/// B) so portals can be wired per-hit regardless of bucket ordering.
_V _spliceList(
  Ring ring,
  List<List<_EdgeHit>?> buckets,
  bool Function(_Hit) enteredOf, {
  required bool isA,
}) {
  _V? head;
  _V? last;
  for (var i = 0; i < ring.length; i++) {
    final v = _V(ring[i]);
    if (head == null) {
      head = v;
    } else {
      last!.next = v;
      v.prev = last;
    }
    last = v;
    final onEdge = buckets[i];
    if (onEdge == null) continue;
    onEdge.sort((a, b) => a.t.compareTo(b.t));
    for (final h in onEdge) {
      final iv = _V(h.hit.p)
        ..isInter = true
        ..entered = enteredOf(h.hit);
      last!.next = iv;
      iv.prev = last;
      iv.next = v;
      v.prev = iv;
      last = iv;
      if (isA) {
        h.hit.va = iv;
      } else {
        h.hit.vb = iv;
      }
    }
  }
  if (head != null && last != null) {
    head.prev = last;
    last.next = head;
  }
  return head!;
}

/// Full clip of two rings (absolute coordinates). Returns the result rings
/// or an empty list when the operation yields nothing.
List<Ring> clipRings(Ring ringAIn, Ring ringBIn, BooleanOp op) {
  final ra = _ensureCcw(ringAIn);
  final rb = _ensureCcw(ringBIn);
  if (ra.length < 3 || rb.length < 3) return const [];

  // ---- Find proper crossings ----------------------------------------------
  final hits = <_Hit>[];
  final hitsA = <List<_EdgeHit>?>[for (var i = 0; i < ra.length; i++) null];
  final hitsB = <List<_EdgeHit>?>[for (var i = 0; i < rb.length; i++) null];
  for (var i = 0; i < ra.length; i++) {
    final a1 = ra[i];
    final a2 = ra[(i + 1) % ra.length];
    final r = a2 - a1;
    for (var j = 0; j < rb.length; j++) {
      final b1 = rb[j];
      final b2 = rb[(j + 1) % rb.length];
      final s = b2 - b1;
      final denom = _cross(r, s);
      if (denom.abs() < 1e-12) continue; // parallel/collinear — skip
      final q = Offset(b1.dx - a1.dx, b1.dy - a1.dy);
      final t = _cross(q, s) / denom;
      final u = _cross(q, r) / denom;
      const eps = 1e-9;
      if (t < eps || t > 1 - eps || u < eps || u > 1 - eps) continue;
      final p = Offset(a1.dx + t * r.dx, a1.dy + t * r.dy);
      // enteredA: A's edge direction points into B's interior (both rings
      // normalized CCW → interior is left of each edge).
      final hit = _Hit(p, _cross(s, r) > 0);
      hits.add(hit);
      (hitsA[i] ??= <_EdgeHit>[]).add(_EdgeHit(hit, t));
      (hitsB[j] ??= <_EdgeHit>[]).add(_EdgeHit(hit, u));
    }
  }

  if (hits.isEmpty) {
    // No boundary crossings: containment decides.
    final aInB = _pointInRing(ra.first, rb);
    final bInA = _pointInRing(rb.first, ra);
    return switch (op) {
      BooleanOp.union => aInB ? [rb] : (bInA ? [ra] : [ra, rb]),
      BooleanOp.intersect => aInB ? [ra] : (bInA ? [rb] : const []),
      // A − B with B inside A keeps A's ring plus B as a hole (even-odd
      // fill renders it); holes with crossings can't occur for simple
      // polygons (a transversal crossing always opens the region outward).
      BooleanOp.subtract => aInB ? const [] : (bInA ? [ra, rb] : [ra]),
      // Combine (xor): even-odd fill renders a contained ring as a hole.
      BooleanOp.combine => [ra, rb],
    };
  }

  // ---- Build spliced lists & wire portals ----------------------------------
  final aHead = _spliceList(ra, hitsA, (h) => h.enteredA, isA: true);
  final bHead = _spliceList(rb, hitsB, (h) => h.enteredB, isA: false);
  for (final h in hits) {
    h.va!.link = h.vb;
    h.vb!.link = h.va;
  }

  // ---- Trace contours ------------------------------------------------------
  final toggle = op == BooleanOp.subtract || op == BooleanOp.combine;
  final shouldHop = switch (op) {
    BooleanOp.union || BooleanOp.subtract || BooleanOp.combine => (bool e) => e,
    BooleanOp.intersect => (bool e) => !e,
  };

  /// Seeds: non-intersection vertices of [head] that are inside [otherRing]
  /// for intersect, outside for everything else. Each seed traces one
  /// contour; vertices of traced contours are marked visited so a contour is
  /// never traced twice.
  List<Ring> traceFamily(_V head, Ring otherRing) {
    final rings = <Ring>[];
    final wantInside = op == BooleanOp.intersect;
    for (_V? v = head; v != null; v = v.next) {
      if (v.isInter || v.visited) continue;
      final insideOther = _pointInRing(v.p, otherRing);
      if (insideOther != wantInside) continue;
      final ring = _traceContour(v, shouldHop, toggle);
      if (ring == null) return const [];
      rings.add(ring);
    }
    return rings;
  }

  final result = <Ring>[];
  if (op == BooleanOp.combine) {
    // xor = (A ∩ ¬B) traced from A's outside seeds + (B ∩ ¬A) from B's.
    final famA = traceFamily(aHead, rb);
    if (famA.isEmpty) return const [];
    result.addAll(famA);
    result.addAll(traceFamily(bHead, ra));
  } else {
    final rings = traceFamily(aHead, rb);
    if (rings.isEmpty) return const [];
    result.addAll(rings);
  }
  return result;
}

// ---------------------------------------------------------------------------
// Public API
// ---------------------------------------------------------------------------

/// Merge two or more shape/path elements with a boolean operation (web
/// `mergeElements`). Returns a new path element, or null when the result is
/// empty/degenerate.
CanvasPathElement? mergeElements(
  List<CanvasElement> elements,
  BooleanOp op,
  String id,
) {
  if (elements.length < 2) return null;

  // Flatten to rings in absolute coordinates, preserving document order.
  final rings = <Ring>[];
  for (final el in elements) {
    rings.addAll(elementRings(el));
  }
  if (rings.length < 2) return null;

  // Fold pairwise across the selection.
  var current = rings.take(1).toList();
  for (var i = 1; i < rings.length; i++) {
    final out = <Ring>[];
    for (final r in current) {
      out.addAll(clipRings(r, rings[i], op));
    }
    if (out.isEmpty) return null;
    current = out;
  }

  // Bounding box of the result.
  var minX = double.infinity,
      minY = double.infinity,
      maxX = double.negativeInfinity,
      maxY = double.negativeInfinity;
  for (final ring in current) {
    for (final p in ring) {
      if (p.dx < minX) minX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy > maxY) maxY = p.dy;
    }
  }
  if (!minX.isFinite) return null;

  final d = current
      .map((ring) => [
            for (var i = 0; i < ring.length; i++)
              '${i == 0 ? 'M' : 'L'}'
              '${(ring[i].dx - minX).toStringAsFixed(2)} '
              '${(ring[i].dy - minY).toStringAsFixed(2)}',
            'Z',
          ].join(' '))
      .join(' ');

  String fill = '#ffffff';
  String stroke = 'transparent';
  double strokeWidth = 0;
  double opacity = 1;
  final base = elements.first;
  if (base is CanvasShapeElement) {
    fill = base.fill;
    stroke = base.stroke;
    strokeWidth = base.strokeWidth;
    opacity = base.opacity;
  } else if (base is CanvasPathElement) {
    fill = base.fill;
    stroke = base.stroke;
    strokeWidth = base.strokeWidth;
    opacity = base.opacity;
  }

  return CanvasPathElement(
    id: id,
    x: minX,
    y: minY,
    width: math.max(1, maxX - minX),
    height: math.max(1, maxY - minY),
    d: d,
    fill: fill,
    stroke: stroke,
    strokeWidth: strokeWidth,
    opacity: opacity,
  );
}
