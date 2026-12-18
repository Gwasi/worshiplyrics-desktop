import 'dart:math' as math;

/// Port of src/types/canvas.ts — slide/deck model with JSON wire format
/// identical to the web app so both clients read/write the same rows.

const int canvasWidth = 1920;
const int canvasHeight = 1080;

String newId() {
  final r = math.Random.secure();
  const chars = '0123456789abcdefghijklmnopqrstuvwxyz';
  return List.generate(8, (_) => chars[r.nextInt(chars.length)]).join();
}

enum TextAlign { left, center, right }

TextAlign textAlignFromString(String? s) {
  switch (s) {
    case 'center':
      return TextAlign.center;
    case 'right':
      return TextAlign.right;
    default:
      return TextAlign.left;
  }
}

String textAlignToString(TextAlign a) => a.name;

enum CanvasKind { deck, hymn }

CanvasKind canvasKindFromString(String? s) =>
    s == 'hymn' ? CanvasKind.hymn : CanvasKind.deck;

// ---------------------------------------------------------------------------
// Image filters (non-destructive adjustments)
// ---------------------------------------------------------------------------

class ImageFilters {
  ImageFilters({
    this.brightness,
    this.contrast,
    this.saturate,
    this.grayscale,
    this.sepia,
    this.invert,
    this.blur,
  });

  double? brightness; // default 100 (%)
  double? contrast; // default 100 (%)
  double? saturate; // default 100 (%)
  double? grayscale; // 0..200 (%)
  double? sepia; // 0..200 (%)
  double? invert; // 0..100 (%)
  double? blur; // px

  bool get isDefault =>
      brightness == null &&
      contrast == null &&
      saturate == null &&
      (grayscale ?? 0) == 0 &&
      (sepia ?? 0) == 0 &&
      (invert ?? 0) == 0 &&
      (blur ?? 0) == 0;

  factory ImageFilters.fromJson(Map<String, dynamic> json) => ImageFilters(
        brightness: (json['brightness'] as num?)?.toDouble(),
        contrast: (json['contrast'] as num?)?.toDouble(),
        saturate: (json['saturate'] as num?)?.toDouble(),
        grayscale: (json['grayscale'] as num?)?.toDouble(),
        sepia: (json['sepia'] as num?)?.toDouble(),
        invert: (json['invert'] as num?)?.toDouble(),
        blur: (json['blur'] as num?)?.toDouble(),
      );

  Map<String, dynamic> toJson() => {
        if (brightness != null) 'brightness': brightness,
        if (contrast != null) 'contrast': contrast,
        if (saturate != null) 'saturate': saturate,
        if (grayscale != null) 'grayscale': grayscale,
        if (sepia != null) 'sepia': sepia,
        if (invert != null) 'invert': invert,
        if (blur != null) 'blur': blur,
      };

  static final scanCleanup = ImageFilters(
      brightness: 115, contrast: 160, saturate: 0, grayscale: 100);
  static final scanHighContrast = ImageFilters(
      brightness: 120, contrast: 200, saturate: 0, grayscale: 100);
  static final scanInvert = ImageFilters(
      brightness: 110, contrast: 150, saturate: 0, grayscale: 100, invert: 100);
}

// ---------------------------------------------------------------------------
// Elements
// ---------------------------------------------------------------------------

abstract class CanvasElement {
  CanvasElement({
    required this.id,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.rotation,
    this.groupId,
    this.locked = false,
    this.effect,
    this.effectSpeed,
  });

  String id;
  double x, y, width, height;
  double? rotation;
  String? groupId;
  bool locked;

  /// heartbeat | spin | sway | bounce | blink
  String? effect;
  /// very-slow | slow | normal | fast
  String? effectSpeed;

  String get type;

  Map<String, dynamic> toJson();

  Map<String, dynamic> baseJson() => {
        'id': id,
        'type': type,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        if (rotation != null) 'rotation': rotation,
        if (groupId != null) 'groupId': groupId,
        if (locked) 'locked': true,
        if (effect != null) 'effect': effect,
        if (effectSpeed != null) 'effectSpeed': effectSpeed,
      };

  static CanvasElement fromJson(Map<String, dynamic> json) {
    switch (json['type']) {
      case 'image':
        return CanvasImageElement.fromJson(json);
      case 'youtube':
        return CanvasYoutubeElement.fromJson(json);
      case 'shape':
        return CanvasShapeElement.fromJson(json);
      case 'path':
        return CanvasPathElement.fromJson(json);
      case 'text':
      default:
        return CanvasTextElement.fromJson(json);
    }
  }
}

mixin EffectsMixin {
  String? effect;
  String? effectSpeed;
}

class CanvasTextElement extends CanvasElement {
  CanvasTextElement({
    required super.id,
    required super.x,
    required super.y,
    required super.width,
    required super.height,
    this.text = '',
    this.fontSize = 48,
    this.color = '#FFFFFF',
    this.fontWeight = 400,
    this.align = TextAlign.left,
    this.lineHeight,
    this.fontFamily,
    super.rotation,
    super.groupId,
    super.locked,
    super.effect,
    super.effectSpeed,
  });

  String text;
  double fontSize;
  String color;
  int fontWeight;
  TextAlign align;
  double? lineHeight; // default 1.15
  String? fontFamily; // CSS font stack string, same values as web

  @override
  String get type => 'text';

  factory CanvasTextElement.fromJson(Map<String, dynamic> json) =>
      CanvasTextElement(
        id: json['id'] as String,
        x: (json['x'] as num?)?.toDouble() ?? 0,
        y: (json['y'] as num?)?.toDouble() ?? 0,
        width: (json['width'] as num?)?.toDouble() ?? 0,
        height: (json['height'] as num?)?.toDouble() ?? 0,
        text: json['text'] as String? ?? '',
        fontSize: (json['fontSize'] as num?)?.toDouble() ?? 48,
        color: json['color'] as String? ?? '#FFFFFF',
        fontWeight: (json['fontWeight'] as num?)?.toInt() ?? 400,
        align: textAlignFromString(json['align'] as String?),
        lineHeight: (json['lineHeight'] as num?)?.toDouble(),
        fontFamily: json['fontFamily'] as String?,
        rotation: (json['rotation'] as num?)?.toDouble(),
        groupId: json['groupId'] as String?,
        locked: json['locked'] as bool? ?? false,
        effect: json['effect'] as String?,
        effectSpeed: json['effectSpeed'] as String?,
      );

  @override
  Map<String, dynamic> toJson() => {
        ...baseJson(),
        'text': text,
        'fontSize': fontSize,
        'color': color,
        'fontWeight': fontWeight,
        'align': align.name,
        if (lineHeight != null) 'lineHeight': lineHeight,
        if (fontFamily != null) 'fontFamily': fontFamily,
      };
}

class CanvasImageElement extends CanvasElement {
  CanvasImageElement({
    required super.id,
    required super.x,
    required super.y,
    required super.width,
    required super.height,
    required this.url,
    this.filters,
    this.crop,
    super.rotation,
    super.groupId,
    super.locked,
    super.effect,
    super.effectSpeed,
  });

  String url;
  ImageFilters? filters;
  /// {x, y, w, h} fractions 0..1 of the source image.
  Map<String, double>? crop;

  @override
  String get type => 'image';

  factory CanvasImageElement.fromJson(Map<String, dynamic> json) {
    Map<String, double>? crop;
    final c = json['crop'];
    if (c is Map) {
      crop = {
        'x': (c['x'] as num?)?.toDouble() ?? 0,
        'y': (c['y'] as num?)?.toDouble() ?? 0,
        'w': (c['w'] as num?)?.toDouble() ?? 1,
        'h': (c['h'] as num?)?.toDouble() ?? 1,
      };
    }
    return CanvasImageElement(
      id: json['id'] as String,
      x: (json['x'] as num?)?.toDouble() ?? 0,
      y: (json['y'] as num?)?.toDouble() ?? 0,
      width: (json['width'] as num?)?.toDouble() ?? 0,
      height: (json['height'] as num?)?.toDouble() ?? 0,
      url: json['url'] as String? ?? '',
      filters: json['filters'] is Map
          ? ImageFilters.fromJson(Map<String, dynamic>.from(json['filters'] as Map))
          : null,
      crop: crop,
      rotation: (json['rotation'] as num?)?.toDouble(),
      groupId: json['groupId'] as String?,
      locked: json['locked'] as bool? ?? false,
      effect: json['effect'] as String?,
      effectSpeed: json['effectSpeed'] as String?,
    );
  }

  @override
  Map<String, dynamic> toJson() => {
        ...baseJson(),
        'url': url,
        if (filters != null && !filters!.isDefault) 'filters': filters!.toJson(),
        if (crop != null) 'crop': crop,
      };
}

class CanvasYoutubeElement extends CanvasElement {
  CanvasYoutubeElement({
    required super.id,
    required super.x,
    required super.y,
    required super.width,
    required super.height,
    required this.url,
    super.rotation,
    super.groupId,
    super.locked,
    super.effect,
    super.effectSpeed,
  });

  String url;

  @override
  String get type => 'youtube';

  factory CanvasYoutubeElement.fromJson(Map<String, dynamic> json) =>
      CanvasYoutubeElement(
        id: json['id'] as String,
        x: (json['x'] as num?)?.toDouble() ?? 0,
        y: (json['y'] as num?)?.toDouble() ?? 0,
        width: (json['width'] as num?)?.toDouble() ?? 0,
        height: (json['height'] as num?)?.toDouble() ?? 0,
        url: json['url'] as String? ?? '',
        rotation: (json['rotation'] as num?)?.toDouble(),
        groupId: json['groupId'] as String?,
        locked: json['locked'] as bool? ?? false,
        effect: json['effect'] as String?,
        effectSpeed: json['effectSpeed'] as String?,
      );

  @override
  Map<String, dynamic> toJson() => {
        ...baseJson(),
        'url': url,
      };
}

enum ShapeKind { rectangle, roundedRectangle, circle, line, arrow }

ShapeKind shapeKindFromString(String? s) {
  switch (s) {
    case 'rounded-rectangle':
      return ShapeKind.roundedRectangle;
    case 'circle':
      return ShapeKind.circle;
    case 'line':
      return ShapeKind.line;
    case 'arrow':
      return ShapeKind.arrow;
    default:
      return ShapeKind.rectangle;
  }
}

String shapeKindToString(ShapeKind k) => switch (k) {
      ShapeKind.rectangle => 'rectangle',
      ShapeKind.roundedRectangle => 'rounded-rectangle',
      ShapeKind.circle => 'circle',
      ShapeKind.line => 'line',
      ShapeKind.arrow => 'arrow',
    };

class CanvasShapeElement extends CanvasElement {
  CanvasShapeElement({
    required super.id,
    required super.x,
    required super.y,
    required super.width,
    required super.height,
    required this.shape,
    this.fill = '#3B82F6',
    this.stroke = '#000000',
    this.strokeWidth = 0,
    this.opacity = 1,
    this.radius,
    this.arrowAngle,
    this.curve,
    super.rotation,
    super.groupId,
    super.locked,
    super.effect,
    super.effectSpeed,
  });

  ShapeKind shape;
  String fill;
  String stroke;
  double strokeWidth;
  double opacity; // 0..1
  double? radius; // rounded-rectangle
  double? arrowAngle; // line/arrow direction degrees
  double? curve; // line/arrow bend -100..100 (% of height)

  @override
  String get type => 'shape';

  factory CanvasShapeElement.fromJson(Map<String, dynamic> json) =>
      CanvasShapeElement(
        id: json['id'] as String,
        x: (json['x'] as num?)?.toDouble() ?? 0,
        y: (json['y'] as num?)?.toDouble() ?? 0,
        width: (json['width'] as num?)?.toDouble() ?? 0,
        height: (json['height'] as num?)?.toDouble() ?? 0,
        shape: shapeKindFromString(json['shape'] as String?),
        fill: json['fill'] as String? ?? '#3B82F6',
        stroke: json['stroke'] as String? ?? '#000000',
        strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 0,
        opacity: (json['opacity'] as num?)?.toDouble() ?? 1,
        radius: (json['radius'] as num?)?.toDouble(),
        arrowAngle: (json['arrowAngle'] as num?)?.toDouble(),
        curve: (json['curve'] as num?)?.toDouble(),
        rotation: (json['rotation'] as num?)?.toDouble(),
        groupId: json['groupId'] as String?,
        locked: json['locked'] as bool? ?? false,
        effect: json['effect'] as String?,
        effectSpeed: json['effectSpeed'] as String?,
      );

  @override
  Map<String, dynamic> toJson() => {
        ...baseJson(),
        'shape': shapeKindToString(shape),
        'fill': fill,
        'stroke': stroke,
        'strokeWidth': strokeWidth,
        'opacity': opacity,
        if (radius != null) 'radius': radius,
        if (arrowAngle != null) 'arrowAngle': arrowAngle,
        if (curve != null) 'curve': curve,
      };
}

class CanvasPathElement extends CanvasElement {
  CanvasPathElement({
    required super.id,
    required super.x,
    required super.y,
    required super.width,
    required super.height,
    required this.d,
    this.fill = '#3B82F6',
    this.stroke = '#000000',
    this.strokeWidth = 0,
    this.opacity = 1,
    super.rotation,
    super.groupId,
    super.locked,
    super.effect,
    super.effectSpeed,
  });

  /// SVG path data in local coordinates (0..width, 0..height).
  String d;
  String fill;
  String stroke;
  double strokeWidth;
  double opacity;

  @override
  String get type => 'path';

  factory CanvasPathElement.fromJson(Map<String, dynamic> json) =>
      CanvasPathElement(
        id: json['id'] as String,
        x: (json['x'] as num?)?.toDouble() ?? 0,
        y: (json['y'] as num?)?.toDouble() ?? 0,
        width: (json['width'] as num?)?.toDouble() ?? 0,
        height: (json['height'] as num?)?.toDouble() ?? 0,
        d: json['d'] as String? ?? '',
        fill: json['fill'] as String? ?? '#3B82F6',
        stroke: json['stroke'] as String? ?? '#000000',
        strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 0,
        opacity: (json['opacity'] as num?)?.toDouble() ?? 1,
        rotation: (json['rotation'] as num?)?.toDouble(),
        groupId: json['groupId'] as String?,
        locked: json['locked'] as bool? ?? false,
        effect: json['effect'] as String?,
        effectSpeed: json['effectSpeed'] as String?,
      );

  @override
  Map<String, dynamic> toJson() => {
        ...baseJson(),
        'd': d,
        'fill': fill,
        'stroke': stroke,
        'strokeWidth': strokeWidth,
        'opacity': opacity,
      };
}

// ---------------------------------------------------------------------------
// Effects & transitions (CSS equivalents from index.css)
// ---------------------------------------------------------------------------

const elementEffects = <({String value, String label})>[
  (value: 'heartbeat', label: 'Heartbeat'),
  (value: 'spin', label: 'Slow spin'),
  (value: 'sway', label: 'Side to side'),
  (value: 'bounce', label: 'Bounce'),
  (value: 'blink', label: 'Blink'),
];

/// Duration multiplier per speed (fx-normal 1, fx-slow 1.8, fx-very-slow 3.2,
/// fx-fast 0.55) — matches the CSS custom property --fx-mult.
double effectSpeedMultiplier(String? speed) {
  switch (speed) {
    case 'very-slow':
      return 3.2;
    case 'slow':
      return 1.8;
    case 'fast':
      return 0.55;
    default:
      return 1;
  }
}

const slideTransitions = <({String value, String label})>[
  (value: 'none', label: 'None'),
  (value: 'fade', label: 'Fade'),
  (value: 'slide-left', label: 'Slide left'),
  (value: 'slide-right', label: 'Slide right'),
  (value: 'slide-up', label: 'Slide up'),
  (value: 'slide-down', label: 'Slide down'),
  (value: 'zoom', label: 'Zoom'),
  (value: 'flip', label: 'Flip'),
];

// ---------------------------------------------------------------------------
// Background & slides
// ---------------------------------------------------------------------------

class CanvasBackground {
  CanvasBackground({this.color, this.imageUrl, this.youtubeUrl});

  String? color;
  String? imageUrl;
  String? youtubeUrl;

  factory CanvasBackground.fromJson(Map<String, dynamic>? json) =>
      CanvasBackground(
        color: json?['color'] as String?,
        imageUrl: json?['imageUrl'] as String?,
        youtubeUrl: json?['youtubeUrl'] as String?,
      );

  Map<String, dynamic> toJson() => {
        if (color != null) 'color': color,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (youtubeUrl != null) 'youtubeUrl': youtubeUrl,
      };
}

class Slide {
  Slide({
    required this.id,
    required this.elements,
    required this.background,
    this.transition,
  });

  String id;
  List<CanvasElement> elements;
  CanvasBackground background;

  /// none | fade | slide-left | slide-right | slide-up | slide-down | zoom | flip
  String? transition;

  factory Slide.fromJson(Map<String, dynamic> json) => Slide(
        id: json['id'] as String? ?? newId(),
        elements: (json['elements'] as List? ?? [])
            .whereType<Map>()
            .map((e) => CanvasElement.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        background: CanvasBackground.fromJson(
            json['background'] is Map
                ? Map<String, dynamic>.from(json['background'] as Map)
                : null),
        transition: json['transition'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'elements': elements.map((e) => e.toJson()).toList(),
        'background': background.toJson(),
        if (transition != null) 'transition': transition,
      };
}

Slide newSlide() => Slide(
      id: newId(),
      elements: [],
      background: CanvasBackground(color: '#000000'),
    );

// ---------------------------------------------------------------------------
// Canvas (a deck of slides — like a PowerPoint file)
// ---------------------------------------------------------------------------

class Canvas {
  Canvas({
    required this.id,
    required this.userId,
    required this.title,
    required this.slides,
    this.kind = CanvasKind.deck,
    this.width = 1920.0,
    this.height = 1080.0,
    this.isPublic = false,
    this.hymnNumber,
    this.language,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  CanvasKind kind;
  final String userId;
  String title;
  List<Slide> slides;
  double width;
  double height;
  bool isPublic;

  /// Hymn number (hymns only), displayed as "0001: Title".
  String? hymnNumber;

  /// Language of the content (hymns must pick one before publishing).
  String? language;

  DateTime? createdAt;
  DateTime? updatedAt;

  factory Canvas.fromRow(Map<String, dynamic> row) {
    final slidesJson = row['slides'];
    var slides = <Slide>[];
    if (slidesJson is List && slidesJson.isNotEmpty) {
      slides = slidesJson
          .whereType<Map>()
          .map((s) => Slide.fromJson(Map<String, dynamic>.from(s)))
          .toList();
    }
    if (slides.isEmpty) {
      // Legacy single-slide rows are upgraded on the fly (getSlides in TS).
      final elements = (row['elements'] as List? ?? [])
          .whereType<Map>()
          .map((e) => CanvasElement.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final background = CanvasBackground.fromJson(row['background'] is Map
          ? Map<String, dynamic>.from(row['background'] as Map)
          : null);
      slides = [
        Slide(id: '${row['id']}-legacy', elements: elements, background: background),
      ];
    }
    return Canvas(
      id: row['id'] as String,
      userId: row['user_id'] as String? ?? '',
      title: row['title'] as String? ?? '',
      kind: canvasKindFromString(row['kind'] as String?),
      slides: slides,
      width: (row['width'] as num?)?.toDouble() ?? canvasWidth.toDouble(),
      height: (row['height'] as num?)?.toDouble() ?? canvasHeight.toDouble(),
      isPublic: row['is_public'] as bool? ?? false,
      hymnNumber: row['hymn_number'] as String?,
      language: row['language'] as String?,
      createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
      updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? ''),
    );
  }

  Map<String, dynamic> toInsertJson() => {
        'title': title,
        'kind': kind.name,
        'slides': slides.map((s) => s.toJson()).toList(),
        'width': width,
        'height': height,
        'is_public': isPublic,
        'hymn_number': hymnNumber,
        'language': language,
        'user_id': userId,
      };
}
