import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../models/canvas.dart';
import '../../services/image_cache.dart';

/// Port of src/components/ImageCropDialog.tsx — in-app crop dialog for image
/// elements. Drag the rectangle to move it, drag a corner to resize. Values
/// are fractions of the original image (0..1) so they stay correct at any
/// render size; the wire format matches the web's `crop: {x, y, w, h}`.
class ImageCropDialog extends StatefulWidget {
  const ImageCropDialog({
    super.key,
    required this.el,
    required this.onApply,
  });

  final CanvasImageElement el;

  /// Called with the crop fractions when the user applies (full = no crop).
  final void Function(Map<String, double> crop) onApply;

  /// Shows the dialog; resolves to the chosen crop (null = cancelled).
  static Future<Map<String, double>?> show(
    BuildContext context,
    CanvasImageElement el,
  ) {
    return showDialog<Map<String, double>>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => ImageCropDialog(
        el: el,
        onApply: (crop) => Navigator.of(context).pop(crop),
      ),
    );
  }

  @override
  State<ImageCropDialog> createState() => _ImageCropDialogState();
}

class _ImageCropDialogState extends State<ImageCropDialog> {
  late double _x, _y, _w, _h;
  Size _areaSize = Size.zero;
  final GlobalKey _areaKey = GlobalKey();

  // Active drag: handle + the crop snapshot at drag start.
  String _dragHandle = 'none'; // 'move' | 'nw' | 'ne' | 'sw' | 'se' | 'none'
  Offset _dragStart = Offset.zero;
  double _dragX = 0, _dragY = 0, _dragW = 1, _dragH = 1;

  @override
  void initState() {
    super.initState();
    final c = widget.el.crop;
    _x = c?['x'] ?? 0;
    _y = c?['y'] ?? 0;
    _w = c?['w'] ?? 1;
    _h = c?['h'] ?? 1;
  }

  static double _clamp(double v, [double lo = 0, double hi = 1]) =>
      v.clamp(lo, hi).toDouble();

  /// Which handle (if any) is under the pan-start position? Corners win over
  /// the move region; everything else is ignored.
  String _handleAt(Offset local) {
    const hot = 14.0; // px grab radius around each corner
    final corners = {
      'nw': Offset(_x * _areaSize.width, _y * _areaSize.height),
      'ne': Offset((_x + _w) * _areaSize.width, _y * _areaSize.height),
      'sw': Offset(_x * _areaSize.width, (_y + _h) * _areaSize.height),
      'se': Offset((_x + _w) * _areaSize.width, (_y + _h) * _areaSize.height),
    };
    for (final entry in corners.entries) {
      if ((local - entry.value).distance <= hot) return entry.key;
    }
    final rect = Rect.fromLTWH(
      _x * _areaSize.width,
      _y * _areaSize.height,
      _w * _areaSize.width,
      _h * _areaSize.height,
    );
    return rect.contains(local) ? 'move' : 'none';
  }

  void _onPanStart(DragStartDetails details) {
    final box = _areaKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || _areaSize.isEmpty) return;
    final local = box.globalToLocal(details.globalPosition);
    final handle = _handleAt(local);
    if (handle == 'none') return;
    setState(() {
      _dragHandle = handle;
      _dragStart = details.globalPosition;
      _dragX = _x;
      _dragY = _y;
      _dragW = _w;
      _dragH = _h;
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_dragHandle == 'none' || _areaSize.isEmpty) return;
    final dx = (details.globalPosition.dx - _dragStart.dx) / _areaSize.width;
    final dy = (details.globalPosition.dy - _dragStart.dy) / _areaSize.height;
    const min = 0.05;
    setState(() {
      if (_dragHandle == 'move') {
        _x = _clamp(_dragX + dx, 0, 1 - _dragW);
        _y = _clamp(_dragY + dy, 0, 1 - _dragH);
        return;
      }
      var x1 = _dragX, y1 = _dragY;
      var x2 = _dragX + _dragW, y2 = _dragY + _dragH;
      if (_dragHandle.contains('w')) x1 = _clamp(_dragX + dx, 0, x2 - min);
      if (_dragHandle.contains('e')) {
        x2 = _clamp(_dragX + _dragW + dx, x1 + min, 1);
      }
      if (_dragHandle.contains('n')) y1 = _clamp(_dragY + dy, 0, y2 - min);
      if (_dragHandle.contains('s')) {
        y2 = _clamp(_dragY + _dragH + dy, y1 + min, 1);
      }
      _x = x1;
      _y = y1;
      _w = x2 - x1;
      _h = y2 - y1;
    });
  }

  void _onPanEnd() {
    if (_dragHandle != 'none') setState(() => _dragHandle = 'none');
  }

  void _apply() {
    widget.onApply({'x': _x, 'y': _y, 'w': _w, 'h': _h});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 736),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Crop image',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _areaSize =
                        Size(constraints.maxWidth, constraints.maxHeight);
                    return GestureDetector(
                      key: _areaKey,
                      behavior: HitTestBehavior.opaque,
                      onPanStart: _onPanStart,
                      onPanUpdate: _onPanUpdate,
                      onPanEnd: (_) => _onPanEnd(),
                      child: ColoredBox(
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: Stack(
                          children: [
                            // Dimmed source image (web: opacity-40 contain).
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Opacity(
                                  opacity: 0.4,
                                  child: CachedNetworkImage(
                                                                        cacheManager: AppImageCache.instance,
                                                                        imageUrl: widget.el.url,
                                    fit: BoxFit.contain,
                                    errorWidget: (_, _, _) =>
                                        const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                            ),
                            // Live preview inside the crop rectangle.
                            Positioned(
                              left: _x * _areaSize.width,
                              top: _y * _areaSize.height,
                              width: _w * _areaSize.width,
                              height: _h * _areaSize.height,
                              child: IgnorePointer(
                                child: _CroppedPreview(
                                  url: widget.el.url,
                                  crop: (_x, _y, _w, _h),
                                ),
                              ),
                            ),
                            // Crop rectangle border.
                            Positioned(
                              left: _x * _areaSize.width,
                              top: _y * _areaSize.height,
                              width: _w * _areaSize.width,
                              height: _h * _areaSize.height,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: theme.colorScheme.primary,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Corner handles (visual; dragging is hit-tested
                            // by the area gesture above).
                            for (final (_, fx, fy) in const [
                              ('nw', 0, 0),
                              ('ne', 1, 0),
                              ('sw', 0, 1),
                              ('se', 1, 1),
                            ])
                              _CornerHandle(
                                fx: fx,
                                fy: fy,
                                x: _x,
                                y: _y,
                                w: _w,
                                h: _h,
                                areaSize: _areaSize,
                                color: theme.colorScheme.primary,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      _x = 0;
                      _y = 0;
                      _w = 1;
                      _h = 1;
                    }),
                    child: const Text('Reset'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _apply,
                    child: const Text('Apply crop'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Corner resize handle — 16×16 primary square straddling the crop corner
/// (web: `left: calc(pct - 8px)`).
class _CornerHandle extends StatelessWidget {
  const _CornerHandle({
    required this.fx,
    required this.fy,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.areaSize,
    required this.color,
  });

  final int fx, fy; // 0 = left/top edge, 1 = right/bottom edge
  final double x, y, w, h;
  final Size areaSize;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final cx = (fx == 0 ? x : x + w) * areaSize.width;
    final cy = (fy == 0 ? y : y + h) * areaSize.height;
    return Positioned(
      left: cx - 8,
      top: cy - 8,
      child: IgnorePointer(
        child: Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: color,
            border: Border.all(color: Colors.white, width: 2),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}

/// Live crop preview: the source image stretched so the current crop region
/// fills the rectangle (same percentage math as CanvasImage's cropped
/// rendering — width 100/w %, left -x/w %).
class _CroppedPreview extends StatelessWidget {
  const _CroppedPreview({required this.url, required this.crop});
  final String url;
  final (double, double, double, double) crop; // x, y, w, h

  @override
  Widget build(BuildContext context) {
    final (x, y, wRaw, hRaw) = crop;
    final w = wRaw.clamp(0.01, 1).toDouble();
    final h = hRaw.clamp(0.01, 1).toDouble();
    return LayoutBuilder(builder: (context, constraints) {
      final iw = constraints.maxWidth / w;
      final ih = constraints.maxHeight / h;
      return ClipRect(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -(x / w) * iw,
              top: -(y / h) * ih,
              width: iw,
              height: ih,
              child: CachedNetworkImage(
                                cacheManager: AppImageCache.instance,
                                imageUrl: url,
                fit: BoxFit.fill,
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      );
    });
  }
}
