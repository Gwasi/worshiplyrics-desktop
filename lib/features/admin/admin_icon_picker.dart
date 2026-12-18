import 'package:flutter/material.dart';

/// One selectable icon for the admin icon pickers. The stored value is the
/// Lucide icon *name* (what navigation_items.icon / custom_menu_items.icon
/// hold in the web app); the [icon] is only used for native display.
class AdminIconOption {
  const AdminIconOption(this.name, this.icon);
  final String name;
  final IconData icon;
}

/// Curated subset of the web IconPicker's AVAILABLE_ICONS (lucide names),
/// mapped to Material icons. Values stay lucide names so the web app keeps
/// rendering the same rows.
const List<AdminIconOption> adminIconOptions = <AdminIconOption>[
  AdminIconOption('User', Icons.person),
  AdminIconOption('Plus', Icons.add),
  AdminIconOption('Music2', Icons.music_note),
  AdminIconOption('LogIn', Icons.login),
  AdminIconOption('LogOut', Icons.logout),
  AdminIconOption('Shield', Icons.shield),
  AdminIconOption('ExternalLink', Icons.open_in_new),
  AdminIconOption('FileText', Icons.article),
  AdminIconOption('Home', Icons.home),
  AdminIconOption('Settings', Icons.settings),
  AdminIconOption('Search', Icons.search),
  AdminIconOption('Menu', Icons.menu),
  AdminIconOption('Globe', Icons.public),
  AdminIconOption('Edit', Icons.edit),
  AdminIconOption('Trash2', Icons.delete),
  AdminIconOption('Star', Icons.star),
  AdminIconOption('Heart', Icons.favorite),
  AdminIconOption('Play', Icons.play_arrow),
  AdminIconOption('Pause', Icons.pause),
  AdminIconOption('Calendar', Icons.calendar_today),
  AdminIconOption('Clock', Icons.access_time),
  AdminIconOption('Mail', Icons.mail),
  AdminIconOption('Phone', Icons.phone),
  AdminIconOption('Camera', Icons.photo_camera),
  AdminIconOption('Download', Icons.download),
  AdminIconOption('Upload', Icons.upload),
  AdminIconOption('Share', Icons.share),
  AdminIconOption('Copy', Icons.copy),
  AdminIconOption('Bookmark', Icons.bookmark),
  AdminIconOption('Flag', Icons.flag),
  AdminIconOption('Info', Icons.info),
  AdminIconOption('Database', Icons.storage),
  AdminIconOption('Cloud', Icons.cloud),
  AdminIconOption('Lock', Icons.lock),
  AdminIconOption('Unlock', Icons.lock_open),
  AdminIconOption('Key', Icons.key),
  AdminIconOption('Eye', Icons.visibility),
  AdminIconOption('EyeOff', Icons.visibility_off),
  AdminIconOption('Zap', Icons.bolt),
  AdminIconOption('Layers', Icons.layers),
  AdminIconOption('Grid', Icons.grid_view),
  AdminIconOption('List', Icons.list),
  AdminIconOption('Box', Icons.inventory_2),
  AdminIconOption('Tag', Icons.label),
  AdminIconOption('Link', Icons.link),
  AdminIconOption('Image', Icons.image),
  AdminIconOption('Video', Icons.video_library),
  AdminIconOption('File', Icons.insert_drive_file),
  AdminIconOption('Code', Icons.code),
  AdminIconOption('Monitor', Icons.desktop_windows),
  AdminIconOption('Smartphone', Icons.smartphone),
  AdminIconOption('Mic', Icons.mic),
  AdminIconOption('Sun', Icons.light_mode),
  AdminIconOption('Moon', Icons.dark_mode),
  AdminIconOption('Volume', Icons.volume_up),
  AdminIconOption('Users', Icons.people),
  AdminIconOption('UserPlus', Icons.person_add),
  AdminIconOption('MessageCircle', Icons.chat),
  AdminIconOption('Send', Icons.send),
  AdminIconOption('Inbox', Icons.inbox),
  AdminIconOption('Bell', Icons.notifications),
  AdminIconOption('AlertTriangle', Icons.warning),
  AdminIconOption('Briefcase', Icons.work),
  AdminIconOption('GraduationCap', Icons.school),
  AdminIconOption('Award', Icons.workspace_premium),
  AdminIconOption('Trophy', Icons.emoji_events),
  AdminIconOption('Gift', Icons.card_giftcard),
  AdminIconOption('Palette', Icons.palette),
  AdminIconOption('Book', Icons.book),
  AdminIconOption('BookOpen', Icons.menu_book),
  AdminIconOption('Library', Icons.library_books),
  AdminIconOption('Newspaper', Icons.newspaper),
  AdminIconOption('Headphones', Icons.headphones),
  AdminIconOption('Cog', Icons.settings_suggest),
  AdminIconOption('Type', Icons.title),
  AdminIconOption('LayoutDashboard', Icons.dashboard),
  AdminIconOption('Megaphone', Icons.campaign),
];

/// Material icon for a stored lucide name, or null when unknown.
IconData? materialIconForLucide(String? name) {
  if (name == null || name.isEmpty) return null;
  for (final option in adminIconOptions) {
    if (option.name == name) return option.icon;
  }
  return null;
}

/// Field that opens [showAdminIconPickerDialog]; the callback receives the
/// picked lucide name ('' clears the selection).
class AdminIconPickerField extends StatelessWidget {
  const AdminIconPickerField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
  });

  final String? value;
  final ValueChanged<String> onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = (value ?? '').trim();
    final icon = materialIconForLucide(name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Text(label!, style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
        ],
        OutlinedButton.icon(
          onPressed: () async {
            final picked = await showAdminIconPickerDialog(
              context,
              selected: name.isEmpty ? null : name,
            );
            if (picked != null) onChanged(picked);
          },
          icon: Icon(icon ?? Icons.category, size: 18),
          label: Text(name.isEmpty ? 'Select icon' : name),
        ),
      ],
    );
  }
}

/// Searchable grid of lucide-named icons (port of IconPicker.tsx). Returns
/// the picked name, '' for "no icon", or null when dismissed.
Future<String?> showAdminIconPickerDialog(
  BuildContext context, {
  String? selected,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _IconPickerDialog(selected: selected),
  );
}

class _IconPickerDialog extends StatefulWidget {
  const _IconPickerDialog({this.selected});
  final String? selected;

  @override
  State<_IconPickerDialog> createState() => _IconPickerDialogState();
}

class _IconPickerDialogState extends State<_IconPickerDialog> {
  String _query = '';

  List<AdminIconOption> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return adminIconOptions;
    return adminIconOptions
        .where((o) => o.name.toLowerCase().contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = (widget.selected ?? '').trim();

    // Keep a non-standard stored value selectable/visible.
    final extra = selected.isNotEmpty &&
            !adminIconOptions.any((o) => o.name == selected)
        ? <AdminIconOption>[
            AdminIconOption(
                selected, materialIconForLucide(selected) ?? Icons.category),
          ]
        : const <AdminIconOption>[];
    final options = [...extra, ..._filtered];

    return AlertDialog(
      title: const Text('Select Icon'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Search icons...',
                prefixIcon: Icon(Icons.search, size: 20),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.45,
              ),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _IconCell(
                      option: const AdminIconOption('None', Icons.block),
                      selected: selected.isEmpty,
                      onTap: () => Navigator.of(context).pop(''),
                    ),
                    for (final option in options)
                      _IconCell(
                        option: option,
                        selected: option.name == selected,
                        onTap: () => Navigator.of(context).pop(option.name),
                      ),
                  ],
                ),
              ),
            ),
            if (selected.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Current: $selected',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _IconCell extends StatelessWidget {
  const _IconCell({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final AdminIconOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color =
        selected ? theme.colorScheme.primary : theme.colorScheme.onSurface;
    return Tooltip(
      message: option.name,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 64,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline.withOpacity(0.5),
            ),
            color: selected
                ? theme.colorScheme.primary.withOpacity(0.08)
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(option.icon, size: 22, color: color),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  option.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 9, color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
