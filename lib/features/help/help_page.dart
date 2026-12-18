import 'package:flutter/material.dart';

import '../../widgets/app_page.dart';

/// Port of src/pages/Help.tsx — searchable FAQ with accordion sections.
class HelpPage extends StatefulWidget {
  const HelpPage({super.key});

  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpTopic {
  const _HelpTopic(this.q, this.steps);
  final String q;
  final List<_HelpStep> steps;
}

class _HelpStep {
  const _HelpStep(this.t, [this.icons = const []]);
  final String t;
  final List<IconData> icons;
}

class _HelpSection {
  const _HelpSection(this.title, this.topics);
  final String title;
  final List<_HelpTopic> topics;
}

const _sections = <_HelpSection>[
  _HelpSection('Getting started', [
    _HelpTopic('Create an account or sign in', [
      _HelpStep(
          'Tap your Profile picture at the top right (or go to the sign-in page).',
          [Icons.account_circle_outlined]),
      _HelpStep('Enter your email and password, then tap Sign up or Sign in.'),
      _HelpStep('After signing in you land on the News Feed.'),
    ]),
    _HelpTopic('Forgot your password', [
      _HelpStep('On the sign-in page tap "Forgot password".'),
      _HelpStep('Enter your email and open the reset link we send you.'),
      _HelpStep('Type a new password. Passwords are case-sensitive.'),
    ]),
    _HelpTopic('Switch light / dark mode', [
      _HelpStep('Tap the sun / moon button at the top right.',
          [Icons.light_mode_outlined, Icons.dark_mode_outlined]),
    ]),
    _HelpTopic('Find your way around', [
      _HelpStep('Bottom bar: Home, Lyrics, Hymns, Decks and more.',
          [Icons.home_outlined, Icons.article_outlined, Icons.menu_book_outlined, Icons.dashboard_customize_outlined]),
      _HelpStep('Top right: Help (this page), your Profile picture and the light/dark toggle.',
          [Icons.help_outline, Icons.account_circle_outlined, Icons.light_mode_outlined]),
      _HelpStep('Use the search bar at the top to find lyrics, hymns and chords.',
          [Icons.search]),
    ]),
  ]),
  _HelpSection('Your profile & account', [
    _HelpTopic('Change your profile picture', [
      _HelpStep('Tap your Profile picture at the top right.',
          [Icons.account_circle_outlined]),
      _HelpStep('Tap the settings icon, then choose a new photo and save.',
          [Icons.settings]),
    ]),
    _HelpTopic('Change your username', [
      _HelpStep('Open Account Settings from your profile.', [Icons.settings]),
      _HelpStep('Type your new username and tap Save.', [Icons.save_outlined]),
    ]),
    _HelpTopic('Change your password', [
      _HelpStep('Open Account Settings.', [Icons.settings]),
      _HelpStep('Enter the new password twice and tap Change password.',
          [Icons.lock_outline]),
    ]),
    _HelpTopic('Update your status', [
      _HelpStep('Open your profile and edit your status text, then save.',
          [Icons.edit_outlined]),
    ]),
    _HelpTopic("Visit someone else's profile", [
      _HelpStep('Tap their picture or name on any post or comment.',
          [Icons.account_circle_outlined]),
    ]),
  ]),
  _HelpSection('News Feed', [
    _HelpTopic('Write a post', [
      _HelpStep('On the Feed, type in the post box and tap Post.',
          [Icons.edit_outlined]),
      _HelpStep('Paste a YouTube link and it shows as a playable video.',
          [Icons.video_library_outlined]),
    ]),
    _HelpTopic('Like, comment and reply', [
      _HelpStep('Tap the heart to like a post.', [Icons.favorite]),
      _HelpStep('Tap Comment to write a comment, or Reply under a comment.',
          [Icons.mode_comment_outlined, Icons.reply]),
      _HelpStep('You can edit or delete your own posts and comments.',
          [Icons.edit_outlined, Icons.delete_outline]),
    ]),
  ]),
  _HelpSection('Lyrics', [
    _HelpTopic('Browse lyrics', [
      _HelpStep('Open Lyrics from the bottom bar.',
          [Icons.article_outlined]),
      _HelpStep(
          'Filter by English, မြန်မာ, Lisu, or open the Others menu for other languages.',
          [Icons.public]),
    ]),
    _HelpTopic('Add a new song (lyrics)', [
      _HelpStep('Tap Create, then Lyrics.',
          [Icons.add, Icons.article_outlined]),
      _HelpStep(
          'Enter the title and choose a language. Pick Others to type your own language name.',
          [Icons.public]),
      _HelpStep(
          'Optional: add a YouTube link and a background image/video link for the slideshow.',
          [Icons.video_library_outlined, Icons.image_outlined]),
      _HelpStep(
          'Tap "Add New Verse", choose Verse 1, Chorus, Bridge etc. and type the words.',
          [Icons.add, Icons.title]),
      _HelpStep('Choose public or private, then tap Create Lyrics.',
          [Icons.public, Icons.lock_outline]),
    ]),
    _HelpTopic('Edit or delete your lyrics', [
      _HelpStep('Open the song and tap Edit. Change anything, then Save, or tap Delete.',
          [Icons.edit_outlined, Icons.save_outlined, Icons.delete_outline]),
    ]),
    _HelpTopic('Share a song', [
      _HelpStep(
          'Open the song and tap Share. The share dialog shows the link you can send to any app.',
          [Icons.share_outlined]),
    ]),
  ]),
  _HelpSection('Hymns', [
    _HelpTopic('Find a hymn', [
      _HelpStep('Open Hymns from the bottom bar.',
          [Icons.menu_book_outlined]),
      _HelpStep('Search by number or title (e.g. "0001" or "God is Good").',
          [Icons.search]),
      _HelpStep(
          'Filter by language and use Sort to order by number, title, language or recent.',
          [Icons.public, Icons.sort]),
    ]),
    _HelpTopic('Create a hymn', [
      _HelpStep('On Hymns tap New.', [Icons.add]),
      _HelpStep('Leave the # box empty to get the next number automatically, or type one.',
          [Icons.tag]),
      _HelpStep('Choose a language (needed to publish).', [Icons.public]),
      _HelpStep(
          'Add text or upload scanned page images. Select an image to use Crop and Enhance (Document, Crisp B&W, Invert, sliders).',
          [Icons.title, Icons.image_outlined, Icons.crop, Icons.tune]),
      _HelpStep('Switch Public on to publish, or keep it as a Draft, then Save.',
          [Icons.public, Icons.save_outlined]),
    ]),
  ]),
  _HelpSection('Decks (slides)', [
    _HelpTopic('Create a deck', [
      _HelpStep('Open Decks and tap New.',
          [Icons.dashboard_customize_outlined, Icons.add]),
      _HelpStep('Use the toolbar to add text, images, videos, shapes and arrows.',
          [Icons.title, Icons.image_outlined, Icons.video_library_outlined,
           Icons.format_shapes, Icons.arrow_right_alt]),
      _HelpStep('Add slides in the slide list; drag to reorder.',
          [Icons.drag_handle]),
      _HelpStep('Save, and switch Public on to share it.',
          [Icons.save_outlined, Icons.public]),
    ]),
    _HelpTopic('Editor controls', [
      _HelpStep(
          'Click to select, drag to move, corner handles to resize, top handle to rotate.'),
      _HelpStep(
          'Shift-click or drag a box to select many; right-click to group, lock, or bring forward / send backward.',
          [Icons.lock_outline, Icons.layers]),
      _HelpStep('Merge shapes with Union, Combine, Subtract or Intersect.',
          [Icons.format_shapes]),
      _HelpStep('Undo / Redo buttons (Ctrl+Z / Ctrl+Y).',
          [Icons.undo, Icons.redo]),
      _HelpStep('Layers panel lists everything on the slide; hide/show panels with the side arrows.',
          [Icons.layers, Icons.chevron_left, Icons.chevron_right]),
      _HelpStep('Pick a background color and transition effect for each slide.',
          [Icons.palette, Icons.slideshow]),
    ]),
    _HelpTopic("Copy someone's public deck", [
      _HelpStep('Open a public deck and tap Duplicate to make your own editable copy.',
          [Icons.copy_all]),
    ]),
  ]),
  _HelpSection('Slideshow', [
    _HelpTopic('Play right away', [
      _HelpStep(
          'Tap Play on a song, hymn or deck. It opens full screen without touching your queue.',
          [Icons.play_arrow]),
    ]),
    _HelpTopic('Add songs, hymns and decks to the queue', [
      _HelpStep(
          'On a song, tap the slideshow icon to add it to the queue. On a hymn or deck, tap + Queue.',
          [Icons.slideshow, Icons.add]),
      _HelpStep('Open the Slideshow queue to see your list, drag to reorder or remove items.',
          [Icons.list_alt, Icons.drag_handle, Icons.delete_outline]),
    ]),
    _HelpTopic('Start the slideshow', [
      _HelpStep('In the queue tap Start Slideshow. It opens full screen.',
          [Icons.play_arrow]),
      _HelpStep(
          'Or tap "Present On External Display" to show slides fullscreen while you control them in the app.',
          [Icons.monitor]),
    ]),
    _HelpTopic('Slideshow controls', [
      _HelpStep(
          'Next: Right arrow, Down arrow, Page Down, or tap the right side.',
          [Icons.chevron_right]),
      _HelpStep(
          'Previous: Left arrow, Up arrow, Page Up, or tap the left side. Going back from the first slide jumps to the last slide of the previous song.',
          [Icons.chevron_left]),
      _HelpStep('Exit: Esc key or the X button.', [Icons.close]),
      _HelpStep(
          'Text shrinks automatically to fit; video backgrounds keep playing between slides.',
          [Icons.title, Icons.video_library_outlined]),
    ]),
  ]),
  _HelpSection('Chords', [
    _HelpTopic('View and create chord sheets', [
      _HelpStep('Open Chords to browse.', [Icons.piano_outlined]),
      _HelpStep('Tap Create, then Chord sheet. Set key, tempo, and add chord groups, then save.',
          [Icons.add, Icons.save_outlined]),
    ]),
  ]),
  _HelpSection('Other', [
    _HelpTopic('Contact us', [
      _HelpStep('Use the Contact form at the bottom of the site to send a message.',
          [Icons.mode_comment_outlined]),
    ]),
  ]),
];

class _HelpPageState extends State<HelpPage> {
  String _query = '';

  List<_HelpSection> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _sections;
    return _sections
        .map((sec) => _HelpSection(
              sec.title,
              sec.topics
                  .where((t) =>
                      '${sec.title} ${t.q} ${t.steps.map((s) => s.t).join(' ')}'
                          .toLowerCase()
                          .contains(q))
                  .toList(),
            ))
        .where((sec) => sec.topics.isNotEmpty)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _filtered;

    return AppPage(
      maxContentWidth: 768,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Help',
              style: theme.textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text('Learn how to use every part of WorshipLyrics.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 24),
          TextField(
            decoration: InputDecoration(
              hintText: 'Search help (e.g. password, queue, hymn)',
              prefixIcon: const Icon(Icons.search, size: 18),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 24),
          for (final section in filtered) ...[
            Text(section.title,
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            for (final topic in section.topics)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ExpansionTile(
                  title: Text(topic.q,
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(fontWeight: FontWeight.w500)),
                  childrenPadding:
                      const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final step in topic.steps)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(step.t,
                                      style: theme.textTheme.bodyMedium),
                                  for (final icon in step.icons)
                                    Container(
                                      margin: const EdgeInsets.symmetric(
                                          horizontal: 2),
                                      padding: const EdgeInsets.all(2),
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                            color: theme
                                                .colorScheme.outline),
                                        borderRadius:
                                            BorderRadius.circular(4),
                                        color: theme.colorScheme.onSurface
                                            .withOpacity(0.05),
                                      ),
                                      child: Icon(icon, size: 13),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 24),
          ],
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text('No help topics match your search.',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ),
            ),
        ],
      ),
    );
  }
}
