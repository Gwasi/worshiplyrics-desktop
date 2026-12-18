import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../services/platform_services.dart';
import '../../widgets/app_page.dart';
import 'admin_icon_picker.dart';

/// Port of src/pages/AdminPanel.tsx — the admin-only control panel with
/// Messages / Decks / Posts / Chord Sheets / Lyrics / Users / Home Page /
/// Content / App Settings tabs. Non-admins get the access-denied card.
class AdminPanelPage extends StatefulWidget {
  const AdminPanelPage({super.key});

  @override
  State<AdminPanelPage> createState() => _AdminPanelPageState();
}

class _AdminPanelPageState extends State<AdminPanelPage> {
  final _admin = AdminService();
  final _contactMessages = ContactMessagesService();
  final _menuService = CustomMenuItemsService();
  final _upload = UploadService();

  // Role gate — mirrors useUserRole's own query + loading state.
  UserRole _role = UserRole.user;
  bool _roleLoading = true;
  bool _roleFetching = false;
  String? _roleForUserId;

  // Panel data — mirrors fetchAllData() in AdminPanel.tsx.
  int _tabIndex = 0; // web defaultValue="messages"
  bool _loading = true;
  List<ChordSheet> _chordSheets = [];
  List<AdminUserEntry> _users = [];
  List<CustomMenuItem> _menuItems = [];
  List<Post> _posts = [];
  List<ContactMessage> _messages = [];
  List<AdminDeck> _decks = [];
  List<Lyric> _lyrics = [];
  List<CustomContent> _content = [];
  List<NavigationItem> _navItems = [];

  // Home Page / Content tab editors (debounced like the web's setTimeout).
  final _contentControllers = <String, TextEditingController>{};
  final _contentTimers = <String, Timer>{};

  // App Settings tab — logo/favicon/title drafts.
  final _logoController = TextEditingController();
  final _faviconController = TextEditingController();
  final _siteTitleController = TextEditingController();
  final _appTitleController = TextEditingController();
  bool _settingsInitialised = false;
  bool _uploading = false;

  // Navigation item inline editing.
  String? _editingNavId;
  final _navTitle = TextEditingController();
  final _navUrl = TextEditingController();
  final _navDescription = TextEditingController();
  String? _navIcon;
  bool _navAuthRequired = false;
  bool _navAdminOnly = false;

  // Add custom menu item form.
  final _newMenuTitle = TextEditingController();
  final _newMenuUrl = TextEditingController();
  final _newMenuPosition = TextEditingController();
  String? _newMenuIcon;

  static const _tabs = <_TabDef>[
    _TabDef(Icons.mail_outline, 'Messages'),
    _TabDef(Icons.dashboard_outlined, 'Decks'),
    _TabDef(Icons.article_outlined, 'Posts'),
    _TabDef(Icons.music_note_outlined, 'Chord Sheets'),
    _TabDef(Icons.text_fields, 'Lyrics'),
    _TabDef(Icons.people_outline, 'Users'),
    _TabDef(Icons.image_outlined, 'Home Page'),
    _TabDef(Icons.notes_outlined, 'Content'),
    _TabDef(Icons.settings_outlined, 'App Settings'),
  ];

  @override
  void initState() {
    super.initState();
    _ensureRole();
  }

  @override
  void dispose() {
    for (final timer in _contentTimers.values) {
      timer.cancel();
    }
    for (final controller in _contentControllers.values) {
      controller.dispose();
    }
    _logoController.dispose();
    _faviconController.dispose();
    _siteTitleController.dispose();
    _appTitleController.dispose();
    _navTitle.dispose();
    _navUrl.dispose();
    _navDescription.dispose();
    _newMenuTitle.dispose();
    _newMenuUrl.dispose();
    _newMenuPosition.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // Role + data loading
  // ---------------------------------------------------------------------

  Future<void> _ensureRole() async {
    if (_roleFetching) return;
    _roleFetching = true;
    if (mounted) setState(() => _roleLoading = true);
    final uid = context.read<AuthService>().user?.id;
    if (uid == null) {
      _roleFetching = false;
      if (mounted) {
        setState(() {
          _role = UserRole.user;
          _roleForUserId = null;
          _roleLoading = false;
        });
      }
      return;
    }
    _role = await _admin.fetchRole(uid);
    _roleFetching = false;
    if (!mounted) return;
    setState(() {
      _roleForUserId = uid;
      _roleLoading = false;
    });
    if (_role == UserRole.admin) {
      await _fetchAllData();
    }
  }

  /// Runs one query defensively: a single failing table must not blank the
  /// whole panel (the web's supabase-js responses return `{data, error}`
  /// per query instead of throwing).
  static Future<T?> _safe<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } catch (_) {
      return null;
    }
  }

  Future<void> _fetchAllData() async {
    final custom = context.read<CustomContentService>();
    final nav = context.read<NavigationService>();
    if (mounted) setState(() => _loading = true);
    final results = await Future.wait(<Future<Object?>>[
      _safe<List<ChordSheet>>(() => _admin.fetchChordSheets()),
      _safe<List<AdminUserEntry>>(() => _admin.fetchUsers()),
      _safe<List<CustomMenuItem>>(() => _menuService.fetchAll()),
      _safe<List<Post>>(() => _admin.fetchPosts()),
      _safe<List<ContactMessage>>(() => _contactMessages.fetch()),
      _safe<List<AdminDeck>>(() => _admin.fetchDecks()),
      _safe<List<CustomContent>>(() => custom.fetchAll()),
      _safe<List<NavigationItem>>(() => nav.fetch()),
      _safe<List<Lyric>>(() => _admin.fetchAllLyrics()),
    ]);
    if (!mounted) return;

    final chords = results[0] as List<ChordSheet>?;
    final users = results[1] as List<AdminUserEntry>?;
    final menu = results[2] as List<CustomMenuItem>?;
    final posts = results[3] as List<Post>?;
    final messages = results[4] as List<ContactMessage>?;
    final decks = results[5] as List<AdminDeck>?;
    final content = results[6] as List<CustomContent>?;
    final navItems = results[7] as List<NavigationItem>?;
    final lyrics = results[8] as List<Lyric>?;

    // Attach author display names to posts from the profiles list, exactly
    // like the web profileMap (`|| 'Unknown'`).
    final nameByUser = <String, String?>{
      for (final u in (users ?? const <AdminUserEntry>[])) u.userId: u.displayName,
    };
    if (posts != null) {
      for (final p in posts) {
        final n = nameByUser[p.userId];
        p.authorDisplayName = (n == null || n.isEmpty) ? 'Unknown' : n;
      }
    }
    if (content != null) {
      content.sort((a, b) => a.key.compareTo(b.key)); // order('key')
    }

    setState(() {
      if (chords != null) _chordSheets = chords;
      if (users != null) _users = users;
      if (menu != null) _menuItems = menu;
      if (posts != null) _posts = posts;
      if (messages != null) _messages = messages;
      if (decks != null) _decks = decks;
      if (content != null) _content = content;
      if (navItems != null) _navItems = navItems;
      if (lyrics != null) _lyrics = lyrics;
      _loading = false;
    });
  }

  // ---------------------------------------------------------------------
  // Contact messages
  // ---------------------------------------------------------------------

  Future<void> _toggleMessageRead(ContactMessage m) async {
    final next = !m.isRead;
    try {
      await _contactMessages.setRead(m.id, next);
      if (!mounted) return;
      setState(() {
        final i = _messages.indexWhere((x) => x.id == m.id);
        if (i >= 0) _messages[i].isRead = next;
      });
    } catch (e) {
    }
  }

  Future<void> _deleteMessage(ContactMessage m) async {
    final ok = await _confirm(
      context,
      title: 'Delete Message',
      description: 'This action cannot be undone.',
    );
    if (!ok) return;
    try {
      await _contactMessages.delete(m.id);
      if (!mounted) return;
      setState(() => _messages.removeWhere((x) => x.id == m.id));
    } catch (e) {
    }
  }

  Future<void> _openMailto(String email) async {
    final uri = Uri(scheme: 'mailto', path: email);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // No mail client available; ignore.
    }
  }

  // ---------------------------------------------------------------------
  // Decks / posts / chord sheets / lyrics moderation
  // ---------------------------------------------------------------------

  Future<void> _deleteDeck(AdminDeck d) async {
    final title = (d.title == null || d.title!.isEmpty)
        ? 'Untitled deck'
        : d.title!;
    final ok = await _confirm(
      context,
      title: 'Delete Slide Deck',
      description: 'Delete "$title"? This action cannot be undone.',
    );
    if (!ok) return;
    try {
      await _admin.deleteDeck(d.id);
      if (!mounted) return;
      setState(() => _decks.removeWhere((x) => x.id == d.id));
    } catch (e) {
    }
  }

  Future<void> _deletePost(Post p) async {
    final ok = await _confirm(
      context,
      title: 'Delete Post',
      description: 'This action cannot be undone.',
    );
    if (!ok) return;
    try {
      await _admin.deletePost(p.id);
      if (!mounted) return;
      setState(() => _posts.removeWhere((x) => x.id == p.id));
    } catch (e) {
    }
  }

  Future<void> _deleteChordSheet(ChordSheet sheet) async {
    final ok = await _confirm(
      context,
      title: 'Delete Chord Sheet',
      description:
          'Are you sure you want to delete "${sheet.title}"? This action cannot be undone.',
    );
    if (!ok) return;
    try {
      await _admin.deleteChordSheet(sheet.id);
      if (!mounted) return;
      setState(() => _chordSheets.removeWhere((x) => x.id == sheet.id));
    } catch (e) {
    }
  }

  Future<void> _deleteLyric(Lyric lyric) async {
    final ok = await _confirm(
      context,
      title: 'Delete Lyric',
      description:
          'Are you sure you want to delete "${lyric.title}"? This action cannot be undone.',
    );
    if (!ok) return;
    try {
      await _admin.deleteLyric(lyric.id);
      if (!mounted) return;
      setState(() => _lyrics.removeWhere((x) => x.id == lyric.id));
    } catch (e) {
    }
  }

  // ---------------------------------------------------------------------
  // Users management
  // ---------------------------------------------------------------------

  Future<void> _updateUserRole(AdminUserEntry u, String newRole) async {
    if (newRole == u.role) return;
    try {
      await _admin.updateUserRole(u.userId, newRole);
      if (!mounted) return;
      await _fetchAllData();
    } catch (e) {
    }
  }

  Future<AdminActionOutcome> _runUserAction(
      String action, String userId) async {
    final outcome =
        await _admin.runUserAction(action: action, targetUserId: userId);
    if (!outcome.success && mounted) {
    }
    return outcome;
  }

  Future<void> _resetPassword(AdminUserEntry u) async {
    final outcome = await _runUserAction('reset_password', u.userId);
    if (outcome.success && mounted) {
    }
  }

  Future<void> _banUser(AdminUserEntry u) async {
    final ok = await _confirm(
      context,
      title: 'Ban User',
      description:
          'This user will no longer be able to sign in. You can unban later.',
      confirmLabel: 'Ban',
    );
    if (!ok) return;
    final outcome = await _runUserAction('ban', u.userId);
    if (outcome.success && mounted) {
    }
  }

  Future<void> _unbanUser(AdminUserEntry u) async {
    final outcome = await _runUserAction('unban', u.userId);
    if (outcome.success && mounted) {
    }
  }

  Future<void> _deleteUser(AdminUserEntry u) async {
    final ok = await _confirm(
      context,
      title: 'Delete User',
      description:
          'Are you sure you want to delete this user? This action cannot be undone.',
    );
    if (!ok) return;
    final outcome = await _runUserAction('delete_user', u.userId);
    if (outcome.success && mounted) {
      setState(() => _users.removeWhere((x) => x.userId == u.userId));
    }
  }

  // ---------------------------------------------------------------------
  // Custom content editors (Home Page + Content tabs)
  // ---------------------------------------------------------------------

  TextEditingController _contentController(String id, String initial) =>
      _contentControllers.putIfAbsent(
          id, () => TextEditingController(text: initial));

  void _scheduleContentUpdate(String key, String field, String value) {
    final id = '$key:$field';
    _contentTimers[id]?.cancel();
    _contentTimers[id] = Timer(const Duration(milliseconds: 800), () {
      _updateContent(key, {field: value});
    });
  }

  Future<void> _updateContent(
      String key, Map<String, dynamic> updates) async {
    final custom = context.read<CustomContentService>();
    try {
      await custom.updateByKey(key, updates);
      await _reloadContent(custom);
    } catch (e) {
    }
  }

  Future<void> _reloadContent([CustomContentService? custom]) async {
    final svc = custom ?? context.read<CustomContentService>();
    try {
      final items = await svc.fetchAll();
      items.sort((a, b) => a.key.compareTo(b.key));
      if (mounted) setState(() => _content = items);
    } catch (_) {
      // Keep the previous list.
    }
  }

  // ---------------------------------------------------------------------
  // App Settings tab — settings save/upload
  // ---------------------------------------------------------------------

  TextEditingController? _settingsControllerFor(String key) {
    switch (key) {
      case 'logo_url':
        return _logoController;
      case 'favicon_url':
        return _faviconController;
      case 'site_title':
        return _siteTitleController;
      case 'app_title':
        return _appTitleController;
      default:
        return null;
    }
  }

  Future<void> _saveSetting(String key) async {
    final controller = _settingsControllerFor(key);
    if (controller == null) return;
    try {
      await context.read<SettingsService>().updateSetting(key, controller.text);
    } catch (e) {
    }
  }

  /// Uploads an image and saves the returned URL — mirrors the web's
  /// FileUpload onFileUploaded -> handleFileUpload -> handleSaveSetting.
  Future<void> _uploadSetting(String key) async {
    final controller = _settingsControllerFor(key);
    if (controller == null) return;
    setState(() => _uploading = true);
    try {
      final url = await _upload.pickAndUpload();
      if (url != null) {
        controller.text = url;
        await context.read<SettingsService>().updateSetting(key, url);
      }
    } catch (e) {
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  // ---------------------------------------------------------------------
  // Navigation items (navigation_items table)
  // ---------------------------------------------------------------------

  Future<void> _reloadNavItems() async {
    try {
      final items = await context.read<NavigationService>().fetch();
      if (mounted) setState(() => _navItems = items);
    } catch (_) {
      // Keep the previous list.
    }
  }

  void _startEditingNavItem(NavigationItem item) {
    setState(() {
      _editingNavId = item.id;
      _navTitle.text = item.title;
      _navUrl.text = item.url;
      _navIcon = item.icon ?? '';
      _navDescription.text = item.description ?? '';
      _navAuthRequired = item.authRequired;
      _navAdminOnly = item.adminOnly;
    });
  }

  void _cancelEditingNavItem() {
    setState(() {
      _editingNavId = null;
      _navTitle.clear();
      _navUrl.clear();
      _navIcon = null;
      _navDescription.clear();
      _navAuthRequired = false;
      _navAdminOnly = false;
    });
  }

  Future<void> _saveEditingNavItem() async {
    final id = _editingNavId;
    if (id == null) return;
    final nav = context.read<NavigationService>();
    try {
      await nav.updateItem(id, {
        'title': _navTitle.text,
        'url': _navUrl.text,
        'icon': _navIcon ?? '',
        'description': _navDescription.text,
        'auth_required': _navAuthRequired,
        'admin_only': _navAdminOnly,
      });
      _cancelEditingNavItem();
      await _reloadNavItems();
    } catch (e) {
    }
  }

  Future<void> _toggleNavItem(NavigationItem item) async {
    final nav = context.read<NavigationService>();
    try {
      await nav.updateItem(item.id, {'is_active': !item.isActive});
      await _reloadNavItems();
    } catch (e) {
    }
  }

  Future<void> _deleteNavItem(NavigationItem item) async {
    final ok = await _confirm(
      context,
      title: 'Delete Navigation Item',
      description:
          'Are you sure you want to delete "${item.title}"? This action cannot be undone.',
    );
    if (!ok) return;
    try {
      await context.read<NavigationService>().deleteItem(item.id);
      await _reloadNavItems();
    } catch (e) {
    }
  }

  // ---------------------------------------------------------------------
  // Custom menu items (custom_menu_items table)
  // ---------------------------------------------------------------------

  Future<void> _reloadMenuItems() async {
    try {
      final items = await _menuService.fetchAll();
      if (mounted) setState(() => _menuItems = items);
    } catch (_) {
      // Keep the previous list.
    }
  }

  Future<void> _addMenuItem() async {
    final title = _newMenuTitle.text.trim();
    final url = _newMenuUrl.text.trim();
    if (title.isEmpty || url.isEmpty) {
      return;
    }
    try {
      await _menuService.add(
        title: title,
        url: url,
        icon: _newMenuIcon,
        // The web form collects a position; fall back to the list length
        // (what the web handler actually inserts) when unparsable.
        position: int.tryParse(_newMenuPosition.text.trim()) ??
            _menuItems.length,
      );
      _newMenuTitle.clear();
      _newMenuUrl.clear();
      _newMenuPosition.clear();
      setState(() => _newMenuIcon = null);
      await _reloadMenuItems();
    } catch (e) {
    }
  }

  Future<void> _toggleMenuItem(CustomMenuItem item) async {
    final next = !item.isActive;
    try {
      await _menuService.setActive(item.id, next);
      await _reloadMenuItems();
    } catch (e) {
    }
  }

  Future<void> _deleteMenuItem(CustomMenuItem item) async {
    final ok = await _confirm(
      context,
      title: 'Delete Menu Item',
      description:
          'Are you sure you want to delete "${item.title}"? This action cannot be undone.',
    );
    if (!ok) return;
    try {
      await _menuService.delete(item.id);
      await _reloadMenuItems();
    } catch (e) {
    }
  }

  // ---------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthService>();
    final settings = context.watch<SettingsService>();

    // Keep the role gate in sync with auth changes (sign-in/out) without
    // calling setState during build (mirrors useUserRole's effect on `user`).
    final uid = auth.user?.id;
    if (uid != _roleForUserId && !_roleFetching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureRole();
      });
    }
    // Seed the App Settings tab drafts once app settings have loaded.
    if (!_settingsInitialised && !settings.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _settingsInitialised = true;
          _logoController.text = settings.getSetting('logo_url');
          _faviconController.text = settings.getSetting('favicon_url');
          _siteTitleController.text = settings.getSetting('site_title');
          _appTitleController.text = settings.getSetting('app_title');
        });
      });
    }

    if (_roleLoading) {
      return _fullState(
          theme, const CircularProgressIndicator(), 'Loading admin panel...');
    }
    if (_role != UserRole.admin) {
      return _accessDenied(theme);
    }
    if (_loading) {
      return _fullState(
          theme, const CircularProgressIndicator(), 'Loading admin panel...');
    }

    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              Icon(Icons.settings, size: 28, color: theme.colorScheme.onSurface),
              const SizedBox(width: 12),
              Text(
                'Admin Panel',
                style: theme.textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 12),
              const _Badge('Administrator'),
            ],
          ),
          const SizedBox(height: 20),
          // Tab bar (web TabsList — rendered as selectable chips so the tab
          // content flows in the page scroll like the web layout).
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < _tabs.length; i++) _tabButton(i),
            ],
          ),
          const SizedBox(height: 20),
          switch (_tabIndex) {
            0 => _buildMessagesTab(theme),
            1 => _buildDecksTab(theme),
            2 => _buildPostsTab(theme),
            3 => _buildChordSheetsTab(theme),
            4 => _buildLyricsTab(theme),
            5 => _buildUsersTab(theme),
            6 => _buildHomePageTab(theme),
            7 => _buildContentTab(theme),
            _ => _buildAppSettingsTab(theme),
          },
        ],
      ),
    );
  }

  Widget _fullState(ThemeData theme, Widget indicator, String message) {
    return AppPage(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 384),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              indicator,
              const SizedBox(height: 16),
              Text(message,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accessDenied(ThemeData theme) {
    return AppPage(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 384, maxWidth: 448),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.shield_outlined,
                              size: 20, color: theme.colorScheme.onSurface),
                          const SizedBox(width: 8),
                          Text(
                            'Access Denied',
                            style: theme.textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "You don't have permission to access the admin panel.",
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => context.go('/'),
                icon: const Icon(Icons.home_outlined, size: 18),
                label: const Text('Go Home'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabButton(int index) {
    final tab = _tabs[index];
    final active = _tabIndex == index;
    final theme = Theme.of(context);
    final color =
        active ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant;
    final unread = index == 0 ? _messages.where((m) => !m.isRead).length : 0;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() => _tabIndex = index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: active
              ? theme.colorScheme.primary.withOpacity(0.12)
              : Colors.transparent,
          border: Border.all(
            color: active
                ? theme.colorScheme.primary.withOpacity(0.5)
                : theme.colorScheme.outline.withOpacity(0.4),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(tab.icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(tab.label,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: color)),
            if (unread > 0) ...[
              const SizedBox(width: 6),
              _Badge('$unread', tone: _BadgeTone.destructive),
            ],
          ],
        ),
      ),
    );
  }

  /// Scrollable list area mirroring the web's max-h-[65vh]/[60vh] containers.
  Widget _scrollArea(
    ThemeData theme, {
    required String emptyText,
    required List<Widget> children,
    double maxHeightFraction = 0.65,
  }) {
    if (children.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(emptyText,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      );
    }
    final maxH = MediaQuery.sizeOf(context).height * maxHeightFraction;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final child in children)
              Padding(padding: const EdgeInsets.only(bottom: 12), child: child),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Messages
  // ---------------------------------------------------------------------

  Widget _buildMessagesTab(ThemeData theme) {
    return _SectionCard(
      title: 'Contact Messages',
      description:
          'Messages submitted from the Contact Us form in the footer',
      child: _scrollArea(
        theme,
        emptyText: 'No messages yet.',
        maxHeightFraction: 0.65,
        children: [
          for (final m in _messages) _messageCard(theme, m),
        ],
      ),
    );
  }

  Widget _messageCard(ThemeData theme, ContactMessage m) {
    final unread = !m.isRead;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: unread
              ? theme.colorScheme.primary.withOpacity(0.6)
              : theme.colorScheme.outline,
        ),
        color: unread ? theme.colorScheme.primary.withOpacity(0.05) : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        (m.subject == null || m.subject!.isEmpty)
                            ? '(No subject)'
                            : m.subject!,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (unread) ...[
                      const SizedBox(width: 8),
                      const _Badge('New', tone: _BadgeTone.destructive),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                GestureDetector(
                  onTap: () => _openMailto(m.email),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '${m.name} · '),
                        TextSpan(
                          text: m.email,
                          style: TextStyle(
                            color: theme.colorScheme.primary,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ],
                    ),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatDateTime(m.createdAt),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Text(m.message, style: theme.textTheme.bodySmall?.copyWith(height: 1.5)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: m.isRead ? 'Mark as unread' : 'Mark as read',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  m.isRead ? Icons.mail_outline : Icons.mark_email_unread,
                  size: 18,
                ),
                onPressed: () => _toggleMessageRead(m),
              ),
              IconButton(
                tooltip: 'Delete',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.delete_outline,
                    size: 18, color: theme.colorScheme.error),
                onPressed: () => _deleteMessage(m),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Decks
  // ---------------------------------------------------------------------

  Widget _buildDecksTab(ThemeData theme) {
    return _SectionCard(
      title: 'Slide Decks Management',
      description:
          'View and remove slide decks (canvases) created by users',
      child: _scrollArea(
        theme,
        emptyText: 'No slide decks.',
        maxHeightFraction: 0.65,
        children: [
          for (final d in _decks) _deckCard(theme, d),
        ],
      ),
    );
  }

  Widget _deckCard(ThemeData theme, AdminDeck d) {
    final title = (d.title == null || d.title!.isEmpty)
        ? 'Untitled deck'
        : d.title!;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(
                  '${d.userDisplayName ?? 'Unknown'} · ${d.slideCount} ${d.slideCount == 1 ? 'slide' : 'slides'} · ${_formatDate(d.createdAt)}',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                _Badge(
                  d.isPublic ? 'Public' : 'Private',
                  tone: d.isPublic ? _BadgeTone.active : _BadgeTone.secondary,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Open deck',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.open_in_new, size: 18),
                onPressed: () => context.push('/decks/${d.id}'),
              ),
              IconButton(
                tooltip: 'Delete',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.delete_outline,
                    size: 18, color: theme.colorScheme.error),
                onPressed: () => _deleteDeck(d),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Posts
  // ---------------------------------------------------------------------

  Widget _buildPostsTab(ThemeData theme) {
    return _SectionCard(
      title: 'Posts Management',
      description: 'Delete community posts',
      child: _scrollArea(
        theme,
        emptyText: 'No posts.',
        maxHeightFraction: 0.6,
        children: [
          for (final p in _posts) _postCard(theme, p),
        ],
      ),
    );
  }

  Widget _postCard(ThemeData theme, Post p) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.authorDisplayName ?? 'Unknown',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatDateTime(p.createdAt),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 4),
                Text(
                  p.content,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Delete',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.delete_outline,
                size: 18, color: theme.colorScheme.error),
            onPressed: () => _deletePost(p),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Chord Sheets
  // ---------------------------------------------------------------------

  Widget _buildChordSheetsTab(ThemeData theme) {
    return _SectionCard(
      title: 'Chord Sheets Management',
      description: 'Manage all chord sheets in the system',
      child: _scrollArea(
        theme,
        emptyText: 'No chord sheets.',
        maxHeightFraction: 0.6,
        children: [
          for (final sheet in _chordSheets) _chordSheetCard(theme, sheet),
        ],
      ),
    );
  }

  Widget _chordSheetCard(ThemeData theme, ChordSheet sheet) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sheet.title,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  (sheet.artist == null || sheet.artist!.isEmpty)
                      ? 'No artist'
                      : sheet.artist!,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                _Badge(
                  sheet.isPublic ? 'Public' : 'Private',
                  tone:
                      sheet.isPublic ? _BadgeTone.active : _BadgeTone.secondary,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Delete',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.delete_outline,
                size: 18, color: theme.colorScheme.error),
            onPressed: () => _deleteChordSheet(sheet),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Lyrics
  // ---------------------------------------------------------------------

  Widget _buildLyricsTab(ThemeData theme) {
    return _SectionCard(
      title: 'Lyrics Management',
      description: 'View, edit, or delete lyrics from all users.',
      child: _scrollArea(
        theme,
        emptyText: 'No lyrics found.',
        maxHeightFraction: 0.6,
        children: [
          for (final lyric in _lyrics) _lyricCard(theme, lyric),
        ],
      ),
    );
  }

  Widget _lyricCard(ThemeData theme, Lyric lyric) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(lyric.title,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  (lyric.artist == null || lyric.artist!.isEmpty)
                      ? 'No artist'
                      : lyric.artist!,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 12,
                  children: [
                    Text(lyric.language,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant)),
                    Text(
                      'By: ${lyric.userDisplayName ?? 'Anonymous'}',
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
                    Text(
                      lyric.isPublic ? 'Public' : 'Private',
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Delete',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.delete_outline,
                size: 18, color: theme.colorScheme.error),
            onPressed: () => _deleteLyric(lyric),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Users
  // ---------------------------------------------------------------------

  Widget _buildUsersTab(ThemeData theme) {
    return _SectionCard(
      title: 'Users Management',
      description: 'Manage user roles and permissions',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_users.isEmpty)
            Text('No users.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
          else
            for (final u in _users)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _userCard(theme, u),
              ),
        ],
      ),
    );
  }

  Widget _userCard(ThemeData theme, AdminUserEntry u) {
    const roles = ['user', 'moderator', 'admin'];
    final role = roles.contains(u.role) ? u.role : 'user';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  (u.displayName == null || u.displayName!.isEmpty)
                      ? 'No display name'
                      : u.displayName!,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  'ID: ${u.profileId}',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                _Badge(role, tone: _BadgeTone.outline),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 130,
                child: DropdownButton<String>(
                  value: role,
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  borderRadius: BorderRadius.circular(8),
                  items: const [
                    DropdownMenuItem(value: 'user', child: Text('User')),
                    DropdownMenuItem(
                        value: 'moderator', child: Text('Moderator')),
                    DropdownMenuItem(value: 'admin', child: Text('Admin')),
                  ],
                  onChanged: (value) {
                    if (value != null) _updateUserRole(u, value);
                  },
                ),
              ),
              OutlinedButton(
                onPressed: () => _resetPassword(u),
                child: const Text('Reset Password'),
              ),
              OutlinedButton(
                onPressed: () => _banUser(u),
                child: const Text('Ban'),
              ),
              TextButton(
                onPressed: () => _unbanUser(u),
                child: const Text('Unban'),
              ),
              IconButton(
                tooltip: 'Delete user',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.delete_outline,
                    size: 18, color: theme.colorScheme.error),
                onPressed: () => _deleteUser(u),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Home Page (custom_content home_* items)
  // ---------------------------------------------------------------------

  Widget _buildHomePageTab(ThemeData theme) {
    final homeItems =
        _content.where((c) => c.key.startsWith('home_')).toList();
    return _SectionCard(
      title: 'Home Page Content Management',
      description: 'Edit the slide labels, headlines, descriptions and '
          'bullet points of the slide-based home page. Use "home slides '
          'autoplay" (true/false) and "home slides interval" (seconds) to '
          'control auto rotation.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (homeItems.isEmpty)
            Text('No home page content.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
          else
            for (final item in homeItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _contentEditorCard(theme, item, homeMode: true),
              ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Content (all custom_content items)
  // ---------------------------------------------------------------------

  Widget _buildContentTab(ThemeData theme) {
    return _SectionCard(
      title: 'Custom Content Management',
      description: 'Customize welcome box and feature boxes',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_content.isEmpty)
            Text('No custom content.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
          else
            for (final item in _content)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _contentEditorCard(theme, item, homeMode: false),
              ),
        ],
      ),
    );
  }

  Widget _contentEditorCard(
      ThemeData theme, CustomContent item, {required bool homeMode}) {
    final titleController =
        _contentController('${item.key}:title', item.title ?? '');
    final contentController =
        _contentController('${item.key}:content', item.content ?? '');
    final isIconField = homeMode && item.key.contains('_icon');
    final showTitleField =
        homeMode ? item.key.contains('_title') : true;
    final contentLines = homeMode
        ? ((item.key.contains('_description') ||
                item.key.contains('_lead') ||
                item.key.contains('_points'))
            ? 4
            : 2)
        : 3;
    return Card(
      key: ValueKey('content-card-${item.id}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _editorTitle(item, homeMode),
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Switch(
                  value: item.isActive,
                  onChanged: (v) =>
                      _updateContent(item.key, {'is_active': v}),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (isIconField) ...[
              _fieldLabel('Icon Name'),
              TextField(
                controller: contentController,
                decoration: const InputDecoration(
                  hintText: 'Lucide icon name (e.g., Plus, Music2, Eye)',
                ),
                onChanged: (v) =>
                    _scheduleContentUpdate(item.key, 'content', v),
              ),
            ] else ...[
              if (showTitleField) ...[
                _fieldLabel('Title'),
                TextField(
                  controller: titleController,
                  onChanged: (v) =>
                      _scheduleContentUpdate(item.key, 'title', v),
                ),
                const SizedBox(height: 12),
              ],
              _fieldLabel(
                  homeMode && showTitleField ? 'Display Text' : 'Content'),
              TextField(
                controller: contentController,
                maxLines: contentLines,
                onChanged: (v) =>
                    _scheduleContentUpdate(item.key, 'content', v),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _editorTitle(CustomContent item, bool homeMode) {
    if (homeMode) {
      final title = (item.title ?? '').isNotEmpty
          ? item.title!
          : item.key
              .replaceFirst(RegExp('^home_'), '')
              .replaceAll('_', ' ');
      return _capitalizeWords(title);
    }
    return _capitalizeWords(item.key.replaceAll('_', ' '));
  }

  // ---------------------------------------------------------------------
  // Tab: App Settings (logo/favicon/titles + navigation management)
  // ---------------------------------------------------------------------

  Widget _buildAppSettingsTab(ThemeData theme) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final branding = [_logoFaviconCard(theme), _appTitlesCard(theme)];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: branding[0]),
                  const SizedBox(width: 16),
                  Expanded(child: branding[1]),
                ],
              )
            else ...[
              branding[0],
              const SizedBox(height: 16),
              branding[1],
            ],
            const SizedBox(height: 16),
            _navigationManagementCard(theme),
          ],
        );
      },
    );
  }

  Widget _logoFaviconCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.image_outlined, size: 20),
                const SizedBox(width: 8),
                Text('Logo & Favicon',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              "Upload and manage your application's visual identity",
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            _fieldLabel('Logo URL'),
            _settingInputRow(
              theme,
              controller: _logoController,
              hint: 'https://logo.png',
              settingKey: 'logo_url',
            ),
            const SizedBox(height: 16),
            _fieldLabel('Favicon URL (180x180)'),
            _settingInputRow(
              theme,
              controller: _faviconController,
              hint: 'https://favicon.png',
              settingKey: 'favicon_url',
            ),
            const SizedBox(height: 4),
            Text(
              'Recommended: 180x180 pixels',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _appTitlesCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.title, size: 20),
                const SizedBox(width: 8),
                Text('App Titles',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              "Configure your application's title and branding",
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            _fieldLabel('Site Title'),
            _settingInputRow(
              theme,
              controller: _siteTitleController,
              hint: 'My Site',
              settingKey: 'site_title',
              withUpload: false,
            ),
            const SizedBox(height: 16),
            _fieldLabel('App Title'),
            _settingInputRow(
              theme,
              controller: _appTitleController,
              hint: 'My App',
              settingKey: 'app_title',
              withUpload: false,
            ),
          ],
        ),
      ),
    );
  }

  Widget _settingInputRow(
    ThemeData theme, {
    required TextEditingController controller,
    required String hint,
    required String settingKey,
    bool withUpload = true,
  }) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            decoration: InputDecoration(hintText: hint),
          ),
        ),
        const SizedBox(width: 8),
        if (withUpload) ...[
          OutlinedButton.icon(
            onPressed: _uploading ? null : () => _uploadSetting(settingKey),
            icon: const Icon(Icons.upload, size: 16),
            label: const Text('Upload'),
          ),
          const SizedBox(width: 8),
        ],
        FilledButton(
          onPressed: () => _saveSetting(settingKey),
          child: const Text('Save'),
        ),
      ],
    );
  }

  Widget _navigationManagementCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.menu, size: 20),
                const SizedBox(width: 8),
                Text('Navigation Menu Management',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Manage all navigation menu items including built-in routes '
              'and custom items',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            Text('All Navigation Items',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            if (_navItems.isEmpty)
              Text('No navigation items.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
            else
              for (final item in _navItems)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _navItemCard(theme, item),
                ),
            const SizedBox(height: 16),
            _addMenuItemForm(theme),
            const SizedBox(height: 16),
            for (final item in _menuItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _menuItemCard(theme, item),
              ),
          ],
        ),
      ),
    );
  }

  Widget _navItemCard(ThemeData theme, NavigationItem item) {
    if (_editingNavId == item.id) {
      return _navItemEditForm(theme);
    }
    final icon = materialIconForLucide(item.icon);
    final rawIcon =
        (item.icon == null || item.icon!.isEmpty) ? null : item.icon;
    final iconLabel = rawIcon == null
        ? '📄'
        : (rawIcon.length <= 2 ? rawIcon : rawIcon.substring(0, 2));
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline),
        color: theme.colorScheme.onSurface.withOpacity(0.02),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    color: theme.colorScheme.primary.withOpacity(0.1),
                  ),
                  child: Center(
                    child: icon != null
                        ? Icon(icon, size: 16, color: theme.colorScheme.primary)
                        : Text(iconLabel,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(item.title,
                              style: theme.textTheme.bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600)),
                          if (item.authRequired)
                            const _Badge('Auth', tone: _BadgeTone.secondary),
                          if (item.adminOnly)
                            const _Badge('Admin', tone: _BadgeTone.destructive),
                          if (item.isBuiltIn)
                            const _Badge('Built-in', tone: _BadgeTone.outline),
                          _Badge(
                            item.isActive ? 'Active' : 'Inactive',
                            tone: item.isActive
                                ? _BadgeTone.active
                                : _BadgeTone.secondary,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(item.url,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                      if (item.description != null &&
                          item.description!.isNotEmpty)
                        Text(item.description!,
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => _startEditingNavItem(item),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit'),
              ),
              OutlinedButton(
                onPressed: () => _toggleNavItem(item),
                child: Text(item.isActive ? 'Hide' : 'Show'),
              ),
              if (!item.isBuiltIn)
                IconButton(
                  tooltip: 'Delete',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.delete_outline,
                      size: 18, color: theme.colorScheme.error),
                  onPressed: () => _deleteNavItem(item),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _navItemEditForm(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.primary.withOpacity(0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 280,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _fieldLabel('Title'),
                    TextField(controller: _navTitle),
                  ],
                ),
              ),
              SizedBox(
                width: 280,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _fieldLabel('URL'),
                    TextField(controller: _navUrl),
                  ],
                ),
              ),
              SizedBox(
                width: 280,
                child: AdminIconPickerField(
                  label: 'Icon',
                  value: _navIcon,
                  onChanged: (v) => setState(() => _navIcon = v),
                ),
              ),
              SizedBox(
                width: 280,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _fieldLabel('Description'),
                    TextField(
                      controller: _navDescription,
                      decoration:
                          const InputDecoration(hintText: 'Optional description'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: _navAuthRequired,
                    onChanged: (v) =>
                        setState(() => _navAuthRequired = v),
                  ),
                  Text('Auth Required', style: theme.textTheme.bodySmall),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: _navAdminOnly,
                    onChanged: (v) => setState(() => _navAdminOnly = v),
                  ),
                  Text('Admin Only', style: theme.textTheme.bodySmall),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              FilledButton.icon(
                onPressed: _saveEditingNavItem,
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('Save'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _cancelEditingNavItem,
                icon: const Icon(Icons.close, size: 16),
                label: const Text('Cancel'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _addMenuItemForm(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Add Custom Menu Item',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 220,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _fieldLabel('Title'),
                    TextField(
                      controller: _newMenuTitle,
                      decoration:
                          const InputDecoration(hintText: 'Menu Title'),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 220,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _fieldLabel('URL'),
                    TextField(
                      controller: _newMenuUrl,
                      decoration: const InputDecoration(
                          hintText: '/path or https://...'),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 220,
                child: AdminIconPickerField(
                  label: 'Icon',
                  value: _newMenuIcon,
                  onChanged: (v) => setState(() => _newMenuIcon = v),
                ),
              ),
              SizedBox(
                width: 120,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _fieldLabel('Position'),
                    TextField(
                      controller: _newMenuPosition,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(hintText: '0'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _addMenuItem,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Menu Item'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _menuItemCard(ThemeData theme, CustomMenuItem item) {
    final icon = materialIconForLucide(item.icon);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.icon != null && item.icon!.isNotEmpty) ...[
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      color: theme.colorScheme.onSurface.withOpacity(0.06),
                    ),
                    child: Center(
                      child: icon != null
                          ? Icon(icon, size: 16)
                          : Text(
                              item.icon!.length <= 2
                                  ? item.icon!
                                  : item.icon!.substring(0, 2),
                              style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(item.title,
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      Text(item.url,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Badge(
                item.isActive ? 'Active' : 'Inactive',
                tone:
                    item.isActive ? _BadgeTone.active : _BadgeTone.secondary,
              ),
              OutlinedButton(
                onPressed: () => _toggleMenuItem(item),
                child: Text(item.isActive ? 'Deactivate' : 'Activate'),
              ),
              IconButton(
                tooltip: 'Delete',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.delete_outline,
                    size: 18, color: theme.colorScheme.error),
                onPressed: () => _deleteMenuItem(item),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Small shared widgets
  // ---------------------------------------------------------------------

  Widget _fieldLabel(String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: theme.textTheme.bodySmall
            ?.copyWith(fontWeight: FontWeight.w500),
      ),
    );
  }
}

class _TabDef {
  const _TabDef(this.icon, this.label);
  final IconData icon;
  final String label;
}

enum _BadgeTone { active, secondary, destructive, outline }

class _Badge extends StatelessWidget {
  const _Badge(this.label, {this.tone = _BadgeTone.secondary});
  final String label;
  final _BadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (Color bg, Color fg, Color? border) = switch (tone) {
      _BadgeTone.active => (
          theme.colorScheme.primary,
          theme.colorScheme.onPrimary,
          null
        ),
      _BadgeTone.secondary => (
          theme.colorScheme.secondary,
          theme.colorScheme.onSecondary,
          null
        ),
      _BadgeTone.destructive => (
          theme.colorScheme.error,
          theme.colorScheme.onError,
          null
        ),
      _BadgeTone.outline => (
          Colors.transparent,
          theme.colorScheme.onSurfaceVariant,
          theme.colorScheme.outline
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: border != null ? Border.all(color: border) : null,
      ),
      child: Text(
        label,
        style: TextStyle(
            fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    this.description,
    required this.child,
  });
  final String title;
  final String? description;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600)),
            if (description != null) ...[
              const SizedBox(height: 4),
              Text(description!,
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant)),
            ],
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}

/// Confirmation dialog used before destructive actions (web AlertDialog).
Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String description,
  String confirmLabel = 'Delete',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(description),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(ctx).colorScheme.error,
            foregroundColor: Theme.of(ctx).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

String _capitalizeWords(String s) {
  return s
      .split(' ')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}

const List<String> _monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// toLocaleString()-style timestamp (no intl dependency in this project).
String _formatDateTime(DateTime? dt) {
  if (dt == null) return '';
  final d = dt.toLocal();
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final minute = d.minute.toString().padLeft(2, '0');
  final suffix = d.hour < 12 ? 'AM' : 'PM';
  return '${_monthNames[d.month - 1]} ${d.day}, ${d.year} '
      '$hour:$minute $suffix';
}

/// toLocaleDateString()-style date.
String _formatDate(DateTime? dt) {
  if (dt == null) return '';
  final d = dt.toLocal();
  return '${_monthNames[d.month - 1]} ${d.day}, ${d.year}';
}
