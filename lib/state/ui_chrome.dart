import 'package:flutter/foundation.dart';

/// Lightweight UI chrome state shared across the shell (currently: the
/// right-side slideshow queue sidebar open/closed).
class UiChromeController extends ChangeNotifier {
  bool _queueSidebarOpen = false;
  bool get queueSidebarOpen => _queueSidebarOpen;

  void toggleQueueSidebar() {
    _queueSidebarOpen = !_queueSidebarOpen;
    notifyListeners();
  }

  void setQueueSidebarOpen(bool open) {
    if (_queueSidebarOpen == open) return;
    _queueSidebarOpen = open;
    notifyListeners();
  }
}
