import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/canvas.dart';
import 'collection_page.dart';

/// Hymn collection page (canvases.kind = 'hymn') — port of src/pages/
/// Hymns.tsx, which is just `<Canvases kind="hymn" />`. Reuses the SAME
/// shared list/editor widgets as [CanvasesPage] via [CollectionPage]
/// (project rule: shared canvas editor for decks AND hymns, separated by
/// canvases.kind).
///
/// The ?edit= query parameter is read from the route here because the
/// router constructs `HymnsPage()` without arguments (DeckView's Edit
/// button navigates to /hymns?edit=<id>).
class HymnsPage extends StatefulWidget {
  const HymnsPage({super.key});

  @override
  State<HymnsPage> createState() => _HymnsPageState();
}

class _HymnsPageState extends State<HymnsPage> {
  @override
  Widget build(BuildContext context) {
    final editId = GoRouterState.of(context).uri.queryParameters['edit'];
    return CollectionPage(
      kind: CanvasKind.hymn,
      editId: editId,
    );
  }
}
