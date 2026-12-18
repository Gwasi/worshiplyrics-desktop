part of 'canvas_editor_page.dart';

/// Right sidebar (Design | Layers tabs) + color/filters dialogs.
/// Port of the design sidebar in src/pages/Canvases.tsx.
extension EditorPanels on _CanvasEditorPageState {
  static const _panelWidth = 288.0;

  Widget _buildRightPanel(ThemeData theme) {
    return Container(
      width: _panelWidth,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(left: BorderSide(color: theme.colorScheme.outline)),
      ),
      child: Column(
        children: [
          // Tab header: Design | Layers
          Container(
            decoration: BoxDecoration(
              border: Border(
                  bottom: BorderSide(color: theme.colorScheme.outline)),
            ),
            child: Row(
              children: [
                for (final tab in const ['design', 'layers'])
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _sideTab = tab),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: _sideTab == tab
                                  ? theme.colorScheme.primary
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                        ),
                        child: Center(
                          child: Text(
                            tab == 'design' ? 'Design' : 'Layers',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: _sideTab == tab
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child:
                  _sideTab == 'design' ? _buildDesignTab(theme) : _buildLayersTab(theme),
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Design tab
  // -------------------------------------------------------------------------

  Widget _buildDesignTab(ThemeData theme) {
    final slide = _slide;
    final selected = _selected;

    // Sync bound fields (external changes refresh the inputs).
    _syncText(
        _bgYoutubeCtrl,
        _slides.isNotEmpty
            ? (_slides.first.background.youtubeUrl ?? '')
            : '');
    if (selected is CanvasImageElement) {
      _syncText(_elUrlCtrl, (selected as CanvasImageElement).url);
    } else if (selected is CanvasYoutubeElement) {
      _syncText(_elUrlCtrl, (selected as CanvasYoutubeElement).url);
    } else if (selected == null) {
      _syncText(_elUrlCtrl, '');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ---- Slide section ----
        _panelLabel(theme, 'Slide'),
        const SizedBox(height: 8),
        _labeledRow(theme, 'Background color',
          _ColorSwatch(
            color: parseCanvasColor(slide.background.color) ?? Colors.black,
            onTap: () => _showColorPicker(
              slide.background.color ?? '#000000',
              (hex) {
                setState(() => slide.background.color = hex);
                _scheduleHistory();
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Background image (upload) — extension over the web editor per the
        // native checklist; the model already supports background.imageUrl.
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _uploading
                    ? null
                    : () async {
                        final url = await _pickUpload();
                        if (url != null) {
                          setState(
                              () => slide.background.imageUrl = url);
                          _scheduleHistory();
                        }
                      },
                icon: _uploading
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.upload, size: 14),
                label: const Text('Background image'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
              ),
            ),
            if ((slide.background.imageUrl ?? '').isNotEmpty) ...[
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Remove background image',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 16),
                onPressed: () {
                  setState(() => slide.background.imageUrl = null);
                  _scheduleHistory();
                },
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Text('YouTube background (all slides)',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 4),
        TextField(
          controller: _bgYoutubeCtrl,
          style: theme.textTheme.bodySmall,
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'https://youtube.com/watch?v=…',
            contentPadding:
                EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          ),
          onChanged: (url) {
            // Deck-wide: every slide shares the background video (web).
            for (final s in _slides) {
              s.background.youtubeUrl = url;
            }
            _scheduleHistory();
          },
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Divider(height: 1),
        ),

        // ---- Selected element sections ----
        if (selected == null)
          Text(
            'Select an element on the canvas to edit its design.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          )
        else if (selected is CanvasTextElement)
          _buildTextSection(theme, selected)
        else if (selected is CanvasShapeElement)
          _buildShapeSection(theme, selected)
        else if (selected is CanvasYoutubeElement)
          _buildYoutubeSection(theme, selected)
        else if (selected is CanvasImageElement)
          _buildImageSection(theme, selected)
        else if (selected is CanvasPathElement)
          _buildPathSection(theme, selected),

        // ---- Effect (all selected elements) ----
        if (selected != null) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1),
          ),
          _panelLabel(theme, 'Effect'),
          const SizedBox(height: 8),
          _panelDropdown(
            theme,
            value: selected.effect ?? '',
            items: [
              const DropdownMenuItem(value: '', child: Text('None')),
              for (final e in elementEffects)
                DropdownMenuItem(value: e.value, child: Text(e.label)),
            ],
            onChanged: (v) {
              final effect = (v == null || v.isEmpty) ? null : v;
              _mutateAllSelected((el) {
                el.effect = effect;
                if (effect == null) el.effectSpeed = null;
              });
            },
          ),
          if (selected.effect != null) ...[
            const SizedBox(height: 8),
            _panelDropdown(
              theme,
              value: selected.effectSpeed ?? 'normal',
              items: const [
                DropdownMenuItem(value: 'very-slow', child: Text('Very slow')),
                DropdownMenuItem(value: 'slow', child: Text('Slow')),
                DropdownMenuItem(value: 'normal', child: Text('Normal')),
                DropdownMenuItem(value: 'fast', child: Text('Fast')),
              ],
              onChanged: (v) {
                final speed = v ?? 'normal';
                _mutateAllSelected((el) => el.effectSpeed = speed);
              },
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Effects pause while an object is selected.',
            style: theme.textTheme.labelSmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _removeElements([selected!.id]),
            icon: const Icon(Icons.delete_outline, size: 16),
            label: const Text('Delete element'),
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTextSection(ThemeData theme, CanvasTextElement el) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panelLabel(theme, 'Text'),
        const SizedBox(height: 8),
        _labeledRow(
          theme,
          'Color',
          _ColorSwatch(
            color: parseCanvasColor(el.color) ?? Colors.white,
            onTap: () => _showColorPicker(el.color, (hex) {
              el.color = hex;
              setState(() {});
              _scheduleHistory();
            }),
          ),
        ),
        const SizedBox(height: 8),
        _labeledRow(
          theme,
          'Font',
          SizedBox(
            width: 150,
            child: _FontDropdown(
              value: el.fontFamily ?? '',
              onChanged: (v) {
                el.fontFamily = v.isEmpty ? null : v;
                setState(() {});
                _scheduleHistory();
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        _labeledRow(
          theme,
          'Font size',
          SizedBox(
            width: 80,
            child: _NumberField(
              controller: _fontSizeCtrl,
              syncValue: el.fontSize,
              hint: 'px',
              onChanged: (v) {
                final size = double.tryParse(v);
                if (size != null && size > 0) {
                  el.fontSize = size;
                  setState(() {});
                  _scheduleHistory();
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        _labeledRow(
          theme,
          'Line spacing',
          SizedBox(
            width: 80,
            child: _NumberField(
              controller: _lineHeightCtrl,
              syncValue: el.lineHeight ?? 1.15,
              hint: '×',
              onChanged: (v) {
                final lh = double.tryParse(v) ?? 1.15;
                el.lineHeight = lh.clamp(0.5, 4).toDouble();
                setState(() {});
                _scheduleHistory();
              },
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final v in const [1.0, 1.15, 1.5, 2.0])
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: (el.lineHeight ?? 1.15) == v
                    ? FilledButton(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                        ),
                        onPressed: () {
                          el.lineHeight = v;
                          setState(() {});
                          _scheduleHistory();
                        },
                        child: Text('$v'),
                      )
                    : OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                        ),
                        onPressed: () {
                          el.lineHeight = v;
                          setState(() {});
                          _scheduleHistory();
                        },
                        child: Text('$v'),
                      ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _IconToggle(
              active: el.fontWeight >= 700,
              icon: Icons.format_bold,
              tooltip: 'Bold',
              onTap: () {
                el.fontWeight = el.fontWeight >= 700 ? 400 : 700;
                setState(() {});
                _scheduleHistory();
              },
            ),
            const SizedBox(width: 8),
            for (final entry in const [
              (TextAlign.left, Icons.format_align_left),
              (TextAlign.center, Icons.format_align_center),
              (TextAlign.right, Icons.format_align_right),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: _IconToggle(
                  active: el.align == entry.$1,
                  icon: entry.$2,
                  tooltip: entry.$1.name,
                  onTap: () {
                    el.align = entry.$1;
                    setState(() {});
                    _scheduleHistory();
                  },
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildShapeSection(ThemeData theme, CanvasShapeElement el) {
    final isConnector =
        el.shape == ShapeKind.line || el.shape == ShapeKind.arrow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panelLabel(theme, 'Shape'),
        if (!isConnector) ...[
          const SizedBox(height: 8),
          _labeledRow(
            theme,
            'Fill',
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () {
                    el.fill =
                        el.fill.toLowerCase() == 'transparent' ? '#3b82f6' : 'transparent';
                    setState(() {});
                    _scheduleHistory();
                  },
                  child: const Text('None'),
                ),
                const SizedBox(width: 4),
                _ColorSwatch(
                  color: parseCanvasColor(el.fill) ??
                      (el.fill.toLowerCase() == 'transparent'
                          ? Colors.transparent
                          : const Color(0xFF3B82F6)),
                  onTap: () => _showColorPicker(
                      el.fill.startsWith('#') ? el.fill : '#3b82f6', (hex) {
                    el.fill = hex;
                    setState(() {});
                    _scheduleHistory();
                  }),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        _labeledRow(
          theme,
          'Border color',
          _ColorSwatch(
            color: parseCanvasColor(el.stroke) ?? Colors.black,
            onTap: () => _showColorPicker(el.stroke, (hex) {
              el.stroke = hex;
              setState(() {});
              _scheduleHistory();
            }),
          ),
        ),
        const SizedBox(height: 8),
        _labeledRow(
          theme,
          isConnector ? 'Thickness' : 'Border',
          SizedBox(
            width: 80,
            child: _NumberField(
              controller: _strokeWidthCtrl,
              syncValue: el.strokeWidth,
              hint: 'px',
              onChanged: (v) {
                final w = double.tryParse(v);
                if (w != null) {
                  el.strokeWidth = w.clamp(0, 80).toDouble();
                  setState(() {});
                  _scheduleHistory();
                }
              },
            ),
          ),
        ),
        if (el.shape == ShapeKind.roundedRectangle) ...[
          const SizedBox(height: 8),
          _labeledRow(
            theme,
            'Corner radius',
            SizedBox(
              width: 80,
              child: _NumberField(
                controller: _radiusCtrl,
                syncValue: el.radius ?? 24,
                hint: 'px',
                onChanged: (v) {
                  final r = double.tryParse(v);
                  if (r != null) {
                    el.radius = r.clamp(0, 400).toDouble();
                    setState(() {});
                    _scheduleHistory();
                  }
                },
              ),
            ),
          ),
        ],
        if (isConnector) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Text('Bend', style: theme.textTheme.bodySmall),
              const Spacer(),
              Text('${el.curve ?? 0}',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
          Slider(
            value: (el.curve ?? 0).toDouble(),
            min: -100,
            max: 100,
            divisions: 40, // 5% steps
            onChanged: (v) {
              // Snap bend to 5% steps, and to flat when near zero (web).
              final snapped = (v / 5).round() * 5;
              el.curve = snapped.abs() <= 5 ? 0.0 : snapped.toDouble();
              setState(() {});
              _scheduleHistory();
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
              onPressed: () {
                el.curve = 0;
                setState(() {});
                _scheduleHistory();
              },
              child: const Text('Straighten'),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Text('Opacity', style: theme.textTheme.bodySmall),
            const Spacer(),
            Text('${(el.opacity * 100).round()}%',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
        Slider(
          value: (el.opacity * 100).clamp(0.0, 100.0),
          min: 0,
          max: 100,
          divisions: 100,
          label: '${(el.opacity * 100).round()}%',
          onChanged: (v) {
            el.opacity = (v / 100).clamp(0.0, 1.0);
            setState(() {});
            _scheduleHistory();
          },
        ),
      ],
    );
  }

  Widget _buildYoutubeSection(ThemeData theme, CanvasYoutubeElement el) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panelLabel(theme, 'Video'),
        const SizedBox(height: 8),
        TextField(
          controller: _elUrlCtrl,
          style: theme.textTheme.bodySmall,
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'YouTube URL',
            contentPadding:
                EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          ),
          onChanged: (v) {
            el.url = v;
            _scheduleHistory();
          },
        ),
        const SizedBox(height: 6),
        Text(
          'YouTube cannot be embedded in the native app — the thumbnail is '
          'shown and tapping opens the video in the browser.',
          style: theme.textTheme.labelSmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _buildImageSection(ThemeData theme, CanvasImageElement el) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panelLabel(theme, 'Image'),
        const SizedBox(height: 8),
        TextField(
          controller: _elUrlCtrl,
          style: theme.textTheme.bodySmall,
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'Image URL',
            contentPadding:
                EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          ),
          onChanged: (v) {
            el.url = v;
            _scheduleHistory();
          },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _uploading
              ? null
              : () async {
                  final url = await _pickUpload();
                  if (url != null) {
                    setState(() {
                      el.url = url;
                      el.crop = null; // replacement resets the crop (web)
                    });
                    _scheduleHistory();
                  }
                },
          icon: _uploading
              ? const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.upload, size: 14),
          label: Text(_uploading ? 'Uploading…' : 'Upload (ImgBB)'),
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(vertical: 8),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _openCropDialog(el),
                icon: const Icon(Icons.crop, size: 14),
                label: const Text('Crop'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
              ),
            ),
            if (el.crop != null) ...[
              const SizedBox(width: 6),
              TextButton(
                onPressed: () {
                  setState(() => el.crop = null);
                  _scheduleHistory();
                },
                child: const Text('Reset'),
              ),
            ],
          ],
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Divider(height: 1),
        ),
        _panelLabel(theme, 'Enhance — scan cleanup'),
        const SizedBox(height: 6),
        _filtersControls(el, () {
          setState(() {});
          _scheduleHistory();
        }),
      ],
    );
  }

  Widget _buildPathSection(ThemeData theme, CanvasPathElement el) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panelLabel(theme, 'Merged shape'),
        const SizedBox(height: 8),
        _labeledRow(
          theme,
          'Fill',
          _ColorSwatch(
            color: parseCanvasColor(el.fill) ?? Colors.white,
            onTap: () => _showColorPicker(el.fill, (hex) {
              el.fill = hex;
              setState(() {});
              _scheduleHistory();
            }),
          ),
        ),
        const SizedBox(height: 8),
        _labeledRow(
          theme,
          'Border color',
          _ColorSwatch(
            color: parseCanvasColor(el.stroke) ?? Colors.black,
            onTap: () => _showColorPicker(el.stroke, (hex) {
              el.stroke = hex;
              setState(() {});
              _scheduleHistory();
            }),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text('Opacity', style: theme.textTheme.bodySmall),
            const Spacer(),
            Text('${(el.opacity * 100).round()}%',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
        Slider(
          value: (el.opacity * 100).clamp(0.0, 100.0),
          min: 0,
          max: 100,
          divisions: 100,
          onChanged: (v) {
            el.opacity = (v / 100).clamp(0.0, 1.0);
            setState(() {});
            _scheduleHistory();
          },
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Layers tab
  // -------------------------------------------------------------------------

  Widget _buildLayersTab(ThemeData theme) {
    final elements = _slide.elements;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Layers (${elements.length})',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _SmallButton(
              label: 'Group',
              onPressed: _canGroup ? _groupSelection : null,
            ),
            const SizedBox(width: 4),
            _SmallButton(
              label: 'Ungroup',
              onPressed: _canUngroup ? _ungroupSelection : null,
            ),
            const SizedBox(width: 4),
            _SmallButton(
              label: _allSelectedLocked ? 'Unlock' : 'Lock',
              onPressed:
                  _selectedIds.isEmpty ? null : _toggleLockSelection,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _SmallButton(
                label: 'Front',
                onPressed: _selectedIds.isEmpty
                    ? null
                    : () => _orderSelection('front')),
            const SizedBox(width: 4),
            _SmallButton(
                label: '↑',
                tooltip: 'Bring forward',
                onPressed: _selectedIds.isEmpty
                    ? null
                    : () => _orderSelection('forward')),
            const SizedBox(width: 4),
            _SmallButton(
                label: '↓',
                tooltip: 'Send backward',
                onPressed: _selectedIds.isEmpty
                    ? null
                    : () => _orderSelection('backward')),
            const SizedBox(width: 4),
            _SmallButton(
                label: 'Back',
                onPressed: _selectedIds.isEmpty
                    ? null
                    : () => _orderSelection('back')),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final op in booleanOps)
              Expanded(
                child: _SmallButton(
                  label: op.label,
                  onPressed: _canMerge
                      ? () => _mergeSelection(op.value)
                      : null,
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Shift/Ctrl-click to select multiple. Merge needs 2+ shapes.',
          style: theme.textTheme.labelSmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        if (elements.isEmpty)
          Text(
            'No elements on this slide yet.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          )
        else
          // Topmost layer first (web reverses the element order).
          for (final el in elements.reversed) _buildLayerRow(theme, el),
      ],
    );
  }

  Widget _buildLayerRow(ThemeData theme, CanvasElement el) {
    final selected = _selectedIds.contains(el.id);
    return Material(
      color: selected
          ? theme.colorScheme.primary.withOpacity(0.1)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTapDown: (d) {
          final additive = HardwareKeyboard.instance.isShiftPressed ||
              HardwareKeyboard.instance.isControlPressed;
          _selectElement(el.id, additive: additive);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: [
              Icon(_layerIcon(el), size: 14, color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _layerLabel(el),
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: selected
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
              if (el.groupId != null)
                Icon(Icons.groups,
                    size: 12,
                    color: theme.colorScheme.onSurfaceVariant
                        .withOpacity(0.6)),
              _RowIconButton(
                icon: el.locked ? Icons.lock : Icons.lock_open,
                tooltip: el.locked ? 'Unlock' : 'Lock',
                onTap: () => _setLocked([el.id], !el.locked),
              ),
              _RowIconButton(
                icon: Icons.keyboard_arrow_up,
                tooltip: 'Bring forward',
                onTap: () => _moveElement(el.id, 1),
              ),
              _RowIconButton(
                icon: Icons.keyboard_arrow_down,
                tooltip: 'Send backward',
                onTap: () => _moveElement(el.id, -1),
              ),
              _RowIconButton(
                icon: Icons.delete_outline,
                tooltip: 'Delete',
                color: theme.colorScheme.error,
                onTap: () => _removeElements([el.id]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _layerIcon(CanvasElement el) {
    if (el is CanvasTextElement) return Icons.text_fields;
    if (el is CanvasImageElement) return Icons.image_outlined;
    if (el is CanvasYoutubeElement) return Icons.smart_display_outlined;
    if (el is CanvasPathElement) return Icons.category_outlined;
    if (el is CanvasShapeElement) {
      return switch (el.shape) {
        ShapeKind.circle => Icons.circle_outlined,
        ShapeKind.roundedRectangle => Icons.rounded_corner,
        ShapeKind.arrow => Icons.arrow_outward,
        ShapeKind.line => Icons.remove,
        ShapeKind.rectangle => Icons.square_outlined,
      };
    }
    return Icons.help_outline;
  }

  String _layerLabel(CanvasElement el) {
    if (el is CanvasTextElement) {
      final t = el.text.length > 24 ? el.text.substring(0, 24) : el.text;
      return t.isEmpty ? 'Text' : t;
    }
    if (el is CanvasImageElement) return 'Image';
    if (el is CanvasYoutubeElement) return 'Video';
    if (el is CanvasPathElement) return 'Merged shape';
    if (el is CanvasShapeElement) {
      return switch (el.shape) {
        ShapeKind.line => 'Line',
        ShapeKind.arrow => 'Arrow',
        ShapeKind.circle => 'Circle',
        ShapeKind.roundedRectangle => 'Rounded rect',
        ShapeKind.rectangle => 'Rectangle',
      };
    }
    return 'Element';
  }

  // -------------------------------------------------------------------------
  // Filters (Enhance) — shared by the design panel and the toolbar dialog.
  // -------------------------------------------------------------------------

  Widget _filtersControls(CanvasImageElement img, VoidCallback onChanged) {
    final theme = Theme.of(context);
    // Presets are constructed fresh (the model's const presets must not be
    // mutated).
    ImageFilters presetCleanup() => ImageFilters(
          brightness: 115,
          contrast: 160,
          saturate: 0,
          grayscale: 100,
        );
    ImageFilters presetHighContrast() => ImageFilters(
          brightness: 120,
          contrast: 200,
          saturate: 0,
          grayscale: 100,
        );
    ImageFilters presetInvert() => ImageFilters(
          brightness: 110,
          contrast: 150,
          saturate: 0,
          grayscale: 100,
          invert: 100,
        );

    void setFilter(String key, double value) {
      final f = img.filters ?? ImageFilters();
      switch (key) {
        case 'brightness':
          f.brightness = value;
        case 'contrast':
          f.contrast = value;
        case 'grayscale':
          f.grayscale = value;
        case 'invert':
          f.invert = value;
        case 'blur':
          f.blur = value;
      }
      img.filters = f;
      onChanged();
    }

    Widget sliderRow(String label, double value, double min, double max,
        String unit, void Function(double) onChanged_) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(label, style: theme.textTheme.bodySmall),
              const Spacer(),
              Text('${value.round()}$unit',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: ((max - min)).round(),
            onChanged: onChanged_,
          ),
        ],
      );
    }

    final f = img.filters;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  img.filters = presetCleanup();
                  onChanged();
                },
                child: const Text('Document'),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  img.filters = presetHighContrast();
                  onChanged();
                },
                child: const Text('Crisp B&W'),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  img.filters = presetInvert();
                  onChanged();
                },
                child: const Text('Invert'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        sliderRow('Brightness', (f?.brightness ?? 100).toDouble(), 0, 200, '%',
            (v) => setFilter('brightness', v)),
        sliderRow('Contrast', (f?.contrast ?? 100).toDouble(), 0, 200, '%',
            (v) => setFilter('contrast', v)),
        sliderRow('Grayscale', (f?.grayscale ?? 0).toDouble(), 0, 100, '%',
            (v) => setFilter('grayscale', v)),
        sliderRow('Invert', (f?.invert ?? 0).toDouble(), 0, 100, '%',
            (v) => setFilter('invert', v)),
        sliderRow('Blur', (f?.blur ?? 0).toDouble(), 0, 10, 'px',
            (v) => setFilter('blur', v)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () {
              img.filters = null;
              onChanged();
            },
            child: const Text('Reset filters'),
          ),
        ),
      ],
    );
  }

  Future<void> _showFiltersDialog(CanvasImageElement img) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Enhance image'),
            content: SizedBox(
              width: 320,
              child: SingleChildScrollView(
                child: _filtersControls(img, () {
                  setState(() {});
                  _scheduleHistory();
                  setDialogState(() {});
                }),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text('Done',
                    style: TextStyle(color: theme.colorScheme.primary)),
              ),
            ],
          ),
        );
      },
    );
  }

  // -------------------------------------------------------------------------
  // Color picker (native replacement for <input type="color">)
  // -------------------------------------------------------------------------

  Future<void> _showColorPicker(
      String current, ValueChanged<String> onPick) async {
    const swatches = [
      '#000000', '#ffffff', '#3b82f6', '#ef4444', '#22c55e', '#eab308',
      '#f97316', '#a855f7', '#ec4899', '#14b8a6', '#64748b', '#78350f',
    ];
    final hexCtrl = TextEditingController(text: current);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          title: const Text('Color'),
          content: SizedBox(
            width: 280,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final hex in swatches)
                      InkWell(
                        onTap: () => Navigator.of(dialogContext).pop(hex),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: parseCanvasColor(hex),
                            border: Border.all(
                              color: theme.colorScheme.outline,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: hexCtrl,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: '#3b82f6',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  ),
                  onSubmitted: (v) => Navigator.of(dialogContext).pop(v.trim()),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(hexCtrl.text.trim()),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
    hexCtrl.dispose();
    if (result == null || result.isEmpty) return;
    if (parseCanvasColor(result) == null &&
        result.toLowerCase() != 'transparent') {
      return;
    }
    onPick(result.toLowerCase());
  }

  // -------------------------------------------------------------------------
  // Small panel helpers
  // -------------------------------------------------------------------------

  void _syncText(TextEditingController c, String v) {
    if (c.text != v) c.text = v;
  }

  void _mutateAllSelected(void Function(CanvasElement el) fn) {
    for (final id in List<String>.of(_selectedIds)) {
      final el = _elementById(id);
      if (el != null) fn(el);
    }
    setState(() {});
    _scheduleHistory();
  }

  Widget _panelLabel(ThemeData theme, String text) => Text(
        text.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      );

  /// Bordered dropdown used inside the panels (plain [DropdownButton] so it
  /// compiles across Flutter versions without the FormField value/initialValue
  /// parameter churn).
  Widget _panelDropdown(
    ThemeData theme, {
    required String value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isDense: true,
          isExpanded: true,
          value: items.any((i) => i.value == value) ? value : null,
          style:
              theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurface),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _labeledRow(ThemeData theme, String label, Widget control) => Row(
        children: [
          Expanded(
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          control,
        ],
      );
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({required this.color, required this.onTap});
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        width: 32,
        height: 24,
        decoration: BoxDecoration(
          color: color,
          border: Border.all(color: Theme.of(context).colorScheme.outline),
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );
  }
}

class _IconToggle extends StatelessWidget {
  const _IconToggle({
    required this.active,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  final bool active;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: active
                ? theme.colorScheme.primary
                : Colors.transparent,
            border: Border.all(color: theme.colorScheme.outline),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(
            icon,
            size: 16,
            color: active
                ? theme.colorScheme.onPrimary
                : theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({required this.label, this.onPressed, this.tooltip});
  final String label;
  final VoidCallback? onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label, style: Theme.of(context).textTheme.labelSmall),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

class _RowIconButton extends StatelessWidget {
  const _RowIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.color,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Icon(icon,
              size: 14, color: color ?? Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
