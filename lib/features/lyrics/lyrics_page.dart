import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/utils.dart';
import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../services/platform_services.dart';
import 'lyrics_list.dart';

const fixedLanguages = ['English', 'Myanmar', 'မြန်မာ', 'Lisu', 'Bible'];

/// Port of src/pages/Lyrics.tsx — lyrics shell with search, language tabs
/// (en/my/ls/other) and the shared lyrics list.
class LyricsPage extends StatefulWidget {
  const LyricsPage({super.key, this.languageTab});
  final String? languageTab; // 'en' | 'my' | 'ls' | 'other' | null

  @override
  State<LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends State<LyricsPage> {
  final _service = LyricsService();
  List<Lyric> _lyrics = [];
  bool _isLoading = true;
  String _searchQuery = '';
  String? _otherLang;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    try {
      final all = await _service.fetchAll();
      // Attach author display names.
      final userIds =
          all.map((l) => l.userId ?? '').where((s) => s.isNotEmpty).toSet();
      if (userIds.isNotEmpty && mounted) {
        final profiles =
            await context.read<ProfilesService>().byUserIds(userIds);
        for (final l in all) {
          l.userDisplayName = profiles[l.userId]?.displayName;
        }
      }
      if (mounted) setState(() => _lyrics = all);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<String> get _customLanguages {
    final set = <String>{};
    for (final l in _lyrics) {
      if (l.language.isNotEmpty && !fixedLanguages.contains(l.language)) {
        set.add(l.language);
      }
    }
    final list = set.toList()..sort();
    return list;
  }

  List<Lyric> get _filtered {
    final q = _searchQuery.trim().toLowerCase();
    var list =
        _lyrics.where((l) => l.language != 'Bible').toList();
    if (q.isNotEmpty) {
      list = list
          .where((l) =>
              l.title.toLowerCase().contains(q) ||
              (l.artist?.toLowerCase().contains(q) ?? false))
          .toList();
      return list;
    }
    switch (widget.languageTab) {
      case 'en':
        return list.where((l) => l.language == 'English').toList();
      case 'my':
        return list
            .where((l) => l.language == 'Myanmar' || l.language == 'မြန်မာ')
            .toList();
      case 'ls':
        return list.where((l) => l.language == 'Lisu').toList();
      case 'other':
        return list
            .where((l) =>
                !fixedLanguages.contains(l.language) &&
                (_otherLang == null || l.language == _otherLang))
            .toList();
      default:
        return []; // web shows the empty Outlet on /lyrics with no tab
    }
  }

  void _goTab(String tab) {
    setState(() => _otherLang = null);
    if (tab == 'other') {
      context.go('/lyrics/other');
    } else {
      context.go('/lyrics/$tab');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthService>();
    final filtered = _filtered;
    final location = GoRouterState.of(context);
    final otherLangParam = location.uri.queryParameters['lang'];

    if (otherLangParam != _otherLang && widget.languageTab == 'other') {
      _otherLang = otherLangParam;
    }

    return Stack(
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Lyrics',
                                style: theme.textTheme.headlineMedium
                                    ?.copyWith(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text('Discover, create, and manage your lyrics.',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      if (auth.isAuthenticated)
                        FilledButton.icon(
                          onPressed: () => context.go('/create-lyric'),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Create New'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  // Search + language filter card
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            decoration: const InputDecoration(
                              hintText: 'Search by title or artist...',
                              prefixIcon: Icon(Icons.search, size: 20),
                            ),
                            onChanged: (v) =>
                                setState(() => _searchQuery = v),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _LangButton(
                                label: 'English',
                                active: widget.languageTab == 'en' &&
                                    _searchQuery.trim().isEmpty,
                                onTap: () => _goTab('en'),
                              ),
                              _LangButton(
                                label: 'မြန်မာ',
                                active: widget.languageTab == 'my' &&
                                    _searchQuery.trim().isEmpty,
                                onTap: () => _goTab('my'),
                              ),
                              _LangButton(
                                label: 'Lisu',
                                active: widget.languageTab == 'ls' &&
                                    _searchQuery.trim().isEmpty,
                                onTap: () => _goTab('ls'),
                              ),
                              _OthersButton(
                                active: widget.languageTab == 'other' &&
                                    _searchQuery.trim().isEmpty,
                                customLanguages: _customLanguages,
                                onAll: () => _goTab('other'),
                                onLang: (lang) {
                                  setState(() => _otherLang = null);
                                  context
                                      .go('/lyrics/other?lang=${Uri.encodeComponent(lang)}');
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  // Main list
                  LyricsList(
                    lyrics: filtered,
                    isLoading: _isLoading,
                    otherLangBanner: widget.languageTab == 'other' &&
                            _otherLang != null
                        ? _otherLang
                        : null,
                    onDeleted: _load,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LangButton extends StatelessWidget {
  const _LangButton(
      {required this.label, required this.active, required this.onTap});
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return active
        ? FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            child: Text(label))
        : OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            child: Text(label));
  }
}

class _OthersButton extends StatelessWidget {
  const _OthersButton(
      {required this.active,
      required this.customLanguages,
      required this.onAll,
      required this.onLang});
  final bool active;
  final List<String> customLanguages;
  final VoidCallback onAll;
  final void Function(String lang) onLang;

  @override
  Widget build(BuildContext context) {
    final button = active
        ? FilledButton(
            onPressed: null,
            style: FilledButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [Text('Others'), Icon(Icons.expand_more, size: 16)],
            ),
          )
        : OutlinedButton(
            onPressed: null,
            style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [Text('Others'), Icon(Icons.expand_more, size: 16)],
            ),
          );
    return PopupMenuButton<String>(
      onSelected: (value) {
        if (value == 'all') {
          onAll();
        } else {
          onLang(value);
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(value: 'all', child: Text('All others')),
        if (customLanguages.isNotEmpty) const PopupMenuDivider(),
        for (final lang in customLanguages)
          PopupMenuItem(value: lang, child: Text(lang)),
      ],
      child: button,
    );
  }
}
