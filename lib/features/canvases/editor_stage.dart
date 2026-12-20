part of 'canvas_editor_page.dart';

/// Editor body — slide navigator | interactive stage | design/layers panel.
/// Port of the Editor's body layout in src/pages/Canvases.tsx.
extension EditorBody on _CanvasEditorPageState {
  Widget _buildBody(ThemeData theme) {
    return Row(
      children: [
        _buildNavigator(theme),
        Expanded(child: _buildStageColumn(theme)),
        _buildRightPanel(theme),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Slide navigator (left bar)
  // -------------------------------------------------------------------------

  Widget _buildNavigator(ThemeData theme) {
    return Container(
      width: 192,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(right: BorderSide(color: theme.colorScheme.outline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Slide Navigator',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Add slide',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add, size: 18),
                  onPressed: _addSlide,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(8),
              itemCount: _slides.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final s = _slides[i];
                final active = i == _current;
                return GestureDetector(
                  onTap: () => _selectSlide(i),
                  onSecondaryTapDown: (d) =>
                      _showSlideMenu(i, d.globalPosition),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: active
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outline,
                        width: active ? 2 : 1,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Row(
                      // NOT stretch: the ListView gives unbounded height,
                      // and stretch there forces infinite height into the
                      // AspectRatio (layout exception → invisible items).
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 20,
                          child: Center(
                            child: Text(
                              '${i + 1}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: AspectRatio(
                            aspectRatio: 16 / 9,
                            child: ColoredBox(
                              color: Colors.black,
                              child: CanvasSlideView(slide: s),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const Divider(height: 1),
          // Slide transition (per-slide + apply to all).
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Slide transition',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                DropdownButton<String>(
                  isDense: true,
                  isExpanded: true,
                  // Guard against unknown persisted values (assert safety).
                  value: slideTransitions.any((t) => t.value == _slide.transition)
                      ? _slide.transition
                      : 'none',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurface),
                  items: [
                    for (final t in slideTransitions)
                      DropdownMenuItem(value: t.value, child: Text(t.label)),
                  ],
                  onChanged: (v) {
                    setState(() => _slide.transition = v);
                    _scheduleHistory();
                  },
                ),
                const SizedBox(height: 4),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    final t = _slide.transition ?? 'none';
                    setState(() {
                      for (final s in _slides) {
                        s.transition = t;
                      }
                    });
                    _scheduleHistory();
                  },
                  child: const Text('Apply to all slides'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: Text(
              'Right-click for slide options',
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Stage column: header (zoom + slide ops) + interactive canvas
  // -------------------------------------------------------------------------

  Widget _buildStageColumn(ThemeData theme) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(bottom: BorderSide(color: theme.colorScheme.outline)),
          ),
          child: Row(
            children: [
              Text(
                'Slide Editor Canvas',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(width: 12),
              IconButton(
                tooltip: 'Zoom out',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.zoom_out, size: 16),
                onPressed: _zoom <= 0.5
                    ? null
                    : () => setState(
                        () => _zoom = (_zoom - 0.25).clamp(0.5, 3).toDouble()),
              ),
              Tooltip(
                message: 'Fit slide to screen',
                child: TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () => setState(() => _zoom = 1),
                  child: Text(
                    _zoom == 1 ? 'Fit' : '${(_zoom * 100).round()}%',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Zoom in',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.zoom_in, size: 16),
                onPressed: _zoom >= 3
                    ? null
                    : () => setState(() =>
                        _zoom = (_zoom + 0.25).clamp(0.5, 3).toDouble()),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Move slide up',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.keyboard_arrow_up, size: 18),
                onPressed: _current == 0 ? null : () => _moveSlide(-1),
              ),
              IconButton(
                tooltip: 'Move slide down',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                onPressed:
                    _current == _slides.length - 1 ? null : () => _moveSlide(1),
              ),
              IconButton(
                tooltip: 'Duplicate slide',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy_all, size: 16),
                onPressed: () => _duplicateSlideAt(_current),
              ),
              IconButton(
                tooltip: 'Delete slide',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: _slides.length <= 1
                    ? null
                    : () => _deleteSlideAt(_current),
              ),
            ],
          ),
        ),
        Expanded(child: _buildStage(theme)),
      ],
    );
  }

  Widget _buildStage(ThemeData theme) {
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final fitScale = math.max(
              0.05,
              math.min(
                constraints.maxWidth / canvasWidth.toDouble(),
                constraints.maxHeight / canvasHeight.toDouble(),
              ),
            );
            // Zoom is a pure PAINT transform over the fit-sized stage:
            // growing the layout box past the viewport made the inner
            // FittedBox receive wrong constraints and stretch content
            // (text/images/objects) non-uniformly.
            _currentScale = fitScale * _zoom;
            final stageW = canvasWidth.toDouble() * fitScale;
            final stageH = canvasHeight.toDouble() * fitScale;
            // NOTE: when zoom > 1 the stage can exceed the viewport; the web
            // app scrolls, the native editor clips instead (no pan/zoom
            // scrolling yet — noted in the port summary).
            return ClipRect(
              child: Center(
                child: Transform.scale(
                  scale: _zoom,
                  child: GestureDetector(
                    // Tap empty canvas → deselect (web: onClick on stage).
                    onTap: _clearSelection,
                    child: Container(
                    width: stageW,
                    height: stageH,
                    decoration: BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.25),
                          blurRadius: 30,
                          offset: const Offset(0, 10),
                        ),
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 0,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: FittedBox(
                      // FittedBox lays the 1920×1080 stage out unbounded and
                      // scales the paint (CSS transform: scale equivalent);
                      // _stageKey.localToGlobal still maps through the fit
                      // transform for the rotate-handle math.
                      fit: BoxFit.fill,
                      child: SizedBox(
                        key: _stageKey,
                        width: canvasWidth.toDouble(),
                        height: canvasHeight.toDouble(),
                        child: Stack(
                          // expand: non-positioned children (the background
                          // ColoredBox has no child of its own) need TIGHT
                          // constraints — under the default loose fit they
                          // shrink to zero and the slide paints nothing.
                          fit: StackFit.expand,
                          children: [
                            SlideBackgroundView(
                              background: _slide.background,
                              playVideo: true,
                            ),
                            for (final el in _slide.elements)
                              _buildElementBox(el, theme),
                            if (_selectedIds.length == 1)
                              _buildRotateHandle(
                                  _elementById(_selectedIds.first), theme),
                          ],
                        ),
                      ),
                    ),
                  ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Element boxes: selection, drag, resize, rotate, endpoints, editing
  // -------------------------------------------------------------------------

  bool _isConnectorEl(CanvasElement el) =>
      el is CanvasShapeElement &&
      (el.shape == ShapeKind.arrow || el.shape == ShapeKind.line);

  Widget _buildElementBox(CanvasElement el, ThemeData theme) {
    final selected = _selectedIds.contains(el.id);
    final editing = _editingId == el.id;
    final isConnector = _isConnectorEl(el);
    final soloSel = selected && _selectedIds.length == 1 && !el.locked;

    final outlineColor = selected
        ? (el.locked
            ? theme.colorScheme.onSurfaceVariant
            : theme.colorScheme.primary)
        : Colors.black.withOpacity(0.25);

    Widget box = Transform.rotate(
      angle: (el.rotation ?? 0) * math.pi / 180,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (editing && el is CanvasTextElement)
            _buildInlineEditor(el)
          else
            CanvasElementView(
                element: el,
                youtubeInteractive: false,
                youtubePlayable: true),
          // Outline (web: 3px solid primary / muted when locked / faint
          // dashed when unselected — solid faint line natively).
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: outlineColor,
                    width: selected ? 3 : 1,
                  ),
                ),
              ),
            ),
          ),
          if (soloSel && isConnector) ...[
            Positioned(
              left: -14,
              top: el.height / 2 - 14,
              child: _ConnectorEndpoint(
                tooltip: 'Drag arrow start',
                onPanStart: (d) => _onEndpointStart(el, 'start', d),
                onPanUpdate: _onEndpointUpdate,
                onPanEnd: () => _endpoint = null,
              ),
            ),
            Positioned(
              right: -14,
              top: el.height / 2 - 14,
              child: _ConnectorEndpoint(
                tooltip: 'Drag arrow end',
                onPanStart: (d) => _onEndpointStart(el, 'end', d),
                onPanUpdate: _onEndpointUpdate,
                onPanEnd: () => _endpoint = null,
              ),
            ),
          ],
          if (soloSel)
            // 8 resize handles (corners + edges), screen-constant size.
            // (The rotate handle lives at stage level — see
            // _buildRotateHandle — so it never clips or orbits.)
            ..._resizeHandles(el, theme),
        ],
      ),
    );

    return Positioned(
      left: el.x,
      top: el.y,
      width: el.width,
      height: el.height,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_editingId != null) return;
          final additive = HardwareKeyboard.instance.isShiftPressed ||
              HardwareKeyboard.instance.isControlPressed;
          _selectElement(el.id, additive: additive);
        },
        onDoubleTap: () {
          if (el is CanvasTextElement && !el.locked && !editing) {
            _selectElement(el.id);
            _startEditing(el);
          }
        },
        onPanStart: (d) => _onElementPanStart(el, d),
        onPanUpdate: _onElementPanUpdate,
        onPanEnd: (_) => _drag = null,
        onSecondaryTapDown: (d) => _showElementMenu(el, d.globalPosition),
        child: box,
      ),
    );
  }

  Widget _buildInlineEditor(CanvasTextElement el) {
    final style = canvasTextStyle(
      el.fontFamily,
      fontSize: el.fontSize,
      color: parseCanvasColor(el.color) ?? Colors.white,
      fontWeight: el.fontWeight,
    );
    return Focus(
      onKeyEvent: _handleEditKeyEvent,
      child: TextField(
        controller: _editController,
        focusNode: _editFocusNode,
        maxLines: null,
        minLines: 1,
        keyboardType: TextInputType.multiline,
        textAlign: canvasTextAlignToUi(el.align),
        style: style,
        decoration: const InputDecoration(
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsets.all(8),
          isDense: true,
          filled: false,
        ),
        onSubmitted: (_) => _commitTextEdit(),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Drag / resize / rotate / endpoint handlers (canvas coordinates; Alt
  // bypasses snapping; grid 20px + element-anchor snapping 14px like web).
  // -------------------------------------------------------------------------

  List<Offset> _anchorsOf(CanvasElement e) => [
        Offset(e.x, e.y),
        Offset(e.x + e.width, e.y),
        Offset(e.x, e.y + e.height),
        Offset(e.x + e.width, e.y + e.height),
        Offset(e.x + e.width / 2, e.y),
        Offset(e.x + e.width / 2, e.y + e.height),
        Offset(e.x, e.y + e.height / 2),
        Offset(e.x + e.width, e.y + e.height / 2),
        Offset(e.x + e.width / 2, e.y + e.height / 2),
      ];

  /// Snaps a point to the nearest element anchor, falling back to the grid.
  Offset _snapPoint(Offset p, String excludeId) {
    double bestD = _CanvasEditorPageState._snapDist;
    Offset? best;
    for (final e in _slide.elements) {
      if (e.id == excludeId) continue;
      for (final a in _anchorsOf(e)) {
        final d = (a - p).distance;
        if (d < bestD) {
          bestD = d;
          best = a;
        }
      }
    }
    if (best != null) return best;
    return Offset(
      (p.dx / _CanvasEditorPageState._snapGrid).round() *
          _CanvasEditorPageState._snapGrid,
      (p.dy / _CanvasEditorPageState._snapGrid).round() *
          _CanvasEditorPageState._snapGrid,
    );
  }

  void _onElementPanStart(CanvasElement el, DragStartDetails d) {
    if (_editingId != null) return;
    final additive = HardwareKeyboard.instance.isShiftPressed ||
        HardwareKeyboard.instance.isControlPressed;
    final peers = _groupPeers(el.id);
    final alreadySelected = peers.every(_selectedIds.contains);
    if (additive) {
      _selectElement(el.id, additive: true);
      return;
    }
    if (!alreadySelected) _selectElement(el.id);
    if (el.locked) return;
    final movingIds =
        (alreadySelected ? List<String>.of(_selectedIds) : peers)
            .where((i) => i != el.id);
    final others =
        <({CanvasElement el, double ox, double oy})>[];
    for (final id in movingIds) {
      final o = _elementById(id);
      if (o != null && !o.locked) {
        others.add((el: o, ox: o.x, oy: o.y));
      }
    }
    _drag = _DragState(
      id: el.id,
      startGlobal: d.globalPosition,
      ox: el.x,
      oy: el.y,
      others: others,
    );
  }

  void _onElementPanUpdate(DragUpdateDetails d) {
    final drag = _drag;
    if (drag == null) return;
    final el = _elementById(drag.id);
    if (el == null) return;
    final scale = _currentScale <= 0 ? 1.0 : _currentScale;
    var nx = drag.ox + (d.globalPosition.dx - drag.startGlobal.dx) / scale;
    var ny = drag.oy + (d.globalPosition.dy - drag.startGlobal.dy) / scale;
    // Hold Alt to bypass snapping.
    if (!HardwareKeyboard.instance.isAltPressed) {
      if (_isConnectorEl(el)) {
        // Snap whichever connector endpoint is closest to an anchor/grid.
        final start = Offset(nx, ny + el.height / 2);
        final end = Offset(nx + el.width, ny + el.height / 2);
        final s = _snapPoint(start, el.id);
        final e = _snapPoint(end, el.id);
        final ds = (s - start).distance;
        final de = (e - end).distance;
        final useP = ds <= de ? s : e;
        final useBase = ds <= de ? start : end;
        nx += useP.dx - useBase.dx;
        ny += useP.dy - useBase.dy;
      } else {
        final s = _snapPoint(Offset(nx, ny), el.id);
        nx = s.dx;
        ny = s.dy;
      }
    }
    nx = nx.roundToDouble();
    ny = ny.roundToDouble();
    el.x = nx;
    el.y = ny;
    final dx = nx - drag.ox;
    final dy = ny - drag.oy;
    for (final o in drag.others) {
      o.el.x = (o.ox + dx).roundToDouble();
      o.el.y = (o.oy + dy).roundToDouble();
    }
    setState(() {});
    _scheduleHistory();
  }

  void _onResizeStart(CanvasElement el, String handle,
      DragStartDetails d) {
    if (el.locked) return;
    _resize = _ResizeState(
      id: el.id,
      handle: handle,
      startGlobal: d.globalPosition,
      ox: el.x,
      oy: el.y,
      ow: el.width,
      oh: el.height,
    );
  }

  /// Eight resize handles with visible, screen-constant size and proper
  /// directional cursors; dragging any of them resizes from that edge or
  /// corner (opposite side stays anchored).
  static const List<(String, double, double)> _handleDirs = [
    ('nw', 0, 0), ('n', 0.5, 0), ('ne', 1, 0),
    ('e', 1, 0.5), ('se', 1, 1), ('s', 0.5, 1),
    ('sw', 0, 1), ('w', 0, 0.5),
  ];

  List<Widget> _resizeHandles(CanvasElement el, ThemeData theme) {
    final scale = _currentScale <= 0 ? 1.0 : _currentScale;
    final size = (12 / scale).clamp(6.0, 48.0); // ~12px on screen
    final border = (2 / scale).clamp(1.0, 4.0);
    final half = size / 2;
    return [
      for (final (dir, fx, fy) in _handleDirs)
        Positioned(
          left: el.width * fx - half,
          top: el.height * fy - half,
          child: MouseRegion(
            cursor: _resizeCursor(dir),
            child: GestureDetector(
              onPanStart: (d) => _onResizeStart(el, dir, d),
              onPanUpdate: _onResizeUpdate,
              onPanEnd: (_) => _resize = null,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(
                      color: theme.colorScheme.primary, width: border),
                  borderRadius: BorderRadius.circular(size * 0.25),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 3 / scale,
                      offset: Offset(0, 1 / scale),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ];
  }

  MouseCursor _resizeCursor(String dir) {
    switch (dir) {
      case 'n':
      case 's':
        return SystemMouseCursors.resizeUpDown;
      case 'e':
      case 'w':
        return SystemMouseCursors.resizeLeftRight;
      case 'ne':
        return SystemMouseCursors.resizeUpRight;
      case 'sw':
        return SystemMouseCursors.resizeDownLeft;
      case 'nw':
        return SystemMouseCursors.resizeUpLeft;
      default: // se
        return SystemMouseCursors.resizeDownRight;
    }
  }

  void _onResizeUpdate(DragUpdateDetails d) {
    final r = _resize;
    if (r == null) return;
    final el = _elementById(r.id);
    if (el == null) return;
    final scale = _currentScale <= 0 ? 1.0 : _currentScale;
    final dx = (d.globalPosition.dx - r.startGlobal.dx) / scale;
    final dy = (d.globalPosition.dy - r.startGlobal.dy) / scale;

    final west = r.handle.contains('w');
    final east = r.handle.contains('e');
    final north = r.handle.contains('n');
    final south = r.handle.contains('s');

    var x = r.ox;
    var y = r.oy;
    var w = r.ow;
    var hh = r.oh;
    if (east) w = r.ow + dx;
    if (west) {
      w = r.ow - dx;
      x = r.ox + dx;
    }
    if (south) hh = r.oh + dy;
    if (north) {
      hh = r.oh - dy;
      y = r.oy + dy;
    }

    if (!HardwareKeyboard.instance.isAltPressed) {
      // Snap the moving corner / edge midpoint (Alt bypasses, as before).
      final snapX = west ? x : (east ? x + w : x + w / 2);
      final snapY = north ? y : (south ? y + hh : y + hh / 2);
      final sp = _snapPoint(Offset(snapX, snapY), el.id);
      if (west) {
        w = r.ox + r.ow - sp.dx;
        x = sp.dx;
      }
      if (east) w = sp.dx - r.ox;
      if (north) {
        hh = r.oy + r.oh - sp.dy;
        y = sp.dy;
      }
      if (south) hh = sp.dy - r.oy;
    }

    final connector = _isConnectorEl(el);
    el.x = x.roundToDouble();
    el.y = y.roundToDouble();
    el.width = math.max(40, w.roundToDouble());
    el.height = math.max(connector ? 2 : 30, hh.roundToDouble());
    setState(() {});
    _scheduleHistory();
  }

  /// Un-rotated rotate handle for a single selection: sits at the
  /// element's rotated top-center and is clamped inside the stage so it
  /// can never be clipped (the old above-element knob vanished near the
  /// slide's top edge and orbited with the element).
  Widget _buildRotateHandle(CanvasElement? el, ThemeData theme) {
    if (el == null || el.locked) return const SizedBox.shrink();
    // The stage is painted inside a downscaled FittedBox (~0.3x on screen),
    // so slide-unit sizes would render tiny: scale the handle (and badge)
    // by 1/_currentScale to keep them screen-constant, like resize handles.
    final sc = _currentScale <= 0 ? 1.0 : _currentScale;
    final size = (34 / sc).clamp(20.0, 240.0);
    final a = (el.rotation ?? 0) * math.pi / 180;
    final cx = el.x + el.width / 2;
    final cy = el.y + el.height / 2;
    final lift = el.height / 2 + 26 / sc + size / 2;
    final left = (cx + lift * math.sin(a) - size / 2)
        .clamp(0.0, canvasWidth.toDouble() - size);
    var top = (cy - lift * math.cos(a) - size / 2)
        .clamp(0.0, canvasHeight.toDouble() - size);
    final badgeBelow = top < 64 / sc || top > canvasHeight - 96 / sc;
    final knob = _RotateKnob(
      color: theme.colorScheme.primary,
      size: size,
      onPanStart: (d) => _onRotateStart(el, d),
      onPanUpdate: _onRotateUpdate,
      onPanEnd: () {
        _rotate = null;
        _rotateHintDeg = null;
        setState(() {});
      },
      onDoubleTap: () {
        el.rotation = 0;
        setState(() {});
        _scheduleHistory();
      },
      scale: sc,
    );
    final badge = _rotateHintDeg == null
        ? null
        : Container(
            margin: EdgeInsets.only(
                bottom: badgeBelow ? 0 : 4 / sc, top: badgeBelow ? 4 / sc : 0),
            padding: EdgeInsets.symmetric(
                horizontal: 8 / sc, vertical: 2 / sc),
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(10 / sc),
            ),
            child: Text(
              '${_rotateHintDeg!.round()}°',
              style: TextStyle(color: Colors.white, fontSize: 12 / sc),
            ),
          );
    return Positioned(
      left: left,
      top: top,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: badgeBelow
            ? [knob, if (badge != null) badge]
            : [if (badge != null) badge, knob],
      ),
    );
  }

  void _onRotateStart(CanvasElement el, DragStartDetails d) {
    if (el.locked) return;
    final box = _stageKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final center =
        box.localToGlobal(Offset(el.x + el.width / 2, el.y + el.height / 2));
    _rotate = _RotateState(
      id: el.id,
      cx: center.dx,
      cy: center.dy,
      startAngle: math.atan2(
        d.globalPosition.dy - center.dy,
        d.globalPosition.dx - center.dx,
      ),
      orig: el.rotation ?? 0,
    );
  }

  void _onRotateUpdate(DragUpdateDetails d) {
    final r = _rotate;
    if (r == null) return;
    final el = _elementById(r.id);
    if (el == null) return;
    final cur = math.atan2(
      d.globalPosition.dy - r.cy,
      d.globalPosition.dx - r.cx,
    );
    var deg = r.orig + (cur - r.startAngle) * 180 / math.pi;
    // Hold Alt for a free angle; otherwise snap to 15° steps.
    if (!HardwareKeyboard.instance.isAltPressed) {
      deg = (deg / 15).round() * 15.0;
    }
    deg = (((deg.round() % 360) + 360) % 360).toDouble();
    el.rotation = deg;
    _rotateHintDeg = deg;
    setState(() {});
    _scheduleHistory();
  }

  void _onEndpointStart(CanvasElement el, String which, DragStartDetails d) {
    if (el.locked) return;
    _endpoint = _EndpointState(
      id: el.id,
      which: which,
      startGlobal: d.globalPosition,
      ox: el.x,
      oy: el.y,
      ow: el.width,
      oh: el.height,
    );
  }

  void _onEndpointUpdate(DragUpdateDetails d) {
    final p = _endpoint;
    if (p == null) return;
    final el = _elementById(p.id);
    if (el == null) return;
    final scale = _currentScale <= 0 ? 1.0 : _currentScale;
    final dx = (d.globalPosition.dx - p.startGlobal.dx) / scale;
    final dy = (d.globalPosition.dy - p.startGlobal.dy) / scale;
    if (p.which == 'end') {
      var ex = p.ox + p.ow + dx;
      var ey = p.oy + p.oh / 2 + dy;
      if (!HardwareKeyboard.instance.isAltPressed) {
        final s = _snapPoint(Offset(ex, ey), p.id);
        ex = s.dx;
        ey = s.dy;
      }
      el.width = math.max(40, (ex - p.ox).roundToDouble());
      el.height = math.max(
        2,
        ((ey - (p.oy + p.oh / 2)).abs() * 2 + p.oh).roundToDouble(),
      );
    } else {
      var sx = p.ox + dx;
      var sy = p.oy + p.oh / 2 + dy;
      if (!HardwareKeyboard.instance.isAltPressed) {
        final s = _snapPoint(Offset(sx, sy), p.id);
        sx = s.dx;
        sy = s.dy;
      }
      el.width = math.max(40, (p.ox + p.ow - sx).roundToDouble());
      el.x = sx.roundToDouble();
      el.y = (sy - p.oh / 2).roundToDouble();
    }
    setState(() {});
    _scheduleHistory();
  }

  // -------------------------------------------------------------------------
  // Context menus (right-click)
  // -------------------------------------------------------------------------

  void _showElementMenu(CanvasElement el, Offset position) async {
    if (!_selectedIds.contains(el.id)) _selectElement(el.id);
    // Cascading submenu loop: root shows categories; picking a category
    // opens its child menu to the right (PowerPoint-style), instead of one
    // very long flat list.
    final size = MediaQuery.sizeOf(context);
    var pos = position;
    var level = 0;
    while (true) {
      final value = await showMenu<String>(
        context: context,
        position: RelativeRect.fromLTRB(
          pos.dx,
          pos.dy,
          math.max(0, size.width - pos.dx),
          math.max(0, size.height - pos.dy),
        ),
        items: _elementMenuItems(level),
      );
      if (value == null) return;
      if (value.startsWith('sub:')) {
        level = switch (value) {
          'sub:group' => 1,
          'sub:arrange' => 2,
          _ => 3,
        };
        pos = Offset(
          math.min(pos.dx + 232, math.max(0, size.width - 232)),
          pos.dy,
        );
        continue;
      }
      switch (value) {
        case 'group':
          _groupSelection();
        case 'ungroup':
          _ungroupSelection();
        case 'lock':
          _toggleLockSelection();
        case 'forward':
          _orderSelection('forward');
        case 'front':
          _orderSelection('front');
        case 'backward':
          _orderSelection('backward');
        case 'back':
          _orderSelection('back');
        case 'merge-union':
          _mergeSelection(BooleanOp.union);
        case 'merge-combine':
          _mergeSelection(BooleanOp.combine);
        case 'merge-subtract':
          _mergeSelection(BooleanOp.subtract);
        case 'merge-intersect':
          _mergeSelection(BooleanOp.intersect);
        case 'duplicate':
          _duplicateElement(el.id);
        case 'delete':
          _removeElements([el.id]);
      }
      return;
    }
  }

  /// Menu row: custom vector icon + label.
  Widget _mi(MenuIconKind k, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MenuIcon(k, size: 16),
          const SizedBox(width: 10),
          Text(label),
        ],
      );

  /// Context-menu contents per level: 0 = root categories, 1 = group &
  /// lock, 2 = arrange, 3 = merge shapes.
  List<PopupMenuEntry<String>> _elementMenuItems(int level) {
    final theme = Theme.of(context);
    switch (level) {
      case 1:
        return [
          PopupMenuItem(
            value: 'group',
            enabled: _canGroup,
            child: _mi(MenuIconKind.group, 'Group (${_selectedIds.length})'),
          ),
          PopupMenuItem(
              value: 'ungroup',
              enabled: _canUngroup,
              child: _mi(MenuIconKind.ungroup, 'Ungroup')),
          PopupMenuItem(
            value: 'lock',
            child: _mi(
                _allSelectedLocked
                    ? MenuIconKind.unlock
                    : MenuIconKind.lock,
                _allSelectedLocked ? 'Unlock' : 'Lock'),
          ),
        ];
      case 2:
        return [
          PopupMenuItem(
              value: 'forward', child: _mi(MenuIconKind.bringForward, 'Bring forward')),
          PopupMenuItem(
              value: 'front', child: _mi(MenuIconKind.bringToFront, 'Bring to front')),
          PopupMenuItem(
              value: 'backward', child: _mi(MenuIconKind.sendBackward, 'Send backward')),
          PopupMenuItem(
              value: 'back', child: _mi(MenuIconKind.sendToBack, 'Send to back')),
        ];
      case 3:
        return [
          PopupMenuItem(
              value: 'merge-union',
              enabled: _canMerge,
              child: _mi(MenuIconKind.union, 'Union')),
          PopupMenuItem(
              value: 'merge-combine',
              enabled: _canMerge,
              child: _mi(MenuIconKind.combine, 'Combine')),
          PopupMenuItem(
              value: 'merge-subtract',
              enabled: _canMerge,
              child: _mi(MenuIconKind.subtract, 'Subtract')),
          PopupMenuItem(
              value: 'merge-intersect',
              enabled: _canMerge,
              child: _mi(MenuIconKind.intersect, 'Intersect')),
        ];
      default:
        return [
          const PopupMenuItem(
              value: 'sub:group',
              child: _MenuRow('Group & Lock', MenuIconKind.group)),
          const PopupMenuItem(
              value: 'sub:arrange',
              child: _MenuRow('Arrange', MenuIconKind.arrange)),
          const PopupMenuItem(
              value: 'sub:merge',
              child: _MenuRow('Merge shapes', MenuIconKind.merge)),
          const PopupMenuDivider(),
          PopupMenuItem(
              value: 'duplicate',
              child: _mi(MenuIconKind.duplicate, 'Duplicate')),
          PopupMenuItem(
            value: 'delete',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MenuIcon(MenuIconKind.delete,
                    size: 16, color: theme.colorScheme.error),
                const SizedBox(width: 10),
                Text('Delete',
                    style: TextStyle(color: theme.colorScheme.error)),
              ],
            ),
          ),
        ];
    }
  }

  void _showSlideMenu(int index, Offset position) {
    final size = MediaQuery.sizeOf(context);
    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        math.max(0, size.width - position.dx),
        math.max(0, size.height - position.dy),
      ),
      items: [
        const PopupMenuItem(value: 'add', child: Text('Add slide')),
        const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
        PopupMenuItem(
          value: 'delete',
          enabled: _slides.length > 1,
          child: Text('Delete',
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ),
      ],
    ).then((value) {
      switch (value) {
        case 'add':
          _addSlide();
        case 'duplicate':
          _duplicateSlideAt(index);
        case 'delete':
          _deleteSlideAt(index);
      }
    });
  }
}

/// Connector endpoint drag handle (28px circle straddling the endpoint,
/// web parity). Wrapped in a Positioned by the caller.
class _ConnectorEndpoint extends StatelessWidget {
  const _ConnectorEndpoint({
    required this.tooltip,
    required this.onPanStart,
    required this.onPanUpdate,
    required this.onPanEnd,
  });

  final String tooltip;
  final void Function(DragStartDetails) onPanStart;
  final void Function(DragUpdateDetails) onPanUpdate;
  final VoidCallback onPanEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onPanStart: onPanStart,
        onPanUpdate: onPanUpdate,
        onPanEnd: (_) => onPanEnd(),
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border.all(color: theme.colorScheme.primary, width: 4),
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

/// Rotate knob above the selected element (web: 80px circle with RotateCw).
class _RotateKnob extends StatelessWidget {
  const _RotateKnob({
    required this.color,
    required this.onPanStart,
    required this.onPanUpdate,
    required this.onPanEnd,
    this.size = 48,
    this.onDoubleTap,
    this.scale = 1,
  });

  final Color color;
  final void Function(DragStartDetails) onPanStart;
  final void Function(DragUpdateDetails) onPanUpdate;
  final VoidCallback onPanEnd;
  final double size;
  final VoidCallback? onDoubleTap;

  /// Stage downscale factor: border widths are divided by it so the ring
  /// stays a constant ~2.5px on screen.
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Drag to rotate · double-tap to reset · hold Alt for free angle',
      child: GestureDetector(
        onPanStart: onPanStart,
        onPanUpdate: onPanUpdate,
        onPanEnd: (_) => onPanEnd(),
        onDoubleTap: onDoubleTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border.all(
                color: color, width: (2.5 / scale).clamp(1.5, 8.0)),
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.45),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Icon(Icons.rotate_right, size: size * 0.55, color: color),
        ),
      ),
    );
  }
}

/// Context-menu row for submenu categories: icon + label + chevron.
class _MenuRow extends StatelessWidget {
  const _MenuRow(this.label, this.icon);

  final String label;
  final MenuIconKind icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MenuIcon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 10),
        Text(label),
        const SizedBox(width: 10),
        Icon(
          Icons.chevron_right,
          size: 16,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ],
    );
  }
}
