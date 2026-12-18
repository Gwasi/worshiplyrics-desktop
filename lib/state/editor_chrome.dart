import 'package:flutter/foundation.dart';

/// Mirrors useEditorChrome — the canvas editor opens as an overlay and hides
/// the app header + bottom menu bar while open.
class EditorChromeController extends ChangeNotifier {
  bool _editorOpen = false;
  bool get editorOpen => _editorOpen;

  void setEditorOpen(bool open) {
    if (_editorOpen == open) return;
    _editorOpen = open;
    notifyListeners();
  }
}
