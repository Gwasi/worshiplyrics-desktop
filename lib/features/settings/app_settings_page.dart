import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/content_models.dart';
import '../../services/auth_service.dart';
import '../../services/content_services.dart';
import '../../services/platform_services.dart';
import '../../widgets/app_page.dart';

/// Port of src/pages/AppSettings.tsx (the /app-settings route) plus the
/// Basic Information / Visual Elements / All Settings sections of
/// src/components/AppSettings.tsx, extended with a Home Slides tab for the
/// home_slide_N_* / home_slides_autoplay / home_slides_interval overrides
/// (managed on the web in the admin panel's Home Page tab).
///
/// Access rule matches the web: admin only — non-admins are redirected to
/// '/' once the role resolves.
class AppSettingsPage extends StatefulWidget {
  const AppSettingsPage({super.key});

  @override
  State<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends State<AppSettingsPage> {
  final _admin = AdminService();
  final _menuService = CustomMenuItemsService();
  final _upload = UploadService();

  // Role gate — mirrors useUserRole's own query + loading state.
  UserRole _role = UserRole.user;
  bool _roleLoading = true;
  bool _roleFetching = false;
  String? _roleForUserId;
  bool _redirecting = false;

  int _tabIndex = 0; // web defaultValue="general"

  // General tab — per-row value drafts keyed by app_settings.id.
  final _settingControllers = <String, TextEditingController>{};
  bool _saving = false;

  // Branding tab — site_title / app_title / logo_url / favicon_url drafts.
  static const _brandingKeys = [
    'site_title',
    'app_title',
    'logo_url',
    'favicon_url',
  ];
  final _brandingControllers = <String, TextEditingController>{};
  final _brandingDirty = <String>{};
  bool _brandingInitialised = false;
  bool _uploading = false;

  // Menu tab.
  List<CustomMenuItem> _menuItems = [];
  bool _menuLoading = true;

  // Home Slides tab — custom_content home_slide_* / home_slides_* items.
  List<CustomContent> _slideItems = [];
  bool _slidesLoading = true;
  final _slideControllers = <String, TextEditingController>{};
  final _slideTimers = <String, Timer>{};

  static const _tabs = <_TabDef>[
    _TabDef(Icons.settings_outlined, 'General'),
    _TabDef(Icons.menu, 'Menu Items'),
    _TabDef(Icons.image_outlined, 'Branding'),
    _TabDef(Icons.photo_library, 'Home Slides'),
    _TabDef(Icons.palette_outlined, 'Appearance'),
    _TabDef(Icons.storage_outlined, 'System'),
  ];

  @override
  void initState() {
    super.initState();
    _ensureRole();
  }

  @override
  void dispose() {
    for (final timer in _slideTimers.values) {
      timer.cancel();
    }
    for (final controller in _slideControllers.values) {
      controller.dispose();
    }
    for (final controller in _settingControllers.values) {
      controller.dispose();
    }
    for (final controller in _brandingControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // Role gate + data loading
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
      await _loadMenuItems();
      await _loadSlideItems();
    }
  }

  Future<void> _loadMenuItems() async {
    if (mounted) setState(() => _menuLoading = true);
    try {
      final items = await _menuService.fetchAll();
      if (mounted) setState(() => _menuItems = items);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _menuLoading = false);
    }
  }

  Future<void> _loadSlideItems() async {
    if (mounted) setState(() => _slidesLoading = true);
    try {
      final custom = context.read<CustomContentService>();
      final items = await custom.fetchAll();
      final slides = items.where(_isSlideKey).toList()
        ..sort(_compareSlideKeys);
      if (mounted) setState(() => _slideItems = slides);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _slidesLoading = false);
    }
  }

  /// Quiet reload after an edit — no spinner flicker.
  Future<void> _reloadSlidesQuiet() async {
    try {
      final custom = context.read<CustomContentService>();
      final items = await custom.fetchAll();
      final slides = items.where(_isSlideKey).toList()
        ..sort(_compareSlideKeys);
      if (mounted) setState(() => _slideItems = slides);
    } catch (_) {
      // Keep the previous list.
    }
  }

  static bool _isSlideKey(CustomContent item) {
    final k = item.key;
    return k == 'home_slides_autoplay' ||
        k == 'home_slides_interval' ||
        RegExp(r'^home_slide_\d+_').hasMatch(k);
  }

  static const _slideFieldOrder = ['kicker', 'title', 'lead', 'points'];

  /// autoplay, interval, then slide 1..5 in field order.
  static int _compareSlideKeys(CustomContent a, CustomContent b) =>
      _rank(a.key).compareTo(_rank(b.key));

  static int _rank(String key) {
    if (key == 'home_slides_autoplay') return -2;
    if (key == 'home_slides_interval') return -1;
    final match = RegExp(r'^home_slide_(\d+)_(\w+)$').firstMatch(key);
    if (match == null) return 100;
    final slideNum = int.tryParse(match.group(1) ?? '') ?? 0;
    final field = _slideFieldOrder.indexOf(match.group(2) ?? '');
    return slideNum * 10 + (field < 0 ? 9 : field);
  }

  // ---------------------------------------------------------------------
  // General tab — app_settings rows
  // ---------------------------------------------------------------------

  TextEditingController _settingControllerFor(AppSetting s) =>
      _settingControllers.putIfAbsent(
          s.id, () => TextEditingController(text: s.value ?? ''));

  Future<void> _saveSettingRow(AppSetting s) async {
    final controller = _settingControllers[s.id];
    if (controller == null) return;
    setState(() => _saving = true);
    try {
      await context
          .read<SettingsService>()
          .updateSettingById(s.id, controller.text);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteSettingRow(AppSetting s) async {
    final ok = await _confirm(
      context,
      title: 'Delete Setting',
      description:
          'Are you sure you want to delete "${s.key}"? This action cannot be undone.',
    );
    if (!ok) return;
    try {
      await context.read<SettingsService>().deleteSetting(s.id);
    } catch (_) {
    }
  }

  Future<void> _showCreateSettingDialog() async {
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => const _CreateSettingDialog(),
    );
    if (created == true && mounted) {
    }
  }

  // ---------------------------------------------------------------------
  // Branding tab — components/AppSettings.tsx sections
  // ---------------------------------------------------------------------

  TextEditingController _brandingControllerFor(String key) {
    return _brandingControllers.putIfAbsent(
        key, () => TextEditingController());
  }

  void _onBrandingChanged(String key) {
    if (_brandingDirty.add(key)) setState(() {});
  }

  Future<void> _saveBranding(String key) async {
    final controller = _brandingControllers[key];
    if (controller == null) return;
    try {
      await context.read<SettingsService>().updateSetting(key, controller.text);
      if (!mounted) return;
      setState(() => _brandingDirty.remove(key));
    } catch (_) {
    }
  }

  /// Uploads an image and saves the URL (web AdminPanel FileUpload flow).
  Future<void> _uploadBranding(String key) async {
    final controller = _brandingControllers[key];
    if (controller == null) return;
    setState(() => _uploading = true);
    try {
      final url = await _upload.pickAndUpload();
      if (url != null) {
        controller.text = url;
        await context.read<SettingsService>().updateSetting(key, url);
        if (!mounted) return;
        setState(() => _brandingDirty.remove(key));
      }
    } catch (e) {
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Widget _brandingRow(
    ThemeData theme, {
    required String label,
    required String key,
    required String hint,
    String? helper,
    bool withUpload = false,
  }) {
    final controller = _brandingControllerFor(key);
    final dirty = _brandingDirty.contains(key);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                decoration: InputDecoration(hintText: hint),
                onChanged: (_) => _onBrandingChanged(key),
              ),
            ),
            const SizedBox(width: 8),
            if (withUpload) ...[
              OutlinedButton(
                onPressed: _uploading ? null : () => _uploadBranding(key),
                child: const Icon(Icons.upload, size: 18),
              ),
              const SizedBox(width: 8),
            ],
            FilledButton(
              // Web disables save until the field was edited.
              onPressed: dirty ? () => _saveBranding(key) : null,
              child: const Icon(Icons.save_outlined, size: 18),
            ),
          ],
        ),
        if (helper != null) ...[
          const SizedBox(height: 4),
          Text(helper,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------
  // Menu tab — custom_menu_items
  // ---------------------------------------------------------------------

  Future<void> _toggleMenuItem(CustomMenuItem item) async {
    final next = !item.isActive;
    try {
      await _menuService.setActive(item.id, next);
      if (!mounted) return;
      setState(() {
        final i = _menuItems.indexWhere((x) => x.id == item.id);
        if (i >= 0) _menuItems[i].isActive = next;
      });
    } catch (_) {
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
      if (!mounted) return;
      setState(() => _menuItems.removeWhere((x) => x.id == item.id));
    } catch (_) {
    }
  }

  Future<void> _showCreateMenuItemDialog() async {
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => const _CreateMenuItemDialog(),
    );
    if (created == true) {
      await _loadMenuItems();
    }
  }

  // ---------------------------------------------------------------------
  // Home Slides tab — custom_content editors
  // ---------------------------------------------------------------------

  TextEditingController _slideController(String id, String initial) =>
      _slideControllers.putIfAbsent(
          id, () => TextEditingController(text: initial));

  void _scheduleSlideUpdate(String key, String field, String value) {
    final id = '$key:$field';
    _slideTimers[id]?.cancel();
    _slideTimers[id] = Timer(const Duration(milliseconds: 800), () {
      _updateSlideContent(key, {field: value});
    });
  }

  Future<void> _updateSlideContent(
      String key, Map<String, dynamic> updates) async {
    final custom = context.read<CustomContentService>();
    try {
      await custom.updateByKey(key, updates);
      await _reloadSlidesQuiet();
    } catch (_) {
    }
  }

  Widget _slideEditorCard(ThemeData theme, CustomContent item) {
    final contentController =
        _slideController('${item.key}:content', item.content ?? '');
    final hasTitleField = item.key.contains('_title');
    final titleController = hasTitleField
        ? _slideController('${item.key}:title', item.title ?? '')
        : null;
    final contentLines = (item.key.contains('_description') ||
            item.key.contains('_lead') ||
            item.key.contains('_points'))
        ? 4
        : 2;
    return Card(
      key: ValueKey('slide-card-${item.id}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _slideTitle(item),
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Switch(
                  value: item.isActive,
                  onChanged: (v) =>
                      _updateSlideContent(item.key, {'is_active': v}),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (hasTitleField && titleController != null) ...[
              _fieldLabel('Title'),
              TextField(
                controller: titleController,
                onChanged: (v) =>
                    _scheduleSlideUpdate(item.key, 'title', v),
              ),
              const SizedBox(height: 12),
            ],
            _fieldLabel(hasTitleField ? 'Display Text' : 'Content'),
            TextField(
              controller: contentController,
              maxLines: contentLines,
              onChanged: (v) =>
                  _scheduleSlideUpdate(item.key, 'content', v),
            ),
          ],
        ),
      ),
    );
  }

  String _slideTitle(CustomContent item) {
    final title = (item.title ?? '').isNotEmpty
        ? item.title!
        : item.key.replaceFirst(RegExp('^home_'), '').replaceAll('_', ' ');
    return _capitalizeWords(title);
  }

  // ---------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthService>();
    final settingsSvc = context.watch<SettingsService>();

    // Keep the role gate in sync with auth changes without setState in build.
    final uid = auth.user?.id;
    if (uid != _roleForUserId && !_roleFetching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureRole();
      });
    }
    // Seed the Branding tab drafts once app settings have loaded.
    if (!_brandingInitialised && !settingsSvc.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _brandingInitialised = true;
          for (final key in _brandingKeys) {
            final existing = _brandingControllers[key];
            if (existing != null) {
              existing.text = settingsSvc.getSetting(key);
            } else {
              _brandingControllers[key] =
                  TextEditingController(text: settingsSvc.getSetting(key));
            }
          }
        });
      });
    }

    if (auth.loading || _roleLoading) {
      return _loadingState(theme, 'Loading...');
    }
    if (!auth.isAuthenticated || _role != UserRole.admin) {
      // Web guard: navigate('/') for unauthenticated or non-admin users.
      if (!_redirecting) {
        _redirecting = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) context.go('/');
        });
      }
      return _loadingState(theme, 'Loading...');
    }

    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: () => context.go('/admin'),
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('Back to Admin'),
              ),
              const SizedBox(width: 16),
              Icon(Icons.settings, size: 28, color: theme.colorScheme.onSurface),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'App Settings',
                      style: theme.textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Configure application settings and customizations',
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const _AdminOnlyBadge(),
            ],
          ),
          const SizedBox(height: 20),
          // Tab bar
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < _tabs.length; i++) _tabButton(i),
            ],
          ),
          const SizedBox(height: 20),
          switch (_tabIndex) {
            0 => _buildGeneralTab(theme, settingsSvc),
            1 => _buildMenuTab(theme),
            2 => _buildBrandingTab(theme, settingsSvc),
            3 => _buildHomeSlidesTab(theme),
            4 => _buildPlaceholderTab(
                theme,
                Icons.palette_outlined,
                'Appearance Settings',
                'Coming Soon',
                'Theme customization and appearance settings will be '
                    'available here.'),
            _ => _buildPlaceholderTab(
                theme,
                Icons.storage_outlined,
                'System Information',
                'System Status',
                'System monitoring and maintenance tools will be available '
                    'here.'),
          },
        ],
      ),
    );
  }

  Widget _loadingState(ThemeData theme, String message) {
    return AppPage(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 384),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(),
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

  Widget _tabButton(int index) {
    final tab = _tabs[index];
    final active = _tabIndex == index;
    final theme = Theme.of(context);
    final color = active
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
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
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tab: General
  // ---------------------------------------------------------------------

  Widget _buildGeneralTab(ThemeData theme, SettingsService settingsSvc) {
    final settings = settingsSvc.allSettings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('General Settings',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600)),
            ),
            FilledButton.icon(
              onPressed: _showCreateSettingDialog,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Setting'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (settingsSvc.loading && settings.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: CircularProgressIndicator(),
            ),
          )
        else if (settings.isEmpty)
          _emptyStateCard(
            theme,
            icon: Icons.settings_outlined,
            title: 'No Settings Found',
            description:
                'Create your first application setting to get started.',
            actionLabel: 'Add First Setting',
            onAction: _showCreateSettingDialog,
          )
        else
          for (final s in settings)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _settingCard(theme, s),
            ),
      ],
    );
  }

  Widget _settingCard(ThemeData theme, AppSetting s) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.key,
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      if (s.description != null &&
                          s.description!.isNotEmpty)
                        Text(s.description!,
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                _Badge(s.settingType, tone: _BadgeTone.outline),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Delete',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.delete_outline,
                      size: 18, color: theme.colorScheme.error),
                  onPressed: () => _deleteSettingRow(s),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _settingControllerFor(s),
                    decoration:
                        const InputDecoration(hintText: 'Setting value'),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _saving ? null : () => _saveSettingRow(s),
                  child: const Icon(Icons.save_outlined, size: 18),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Menu Items
  // ---------------------------------------------------------------------

  Widget _buildMenuTab(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Custom Menu Items',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600)),
            ),
            FilledButton.icon(
              onPressed: _showCreateMenuItemDialog,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Menu Item'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_menuLoading)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_menuItems.isEmpty)
          _emptyStateCard(
            theme,
            icon: Icons.menu,
            title: 'No Menu Items',
            description:
                'Create custom menu items to extend the navigation.',
            actionLabel: 'Add First Menu Item',
            onAction: _showCreateMenuItemDialog,
          )
        else
          for (final item in _menuItems)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _menuItemCard(theme, item),
            ),
      ],
    );
  }

  Widget _menuItemCard(ThemeData theme, CustomMenuItem item) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.link, size: 18, color: theme.colorScheme.onSurface),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.title,
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      Text(item.url,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                _Badge(
                  item.isActive ? 'Active' : 'Inactive',
                  tone: item.isActive
                      ? _BadgeTone.active
                      : _BadgeTone.secondary,
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: item.isActive
                      ? 'Deactivate'
                      : 'Activate',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    item.isActive
                        ? Icons.visibility_off
                        : Icons.visibility,
                    size: 18,
                  ),
                  onPressed: () => _toggleMenuItem(item),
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
            const SizedBox(height: 8),
            Row(
              children: [
                Text('Position: ${item.position ?? 0}',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant)),
                if (item.icon != null && item.icon!.isNotEmpty) ...[
                  const SizedBox(width: 16),
                  Text('Icon: ${item.icon}',
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Branding (components/AppSettings.tsx)
  // ---------------------------------------------------------------------

  Widget _buildBrandingTab(ThemeData theme, SettingsService settingsSvc) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Basic Information
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _cardHeading(theme, Icons.title, 'Basic Information',
                    'Configure the basic information displayed across your '
                    'application'),
                const SizedBox(height: 16),
                _brandingRow(
                  theme,
                  label: 'Site Title',
                  key: 'site_title',
                  hint: 'WorshipLyrics.Me',
                  helper: 'This appears in the browser tab title',
                ),
                const SizedBox(height: 16),
                _brandingRow(
                  theme,
                  label: 'App Title',
                  key: 'app_title',
                  hint: 'WorshipLyrics.Me',
                  helper: 'This appears in the application header',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        // Visual Elements
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _cardHeading(theme, Icons.image_outlined, 'Visual Elements',
                    'Configure logos, icons, and visual branding'),
                const SizedBox(height: 16),
                _brandingRow(
                  theme,
                  label: 'Logo URL',
                  key: 'logo_url',
                  hint: '/logo.png or https://example.com/logo.png',
                  helper: 'URL or path to your main logo image',
                  withUpload: true,
                ),
                const SizedBox(height: 16),
                _brandingRow(
                  theme,
                  label: 'Favicon URL',
                  key: 'favicon_url',
                  hint: '/favicon.ico',
                  helper: 'URL or path to your favicon image (PNG/ICO)',
                  withUpload: true,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        // All Settings (debug list from the web component)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _cardHeading(theme, Icons.settings_outlined, 'All Settings',
                    'View all configured settings (for debugging)'),
                const SizedBox(height: 12),
                if (settingsSvc.allSettings.isEmpty)
                  Text('No settings configured.',
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant))
                else
                  for (final s in settingsSvc.allSettings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(s.key,
                                    style: theme.textTheme.bodySmall
                                        ?.copyWith(
                                            fontWeight: FontWeight.w600)),
                                if (s.description != null &&
                                    s.description!.isNotEmpty)
                                  Text(s.description!,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                              color: theme.colorScheme
                                                  .onSurfaceVariant)),
                              ],
                            ),
                          ),
                          _Badge(s.settingType, tone: _BadgeTone.outline),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _cardHeading(
      ThemeData theme, IconData icon, String title, String description) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: theme.colorScheme.onSurface),
            const SizedBox(width: 8),
            Text(title,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 4),
        Text(description,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Home Slides
  // ---------------------------------------------------------------------

  Widget _buildHomeSlidesTab(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Home Slide Content',
            style:
                theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          'Override the home page slide labels, headlines, descriptions and '
          'bullet points, and control auto rotation with "home slides '
          'autoplay" (true/false) and "home slides interval" (seconds).',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        if (_slidesLoading)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_slideItems.isEmpty)
          Text('No home slide content configured.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
        else
          for (final item in _slideItems)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _slideEditorCard(theme, item),
            ),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // Tab: Appearance / System placeholders
  // ---------------------------------------------------------------------

  Widget _buildPlaceholderTab(
    ThemeData theme,
    IconData icon,
    String heading,
    String title,
    String description,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(heading,
            style:
                theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
            child: Column(
              children: [
                Icon(icon,
                    size: 48, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(height: 16),
                Text(title,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(description,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // Shared bits
  // ---------------------------------------------------------------------

  Widget _emptyStateCard(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required String description,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
        child: Column(
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(title,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(description,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.add, size: 18),
              label: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }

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

class _AdminOnlyBadge extends StatelessWidget {
  const _AdminOnlyBadge();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondary,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shield, size: 12, color: theme.colorScheme.onSecondary),
          const SizedBox(width: 4),
          Text(
            'Admin Only',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSecondary,
            ),
          ),
        ],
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

/// "Create New Setting" dialog — pages/AppSettings.tsx newSetting form.
class _CreateSettingDialog extends StatefulWidget {
  const _CreateSettingDialog();

  @override
  State<_CreateSettingDialog> createState() => _CreateSettingDialogState();
}

class _CreateSettingDialogState extends State<_CreateSettingDialog> {
  final _key = TextEditingController();
  final _value = TextEditingController();
  final _description = TextEditingController();
  String _type = 'text';
  bool _creating = false;

  @override
  void dispose() {
    _key.dispose();
    _value.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final key = _key.text.trim();
    if (key.isEmpty) {
      return;
    }
    setState(() => _creating = true);
    try {
      await context.read<SettingsService>().createSetting(
            key: key,
            value: _value.text,
            settingType: _type,
            description: _description.text,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Create New Setting'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add a new application setting',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _key,
                decoration: const InputDecoration(
                    labelText: 'Key', hintText: 'setting_key'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _value,
                decoration: const InputDecoration(
                    labelText: 'Value', hintText: 'Setting value'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _type,
                decoration: const InputDecoration(labelText: 'Type'),
                items: const [
                  DropdownMenuItem(value: 'text', child: Text('Text')),
                  DropdownMenuItem(value: 'number', child: Text('Number')),
                  DropdownMenuItem(value: 'boolean', child: Text('Boolean')),
                  DropdownMenuItem(value: 'json', child: Text('JSON')),
                ],
                onChanged: (value) =>
                    setState(() => _type = value ?? 'text'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                maxLines: 3,
                decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: 'Setting description'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _creating ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _creating ? null : _create,
          child: const Text('Create'),
        ),
      ],
    );
  }
}

/// "Create Menu Item" dialog — pages/AppSettings.tsx newMenuItem form.
class _CreateMenuItemDialog extends StatefulWidget {
  const _CreateMenuItemDialog();

  @override
  State<_CreateMenuItemDialog> createState() => _CreateMenuItemDialogState();
}

class _CreateMenuItemDialogState extends State<_CreateMenuItemDialog> {
  final _menuService = CustomMenuItemsService();
  final _title = TextEditingController();
  final _url = TextEditingController();
  final _icon = TextEditingController();
  final _position = TextEditingController(text: '0');
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _url.dispose();
    _icon.dispose();
    _position.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final title = _title.text.trim();
    final url = _url.text.trim();
    if (title.isEmpty || url.isEmpty) {
      return;
    }
    setState(() => _saving = true);
    try {
      await _menuService.add(
        title: title,
        url: url,
        icon: _icon.text.trim(),
        position: int.tryParse(_position.text.trim()) ?? 0,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Create Menu Item'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add a new custom menu item to the navigation',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _title,
                decoration: const InputDecoration(
                    labelText: 'Title', hintText: 'Menu item title'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _url,
                decoration: const InputDecoration(
                    labelText: 'URL', hintText: 'https://example.com'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _icon,
                decoration: const InputDecoration(
                    labelText: 'Icon (Lucide name)',
                    hintText: 'ExternalLink'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _position,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Position'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _create,
          child: const Text('Create'),
        ),
      ],
    );
  }
}
