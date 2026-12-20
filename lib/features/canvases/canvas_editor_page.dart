import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../widgets/menu_icons.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/lisu_keyboard.dart';
import '../../core/utils.dart';
import '../../models/canvas.dart';
import '../../models/content_models.dart';
import '../../services/app_log.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../state/editor_chrome.dart';
import 'canvas_fonts.dart';
import 'canvas_stage.dart';
import 'image_crop_dialog.dart';
import 'shape_boolean.dart';

part 'editor_panels.dart';
part 'editor_stage.dart';

/// Shared canvas editor — port of the Editor component in src/pages/Canvases.tsx.
///
/// Used by BOTH collection pages (decks and hymns, separated by
/// [CanvasEditorPage.kind] per the project rules) — the same editing and
/// presentation tools for both formats. Renders full-bleed inside the
/// collection page and toggles [EditorChromeController.editorOpen] while
/// open so the app shell hides the header + bottom bar.
class CanvasEditorPage extends StatefulWidget {
  const CanvasEditorPage({
    super.key,
    required this.kind,
    this.initial,
    required this.onClose,
  });

  final CanvasKind kind;

  /// Existing canvas to edit; null creates a new one on save.
  final Canvas? initial;

  final VoidCallback onClose;

  @override
  State<CanvasEditorPage> createState() => _CanvasEditorPageState();
}

// ---------------------------------------------------------------------------
// Default element factories — exact defaults from Canvases.tsx (newTextEl,
// newImageEl, newYoutubeEl, newShapeEl).
// ---------------------------------------------------------------------------

CanvasTextElement newTextEl() => CanvasTextElement(
      id: newId(),
      x: 200,
      y: 400,
      width: 1520,
      height: 220,
      text: 'Click to edit',
      fontSize: 88,
      color: '#ffffff',
      fontWeight: 700,
      align: TextAlign.center,
    );

CanvasImageElement newImageEl(String url) => CanvasImageElement(
      id: newId(),
      x: 560,
      y: 240,
      width: 800,
      height: 600,
      url: url,
    );

CanvasYoutubeElement newYoutubeEl(String url) => CanvasYoutubeElement(
      id: newId(),
      x: 460,
      y: 200,
      width: 1000,
      height: 563,
      url: url,
    );

CanvasShapeElement newShapeEl(ShapeKind shape) {
  if (shape == ShapeKind.line) {
    return CanvasShapeElement(
      id: newId(),
      shape: shape,
      x: 360,
      y: 520,
      width: 1200,
      height: 8,
      fill: 'transparent',
      stroke: '#ffffff',
      strokeWidth: 8,
    );
  }
  if (shape == ShapeKind.arrow) {
    return CanvasShapeElement(
      id: newId(),
      shape: shape,
      x: 460,
      y: 480,
      width: 1000,
      height: 200,
      fill: 'transparent',
      stroke: '#ffffff',
      strokeWidth: 12,
      arrowAngle: 0,
    );
  }
  return CanvasShapeElement(
    id: newId(),
    shape: shape,
    x: 460,
    y: 300,
    width: shape == ShapeKind.circle ? 480 : 1000,
    height: 480,
    fill: '#3b82f6',
    stroke: '#ffffff',
    strokeWidth: 0,
    radius: shape == ShapeKind.roundedRectangle ? 40 : 0,
  );
}

// ---------------------------------------------------------------------------
// Editor state
// ---------------------------------------------------------------------------

class _CanvasEditorPageState extends State<CanvasEditorPage> {
  final _service = CanvasesService();
  final _upload = UploadService();
  late final EditorChromeController _chrome;

  // Meta fields.
  late final TextEditingController _titleCtrl =
      TextEditingController(text: widget.initial?.title ?? (widget.kind == CanvasKind.hymn ? 'Untitled hymn' : 'Untitled deck'));
  late final TextEditingController _hymnNumberCtrl =
      TextEditingController(text: widget.initial?.hymnNumber ?? '');
  late String _language = widget.initial?.language ?? '';
  late bool _isPublic = widget.initial?.isPublic ?? false;
  String _hymnSuggestion = '';

  // Slides + selection.
  late List<Slide> _slides;
  int _current = 0;
  final List<String> _selectedIds = [];
  String? _editingId;
  TextEditingController? _editController;
  FocusNode? _editFocusNode;
  bool _editingDisposing = false;

  // UI state.
  String _sideTab = 'design'; // 'design' | 'layers'
  bool _lisuKeyboard = false;
  double _zoom = 1;
  bool _uploading = false;
  bool _saving = false;
  /// Inline save failure (shown under the app bar — no toasts by design).
  String? _saveError;
  bool _immersive = false;

  // Field controllers (kept in sync with the selected element in build).
  final TextEditingController _elUrlCtrl = TextEditingController();
  final TextEditingController _bgYoutubeCtrl = TextEditingController();
  final TextEditingController _fontSizeCtrl = TextEditingController();
  final TextEditingController _lineHeightCtrl = TextEditingController();
  final TextEditingController _strokeWidthCtrl = TextEditingController();
  final TextEditingController _radiusCtrl = TextEditingController();

  // Inline text editor.
  // Undo/redo history (debounced JSON snapshots, like the web's 350ms timer).
  final List<List<Slide>> _history = [];
  final List<String> _historyJson = [];
  int _historyIndex = -1;
  Timer? _historyTimer;

  // Pointer interaction state.
  final GlobalKey _stageKey = GlobalKey();
  double _currentScale = 1;

  /// Live angle shown in the badge while rotating an element.
  double? _rotateHintDeg;
  _DragState? _drag;
  _ResizeState? _resize;
  _RotateState? _rotate;
  _EndpointState? _endpoint;

  static const double _snapGrid = 20;
  static const double _snapDist = 14;

  bool get _isHymn => widget.kind == CanvasKind.hymn;
  Slide get _slide => _slides[_current];
  String? get _selectedId =>
      _selectedIds.isEmpty ? null : _selectedIds.last;

  CanvasElement? _elementById(String? id) {
    if (id == null) return null;
    for (final e in _slide.elements) {
      if (e.id == id) return e;
    }
    return null;
  }

  CanvasElement? get _selected => _elementById(_selectedId);
  List<CanvasElement> get _selectedElements =>
      _slide.elements.where((e) => _selectedIds.contains(e.id)).toList();

  @override
  void initState() {
    super.initState();
    debugPrint('[editor] initState (initial slides: '
        '${widget.initial?.slides.length ?? 0})');
    _chrome = context.read<EditorChromeController>();
    _chrome.setEditorOpen(true);

    _slides = widget.initial != null && widget.initial!.slides.isNotEmpty
        ? [
            for (final s in widget.initial!.slides) Slide.fromJson(s.toJson()),
          ]
        : [newSlide()];
    _history.add(_snapshot());
    _historyJson.add(_encode(_slides));
    _historyIndex = 0;

    _loadLisuPref();
    if (_isHymn) _loadHymnSuggestion();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
  }

  @override
  void dispose() {
    debugPrint('[editor] dispose (slides lost: ${_slides.length})');
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _historyTimer?.cancel();
    if (_immersive) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _chrome.setEditorOpen(false);
    _titleCtrl.dispose();
    _hymnNumberCtrl.dispose();
    _elUrlCtrl.dispose();
    _bgYoutubeCtrl.dispose();
    _fontSizeCtrl.dispose();
    _lineHeightCtrl.dispose();
    _strokeWidthCtrl.dispose();
    _radiusCtrl.dispose();
    // Null the fields first: a pending _stopEditing post-frame callback must
    // not dispose the same controller/node twice, and the focus listener
    // must not try to commit while tearing down.
    final editController = _editController;
    final editFocus = _editFocusNode;
    _editController = null;
    _editFocusNode = null;
    _editingId = null;
    _disposeOnce(editController, () => editController?.dispose());
    _disposeOnce(editFocus, () => editFocus?.dispose());
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Lisu keyboard toggle (persisted under 'lisuKeyboard', '1'/'0' like web)
  // -------------------------------------------------------------------------

  Future<void> _loadLisuPref() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _lisuKeyboard = prefs.getString('lisuKeyboard') == '1');
  }

  Future<void> _setLisuKeyboard(bool value) async {
    setState(() => _lisuKeyboard = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lisuKeyboard', value ? '1' : '0');
  }

  // -------------------------------------------------------------------------
  // History (undo / redo)
  // -------------------------------------------------------------------------

  List<Slide> _snapshot() =>
      [for (final s in _slides) Slide.fromJson(s.toJson())];

  String _encode(List<Slide> slides) =>
      jsonEncode(slides.map((s) => s.toJson()).toList());

  void _scheduleHistory() {
    _historyTimer?.cancel();
    _historyTimer = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final json = _encode(_slides);
      if (_historyIndex >= 0 &&
          _historyIndex < _historyJson.length &&
          _historyJson[_historyIndex] == json) {
        return;
      }
      if (_historyIndex < _history.length - 1) {
        _history.removeRange(_historyIndex + 1, _history.length);
        _historyJson.removeRange(_historyIndex + 1, _historyJson.length);
      }
      _history.add(_snapshot());
      _historyJson.add(json);
      if (_history.length > 60) {
        _history.removeAt(0);
        _historyJson.removeAt(0);
      }
      _historyIndex = _history.length - 1;
      setState(() {});
    });
  }

  bool get _canUndo => _historyIndex > 0;
  bool get _canRedo => _historyIndex < _history.length - 1;

  void _jumpHistory(int dir) {
    final to = _historyIndex + dir;
    if (to < 0 || to >= _history.length) return;
    _historyIndex = to;
    _historyTimer?.cancel();
    setState(() {
      _slides = [for (final s in _history[to]) Slide.fromJson(s.toJson())];
      _current = _current.clamp(0, _slides.length - 1);
      _selectedIds.clear();
      _stopEditing();
    });
  }

  void _undo() => _jumpHistory(-1);
  void _redo() => _jumpHistory(1);

  // -------------------------------------------------------------------------
  // Global keys: Ctrl/Cmd+Z, Ctrl+Shift+Z, Ctrl+Y, Delete/Backspace
  // -------------------------------------------------------------------------

  bool _handleHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final kb = HardwareKeyboard.instance;
    final ctrl = kb.isControlPressed || kb.isMetaPressed;
    if (ctrl) {
      if (event.logicalKey == LogicalKeyboardKey.keyZ) {
        if (kb.isShiftPressed) {
          _redo();
        } else {
          _undo();
        }
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyY) {
        _redo();
        return true;
      }
      return false;
    }
    if (event.logicalKey == LogicalKeyboardKey.delete ||
        event.logicalKey == LogicalKeyboardKey.backspace) {
      if (_isTypingInField()) return false;
      if (_selectedIds.isEmpty) return false;
      // Locked elements are not removed by the Delete key.
      final removable = _selectedIds
          .where((id) => !(_elementById(id)?.locked ?? true))
          .toList();
      if (removable.isEmpty) return false;
      _removeElements(removable);
      return true;
    }
    return false;
  }

  bool _isTypingInField() {
    if (_editingId != null) return true;
    final node = FocusManager.instance.primaryFocus;
    final ctx = node?.context;
    if (ctx == null) return false;
    return ctx.findAncestorStateOfType<EditableTextState>() != null;
  }

  // -------------------------------------------------------------------------
  // Selection / group / lock
  // -------------------------------------------------------------------------

  /// Ids that must be selected together with `id` (its whole group).
  List<String> _groupPeers(String id) {
    final el = _elementById(id);
    if (el?.groupId == null) return [id];
    return _slide.elements
        .where((e) => e.groupId == el!.groupId)
        .map((e) => e.id)
        .toList();
  }

  void _selectElement(String id, {bool additive = false}) {
    final ids = _groupPeers(id);
    setState(() {
      if (!additive) {
        _selectedIds
          ..clear()
          ..addAll(ids);
        return;
      }
      final has = ids.every(_selectedIds.contains);
      _selectedIds.removeWhere(ids.contains);
      if (!has) _selectedIds.addAll(ids);
    });
  }

  void _clearSelection() {
    if (_selectedIds.isEmpty) return;
    setState(_selectedIds.clear);
  }

  void _groupSelection() {
    if (_selectedIds.length < 2) return;
    final gid = newId();
    for (final e in _selectedElements) {
      e.groupId = gid;
    }
    setState(() {});
    _scheduleHistory();
  }

  void _ungroupSelection() {
    final gids = _selectedElements
        .map((e) => e.groupId)
        .whereType<String>()
        .toSet();
    if (gids.isEmpty) return;
    for (final e in _slide.elements) {
      if (e.groupId != null && gids.contains(e.groupId)) e.groupId = null;
    }
    setState(() {});
    _scheduleHistory();
  }

  void _setLocked(List<String> ids, bool locked) {
    for (final id in ids) {
      _elementById(id)?.locked = locked;
    }
    setState(() {});
    _scheduleHistory();
  }

  void _toggleLockSelection() {
    final sel = _selectedElements;
    if (sel.isEmpty) return;
    final allLocked = sel.every((e) => e.locked);
    _setLocked(sel.map((e) => e.id).toList(), !allLocked);
  }

  bool get _canGroup => _selectedIds.length > 1;
  bool get _canUngroup => _selectedElements.any((e) => e.groupId != null);
  bool get _allSelectedLocked =>
      _selectedElements.isNotEmpty && _selectedElements.every((e) => e.locked);

  // -------------------------------------------------------------------------
  // Element operations
  // -------------------------------------------------------------------------

  void _addElement(CanvasElement el) {
    setState(() {
      _slide.elements.add(el);
      _selectedIds
        ..clear()
        ..add(el.id);
    });
    _scheduleHistory();
  }

  void _removeElements(List<String> ids) {
    setState(() {
      _slide.elements.removeWhere((e) => ids.contains(e.id));
      _selectedIds.removeWhere(ids.contains);
      if (_editingId != null && ids.contains(_editingId)) _stopEditing();
    });
    _scheduleHistory();
  }

  void _duplicateElement(String id) {
    final el = _elementById(id);
    if (el == null) return;
    final json = Map<String, dynamic>.from(el.toJson());
    json['id'] = newId();
    json['x'] = el.x + 40;
    json['y'] = el.y + 40;
    final copy = CanvasElement.fromJson(json);
    setState(() => _slide.elements.add(copy));
    _selectElement(copy.id);
    _scheduleHistory();
  }

  void _moveElement(String id, int dir) {
    final arr = _slide.elements;
    final idx = arr.indexWhere((e) => e.id == id);
    final to = idx + dir;
    if (idx < 0 || to < 0 || to >= arr.length) return;
    setState(() {
      final tmp = arr[idx];
      arr[idx] = arr[to];
      arr[to] = tmp;
    });
    _scheduleHistory();
  }

  /// Z-order (bring forward / send backward / front / back) — port of
  /// orderSelection in Canvases.tsx.
  void _orderSelection(String mode) {
    final ids = List<String>.of(_selectedIds);
    if (ids.isEmpty) return;
    final arr = _slide.elements;
    if (mode == 'front') {
      final picked = arr.where((e) => ids.contains(e.id)).toList();
      setState(() {
        _slide.elements = [
          ...arr.where((e) => !ids.contains(e.id)),
          ...picked,
        ];
      });
    } else if (mode == 'back') {
      final picked = arr.where((e) => ids.contains(e.id)).toList();
      setState(() {
        _slide.elements = [...picked, ...arr.where((e) => !ids.contains(e.id))];
      });
    } else {
      final dir = mode == 'forward' ? 1 : -1;
      final order = dir == 1
          ? [for (var i = arr.length - 1; i >= 0; i--) i]
          : [for (var i = 0; i < arr.length; i++) i];
      setState(() {
        for (final i in order) {
          if (!ids.contains(arr[i].id)) continue;
          final to = i + dir;
          if (to < 0 || to >= arr.length || ids.contains(arr[to].id)) continue;
          final tmp = arr[i];
          arr[i] = arr[to];
          arr[to] = tmp;
        }
      });
    }
    _scheduleHistory();
  }

  List<CanvasElement> get _mergeableSelection => _selectedElements
      .where((e) =>
          (e is CanvasShapeElement &&
              e.shape != ShapeKind.line &&
              e.shape != ShapeKind.arrow) ||
          e is CanvasPathElement)
      .toList();

  bool get _canMerge => _mergeableSelection.length >= 2;

  void _mergeSelection(BooleanOp op) {
    if (!_canMerge) {
      return;
    }
    // Keep slide (document) order so "subtract" removes the top shapes from
    // the bottom one (web comment).
    final ordered = _slide.elements
        .where((e) => _mergeableSelection.any((m) => m.id == e.id))
        .toList();
    final merged = mergeElements(ordered, op, newId());
    if (merged == null) {
      return;
    }
    setState(() {
      final removeIds = ordered.map((e) => e.id).toSet();
      final firstIdx =
          _slide.elements.indexWhere((e) => e.id == removeIds.first);
      final rest =
          _slide.elements.where((e) => !removeIds.contains(e.id)).toList();
      final insertAt = firstIdx.clamp(0, rest.length);
      _slide.elements = [
        ...rest.sublist(0, insertAt),
        merged,
        ...rest.sublist(insertAt),
      ];
      _selectedIds
        ..clear()
        ..add(merged.id);
    });
    _scheduleHistory();
  }

  // -------------------------------------------------------------------------
  // Slide operations
  // -------------------------------------------------------------------------

  void _addSlide() {
    // Mutate first, repaint after: if anything below throws, the UI still
    // shows the new slide instead of silently doing nothing.
    debugPrint('[editor] _addSlide tapped');
    try {
      final s = newSlide();
      // Inherit the deck-wide YouTube background so a single video plays
      // across all slides (web parity).
      final sharedYt = _slides.isNotEmpty
          ? _slides.first.background.youtubeUrl
          : null;
      if (sharedYt != null && sharedYt.isNotEmpty) {
        s.background.youtubeUrl = sharedYt;
      }
      _slides.insert(_current + 1, s);
      _current += 1;
      _selectedIds.clear();
      setState(() {});
      debugPrint('[editor] _addSlide done (slides now: ${_slides.length})');
      _stopEditing();
      _scheduleHistory();
    } catch (e, st) {
      debugPrint('[editor] _addSlide failed: $e\n$st');
    }
  }

  void _duplicateSlideAt(int index) {
    if (index < 0 || index >= _slides.length) return;
    final src = _slides[index];
    final copy = Slide.fromJson(src.toJson());
    copy.id = newId();
    final groupMap = <String, String>{};
    for (final e in copy.elements) {
      e.id = newId();
      final g = e.groupId;
      if (g != null) {
        e.groupId = groupMap.putIfAbsent(g, () => newId());
      }
    }
    setState(() {
      _slides.insert(index + 1, copy);
      _current = index + 1;
      _selectedIds.clear();
      _stopEditing();
    });
    _scheduleHistory();
  }

  void _deleteSlideAt(int index) {
    if (_slides.length <= 1) return;
    setState(() {
      _slides.removeAt(index);
      _current = _current.clamp(0, _slides.length - 1);
      _selectedIds.clear();
      _stopEditing();
    });
    _scheduleHistory();
  }

  void _moveSlide(int dir) {
    final to = _current + dir;
    if (to < 0 || to >= _slides.length) return;
    setState(() {
      final tmp = _slides[_current];
      _slides[_current] = _slides[to];
      _slides[to] = tmp;
      _current = to;
      _selectedIds.clear();
      _stopEditing();
    });
    _scheduleHistory();
  }

  void _selectSlide(int index) {
    if (index == _current) return;
    setState(() {
      _current = index;
      _selectedIds.clear();
      _stopEditing();
    });
  }

  // -------------------------------------------------------------------------
  // Inline text editing
  // -------------------------------------------------------------------------

  void _startEditing(CanvasTextElement el) {
    _stopEditing();
    setState(() {
      _editingId = el.id;
      _editController = TextEditingController(text: el.text);
      _editFocusNode = FocusNode()
        ..addListener(() {
          if (!(_editFocusNode?.hasFocus ?? true) && !_editingDisposing) {
            _commitTextEdit();
          }
        });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _editFocusNode?.requestFocus();
    });
  }

  void _stopEditing() {
    final c = _editController;
    final f = _editFocusNode;
    _editingDisposing = true;
    _editController = null;
    _editFocusNode = null;
    _editingId = null;
    // Dispose after the frame so the outgoing Focus/TextField detach first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _disposeOnce(c, () => c?.dispose());
      _disposeOnce(f, () => f?.dispose());
      _editingDisposing = false;
    });
  }

  // Guards against double-dispose when the editor unmounts in the same frame
  // a pending _stopEditing disposal fires.
  final Set<Object> _disposedEditParts = {};

  void _disposeOnce(Object? part, void Function() dispose) {
    if (part == null) return;
    if (_disposedEditParts.add(part)) dispose();
  }

  void _commitTextEdit() {
    final id = _editingId;
    final controller = _editController;
    if (id == null || controller == null) return;
    final el = _elementById(id);
    if (el is CanvasTextElement) {
      el.text = controller.text.replaceAll(RegExp(r'\n$'), '');
    }
    _stopEditing();
    setState(() {});
    _scheduleHistory();
  }

  void _insertAtCursor(String s) {
    final c = _editController;
    if (c == null) return;
    final sel = c.selection.isValid
        ? c.selection
        : TextSelection.collapsed(offset: c.text.length);
    final text = c.text.replaceRange(sel.start, sel.end, s);
    final pos = sel.start + s.length;
    c.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: pos),
    );
  }

  /// Lisu typing inside the inline text editor — port of the web's
  /// contentEditable onKeyDown: when the persisted "lisuKeyboard" toggle is
  /// on, physical keystrokes are mapped through [LisuKeyboard.mapKey] and
  /// the Lisu (Fraser) character is inserted at the caret; Enter inserts a
  /// newline. Unmapped keys (and modifier combos) fall through to the
  /// platform layout.
  ///
  /// Note: this Focus sits above the TextField in the focus chain, so it
  /// sees keys the editable text ignores. Consuming a mapped key event
  /// (KeyEventResult.handled) also stops the platform from forwarding the
  /// layout character for that key on desktop embedders.
  KeyEventResult _handleEditKeyEvent(FocusNode node, KeyEvent event) {
    if (!_lisuKeyboard || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final kb = HardwareKeyboard.instance;
    final ch = LisuKeyboard.mapKey(
      event.physicalKey,
      shift: kb.isShiftPressed,
      ctrl: kb.isControlPressed,
      meta: kb.isMetaPressed,
      alt: kb.isAltPressed,
    );
    if (ch != null) {
      _insertAtCursor(ch);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _insertAtCursor('\n');
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // -------------------------------------------------------------------------
  // Save flow
  // -------------------------------------------------------------------------

  Future<void> _loadHymnSuggestion() async {
    if (!_isHymn) return;
    final lang = _language.trim().isEmpty ? 'English' : _language.trim();
    try {
      final existing = await _service.fetchByLanguage(CanvasKind.hymn, lang);
      if (!mounted) return;
      final next = nextHymnNumber(
        existing
            .map((c) => HymnEntry(
                  title: '',
                  hymnNumber: c.hymnNumber,
                  language: c.language,
                )),
        lang,
      );
      setState(() => _hymnSuggestion = next);
    } catch (_) {
      // Non-fatal: the placeholder just stays empty.
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    // Hymns must pick a language before publishing (project rule).
    if (_isHymn && _isPublic && _language.trim().isEmpty) {
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      // Hymn numbers auto-assign per language, starting at 0001, when blank.
      var number = _hymnNumberCtrl.text.trim();
      if (_isHymn && number.isEmpty) {
        final lang = _language.trim().isEmpty ? 'English' : _language.trim();
        final existing = await _service.fetchByLanguage(CanvasKind.hymn, lang);
        number = nextHymnNumber(
          existing
              .map((c) => HymnEntry(
                    title: '',
                    hymnNumber: c.hymnNumber,
                    language: c.language,
                  )),
          lang,
        );
        _hymnNumberCtrl.text = number;
      }

      final initial = widget.initial;
      if (initial == null) {
        await _service.createFull(
          kind: widget.kind,
          userId: context.read<AuthService>().userId,
          title: _titleCtrl.text,
          slides: _slides,
          isPublic: _isPublic,
          hymnNumber: _isHymn && number.isNotEmpty ? number : null,
          language: _isHymn
              ? (_language.trim().isEmpty ? 'English' : _language.trim())
              : null,
        );
      } else {
        await _service.update(initial.id, {
          'title': _titleCtrl.text,
          'slides': [for (final s in _slides) s.toJson()],
          'width': canvasWidth,
          'height': canvasHeight,
          'is_public': _isPublic,
          if (_isHymn) 'hymn_number': number.isEmpty ? null : number,
          if (_isHymn)
            'language':
                _language.trim().isEmpty ? 'English' : _language.trim(),
        });
      }
      if (!mounted) return;
      widget.onClose();
    } catch (e) {
      appLog('[editor] save failed: $e');
      final line = e.toString().split('\n').first;
      if (mounted) setState(() => _saveError = 'Save failed: $line');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // -------------------------------------------------------------------------
  // Uploads (ImgBB via UploadService — mirrors handleImgbbUpload)
  // -------------------------------------------------------------------------

  Future<String?> _pickUpload() async {
    setState(() => _uploading = true);
    try {
      final url = await _upload.pickOrQueue();
      if (url != null && mounted) {
      }
      return url;
    } catch (e) {
      return null;
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  // -------------------------------------------------------------------------
  // Fullscreen toggle (native: immersive system UI; OS-level fullscreen
  // needs a window-manager plugin which is not in the allowed package list).
  // -------------------------------------------------------------------------

  void _toggleFullscreen() {
    setState(() => _immersive = !_immersive);
    SystemChrome.setEnabledSystemUIMode(
      _immersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          _buildAppBar(theme),
          if (_saveError != null)
            Container(
              width: double.infinity,
              color: theme.colorScheme.errorContainer,
              padding: const EdgeInsets.symmetric(
                  horizontal: 12, vertical: 6),
              child: Text(
                _saveError!,
                style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onErrorContainer),
              ),
            ),
          _buildToolbar(theme),
          Expanded(child: _buildBody(theme)),
        ],
      ),
    );
  }

  Widget _buildAppBar(ThemeData theme) {
    final isPublicLabel = _isPublic
        ? 'Public'
        : (_isHymn ? 'Draft' : 'Private');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.colorScheme.outline)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: _isHymn ? 'Back to hymns' : 'Back to decks',
            icon: const Icon(Icons.arrow_back, size: 20),
            onPressed: widget.onClose,
          ),
          if (_isHymn) ...[
            SizedBox(
              width: 64,
              child: TextField(
                controller: _hymnNumberCtrl,
                textAlign: ui.TextAlign.center,
                keyboardType: TextInputType.number,
                style: theme.textTheme.bodySmall,
                decoration: InputDecoration(
                  hintText: _hymnSuggestion.isEmpty ? '#' : '#$_hymnSuggestion',
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                ),
                onChanged: (_) => _scheduleHistory(),
              ),
            ),
            const SizedBox(width: 6),
            _LanguageDropdown(
              value: _language.isEmpty ? null : _language,
              error: _language.isEmpty,
              onChanged: (v) {
                setState(() => _language = v ?? '');
                _loadHymnSuggestion();
              },
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: TextField(
              controller: _titleCtrl,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                hintText: _isHymn ? 'Hymn title' : 'Deck title',
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          IconButton(
            tooltip: _immersive ? 'Exit full screen' : 'Full screen',
            icon: Icon(
              _immersive ? Icons.fullscreen_exit : Icons.fullscreen,
              size: 20,
            ),
            onPressed: _toggleFullscreen,
          ),
          OutlinedButton(
            onPressed: widget.onClose,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text('Cancel'),
          ),
          const SizedBox(width: 6),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save, size: 16),
            label: const Text('Save'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
          ),
          const SizedBox(width: 8),
          // Public / Draft / Private pill with switch.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              border: Border.all(color: theme.colorScheme.outline),
              borderRadius: BorderRadius.circular(999),
              color: theme.colorScheme.surfaceContainerHighest,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _isPublic ? Icons.public : Icons.lock_outline,
                  size: 14,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(isPublicLabel, style: theme.textTheme.labelMedium),
                const SizedBox(width: 6),
                Switch(
                  value: _isPublic,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: (v) {
                    if (v && _isHymn && _language.trim().isEmpty) {
                      return;
                    }
                    setState(() => _isPublic = v);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar(ThemeData theme) {
    final selected = _selected;
    // Pre-capture typed locals: promotions don't reliably flow into the
    // closures below, so callbacks re-check with `!` (guarded by the
    // surrounding null/type conditions).
    final selImage = selected is CanvasImageElement ? selected : null;
    final selText = selected is CanvasTextElement ? selected : null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.colorScheme.outline)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Undo (Ctrl+Z)',
            icon: const Icon(Icons.undo, size: 18),
            onPressed: _canUndo ? _undo : null,
          ),
          IconButton(
            tooltip: 'Redo (Ctrl+Shift+Z)',
            icon: const Icon(Icons.redo, size: 18),
            onPressed: _canRedo ? _redo : null,
          ),
          const _ToolbarDivider(),
          _ToolbarButton(
            icon: Icons.text_fields,
            label: 'Text',
            onPressed: () => _addElement(newTextEl()),
          ),
          _ToolbarButton(
            icon: Icons.image_outlined,
            label: 'Image',
            onPressed: () => _showUrlDialog('image'),
          ),
          if (!_isHymn) ...[
            _ToolbarButton(
              icon: Icons.smart_display_outlined,
              label: 'Video',
              onPressed: () => _showUrlDialog('youtube'),
            ),
            _ShapesMenuButton(onPick: (shape) => _addElement(newShapeEl(shape))),
          ],
          _LisuToggle(
            value: _lisuKeyboard,
            onChanged: _setLisuKeyboard,
          ),
          if (_isHymn) ...[
            _ToolbarButton(
              icon: Icons.crop,
              label: 'Crop',
              onPressed:
                  selImage != null ? () => _openCropDialog(selImage!) : null,
            ),
            _ToolbarButton(
              icon: Icons.auto_fix_high,
              label: 'Enhance',
              onPressed: selImage != null
                  ? () => _showFiltersDialog(selImage!)
                  : null,
            ),
          ],
          if (selText != null) ...[
            const _ToolbarDivider(),
            _FontDropdown(
              value: selText.fontFamily ?? '',
              onChanged: (v) {
                selText!.fontFamily = v.isEmpty ? null : v;
                setState(() {});
                _scheduleHistory();
              },
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 64,
              child: _NumberField(
                controller: _fontSizeCtrl,
                syncValue: selText.fontSize,
                hint: 'Size',
                onChanged: (v) {
                  final size = double.tryParse(v);
                  if (size != null && size > 0) {
                    selText!.fontSize = size;
                    setState(() {});
                    _scheduleHistory();
                  }
                },
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 64,
              child: _NumberField(
                controller: _lineHeightCtrl,
                syncValue: selText.lineHeight ?? 1.15,
                hint: 'Spacing',
                onChanged: (v) {
                  final lh = double.tryParse(v) ?? 1.15;
                  selText!.lineHeight = lh.clamp(0.5, 4).toDouble();
                  setState(() {});
                  _scheduleHistory();
                },
              ),
            ),
          ],
          if (selected != null) ...[
            const _ToolbarDivider(),
            _ToolbarButton(
              icon: Icons.delete_outline,
              label: 'Delete',
              onPressed: () => _removeElements([selected!.id]),
            ),
          ],
          const Spacer(),
          Text(
            'Slide ${_current + 1} / ${_slides.length}',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // URL dialog (add image / youtube by URL or upload) — web urlDialog.
  // -------------------------------------------------------------------------

  Future<void> _showUrlDialog(String kind) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          title: Text(kind == 'image' ? 'Add image' : 'Add YouTube video'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: kind == 'image'
                      ? 'https://example.com/photo.jpg'
                      : 'https://youtube.com/watch?v=...',
                  isDense: true,
                ),
                onSubmitted: (v) =>
                    Navigator.of(dialogContext).pop(v.trim()),
              ),
              if (kind == 'image') ...[
                const SizedBox(height: 12),
                Row(children: [
                  const Expanded(child: Divider()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text('or', style: theme.textTheme.bodySmall),
                  ),
                  const Expanded(child: Divider()),
                ]),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _uploading
                      ? null
                      : () async {
                          final url = await _pickUpload();
                          if (url != null && dialogContext.mounted) {
                            Navigator.of(dialogContext).pop(url);
                          }
                        },
                  icon: _uploading
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload, size: 16),
                  label: Text(_uploading ? 'Uploading…' : 'Upload image (ImgBB)'),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text.trim()),
              child: const Text('Add'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (result == null || result.isEmpty) return;
    _addElement(kind == 'image' ? newImageEl(result) : newYoutubeEl(result));
  }

  Future<void> _openCropDialog(CanvasImageElement el) async {
    final crop = await ImageCropDialog.show(context, el);
    if (crop == null) return;
    final full =
        crop['x'] == 0 && crop['y'] == 0 && crop['w'] == 1 && crop['h'] == 1;
    setState(() => el.crop = full ? null : crop);
    _scheduleHistory();
  }
}

// ---------------------------------------------------------------------------
// Small shared editor widgets
// ---------------------------------------------------------------------------

class _DragState {
  _DragState({
    required this.id,
    required this.startGlobal,
    required this.ox,
    required this.oy,
    required this.others,
  });
  final String id;
  final Offset startGlobal;
  final double ox, oy;
  final List<({CanvasElement el, double ox, double oy})> others;
}

class _ResizeState {
  _ResizeState({
    required this.id,
    required this.handle,
    required this.startGlobal,
    required this.ox,
    required this.oy,
    required this.ow,
    required this.oh,
  });
  final String id;

  /// Which handle is being dragged: nw n ne e se s sw w.
  final String handle;
  final Offset startGlobal;
  final double ox, oy, ow, oh;
}

class _RotateState {
  _RotateState({
    required this.id,
    required this.cx,
    required this.cy,
    required this.startAngle,
    required this.orig,
  });
  final String id;
  final double cx, cy, startAngle, orig;
}

class _EndpointState {
  _EndpointState({
    required this.id,
    required this.which,
    required this.startGlobal,
    required this.ox,
    required this.oy,
    required this.ow,
    required this.oh,
  });
  final String id;
  final String which; // 'start' | 'end'
  final Offset startGlobal;
  final double ox, oy, ow, oh;
}

class _ToolbarDivider extends StatelessWidget {
  const _ToolbarDivider();
  @override
  Widget build(BuildContext context) => Container(
        width: 1,
        height: 20,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        color: Theme.of(context).colorScheme.outline,
      );
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.icon,
    required this.label,
    this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

class _ShapesMenuButton extends StatelessWidget {
  const _ShapesMenuButton({required this.onPick});
  final void Function(ShapeKind) onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopupMenuButton<ShapeKind>(
      tooltip: 'Shapes',
      onSelected: onPick,
      itemBuilder: (context) => const [
        PopupMenuItem(value: ShapeKind.rectangle, child: Text('Rectangle')),
        PopupMenuItem(
            value: ShapeKind.roundedRectangle, child: Text('Rounded rectangle')),
        PopupMenuItem(value: ShapeKind.circle, child: Text('Circle')),
        PopupMenuItem(value: ShapeKind.line, child: Text('Line')),
        PopupMenuItem(value: ShapeKind.arrow, child: Text('Arrow')),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.format_shapes, size: 16, color: theme.colorScheme.onSurface),
            const SizedBox(width: 4),
            Text('Shapes', style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _LisuToggle extends StatelessWidget {
  const _LisuToggle({required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Type Lisu letters with your keyboard',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            value: value,
            onChanged: (v) => onChanged(v ?? false),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
          const Text('Lisu Keyboard'),
        ],
      ),
    );
  }
}

class _LanguageDropdown extends StatelessWidget {
  const _LanguageDropdown({
    required this.value,
    required this.error,
    required this.onChanged,
  });
  final String? value;
  final bool error;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        border: Border.all(
          color: error ? theme.colorScheme.error : theme.colorScheme.outline,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isDense: true,
          hint: Text(
            'Language…',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurface,
          ),
          items: [
            for (final lang in lyricsLanguages)
              DropdownMenuItem(value: lang, child: Text(lang)),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// Numeric field kept in sync with a model value (external changes update
/// the text; typing updates the model).
class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.controller,
    required this.syncValue,
    required this.hint,
    required this.onChanged,
  });
  final TextEditingController controller;
  final double syncValue;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = syncValue == syncValue.roundToDouble()
        ? syncValue.toStringAsFixed(0)
        : syncValue.toString();
    if (controller.text != text && !_hasFocus(controller)) {
      controller.text = text;
      controller.selection =
          TextSelection.collapsed(offset: controller.text.length);
    }
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: Theme.of(context).textTheme.bodySmall,
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      ),
      onChanged: onChanged,
    );
  }

  static bool _hasFocus(TextEditingController c) =>
      // Avoid fighting the user mid-typing: only sync when no text input
      // globally has focus (presets/buttons change values off-focus).
      FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<
          EditableTextState>() ==
      null;
}

class _FontDropdown extends StatelessWidget {
  const _FontDropdown({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Preview the selected family in the dropdown itself (web parity).
    // The canvas element color (white) must NOT leak into the popup —
    // menu items and the closed button preview use the theme's surface
    // color so names stay readable in both themes.
    final preview = canvasTextStyle(
        value.isEmpty ? null : value, fontSize: 12)
        .copyWith(color: theme.colorScheme.onSurface);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(6),
      ),
      constraints: const BoxConstraints(maxWidth: 170),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: canvasFontOptions.any((o) => o.value == value) ? value : '',
          isDense: true,
          style: preview,
          items: [
            for (final o in canvasFontOptions)
              DropdownMenuItem(
                value: o.value,
                child: Text(
                  o.label,
                  style: canvasTextStyle(
                          o.value.isEmpty ? null : o.value, fontSize: 12)
                      .copyWith(color: theme.colorScheme.onSurface),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => onChanged(v ?? ''),
        ),
      ),
    );
  }
}
