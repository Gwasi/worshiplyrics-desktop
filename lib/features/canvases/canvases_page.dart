import 'package:flutter/material.dart';

import '../../models/canvas.dart';
import 'collection_page.dart';

/// Deck collection page (canvases.kind = 'deck') — port of src/pages/
/// Canvases.tsx's default export with kind='deck'. When [editId] is set
/// (?edit= query parameter) the shared editor opens for that canvas on load.
class CanvasesPage extends StatefulWidget {
  const CanvasesPage({super.key, this.editId});

  final String? editId;

  @override
  State<CanvasesPage> createState() => _CanvasesPageState();
}

class _CanvasesPageState extends State<CanvasesPage> {
  @override
  Widget build(BuildContext context) {
    return CollectionPage(
      kind: CanvasKind.deck,
      editId: widget.editId,
    );
  }
}
