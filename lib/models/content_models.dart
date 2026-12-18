/// Dart models mirroring the Supabase schema (src/integrations/supabase/types.ts)
/// with JSON codecs compatible with the web app's row shapes.

class LyricSection {
  LyricSection({required this.id, required this.name, required this.content});
  String id;
  String name;
  String content;

  factory LyricSection.fromJson(Map<String, dynamic> json) => LyricSection(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        content: json['content'] as String? ?? '',
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'content': content};
}

class Lyric {
  Lyric({
    required this.id,
    required this.title,
    this.artist,
    this.youtubeUrl,
    this.facebookUrl,
    this.backgroundUrl,
    required this.sections,
    required this.isPublic,
    this.userId,
    required this.language,
    this.createdAt,
    this.updatedAt,
    this.userDisplayName,
  });

  final String id;
  String title;
  String? artist;
  String? youtubeUrl;
  String? facebookUrl;
  String? backgroundUrl;
  List<LyricSection> sections;
  bool isPublic;
  String? userId;
  String language;
  DateTime? createdAt;
  DateTime? updatedAt;
  String? userDisplayName;

  factory Lyric.fromRow(Map<String, dynamic> row) => Lyric(
        id: row['id'] as String,
        title: row['title'] as String? ?? '',
        artist: row['artist'] as String?,
        youtubeUrl: row['youtube_url'] as String?,
        facebookUrl: row['facebook_url'] as String?,
        backgroundUrl: row['background_url'] as String?,
        sections: _parseSections(row['sections']),
        isPublic: row['is_public'] as bool? ?? false,
        userId: row['user_id'] as String?,
        language: row['language'] as String? ?? 'English',
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
        updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? ''),
      );

  static List<LyricSection> _parseSections(dynamic sections) {
    if (sections is List) {
      return sections
          .whereType<Map>()
          .map((s) => LyricSection.fromJson(Map<String, dynamic>.from(s)))
          .toList();
    }
    return [];
  }

  Map<String, dynamic> toInsertJson() => {
        'title': title,
        'artist': artist,
        'youtube_url': youtubeUrl,
        'facebook_url': facebookUrl,
        'background_url': backgroundUrl,
        'sections': sections.map((s) => s.toJson()).toList(),
        'is_public': isPublic,
        'user_id': userId,
        'language': language,
      };
}

const lyricsSectionNames = <String>[
  'Verse 1', 'Verse 2', 'Verse 3', 'Verse 4', 'Verse 5',
  'Pre-Chorus', 'Chorus', 'Bridge', 'Ending',
];

const lyricsLanguages = <String>['English', 'မြန်မာ', 'Lisu', 'Others'];

// ---------------------------------------------------------------------------
// Chord sheets
// ---------------------------------------------------------------------------

class ChordBar {
  ChordBar({
    required this.id,
    required this.beats,
    this.isRepeat = false,
    this.repeatCount,
  });

  String id;
  List<String> beats;
  bool isRepeat;
  int? repeatCount;

  factory ChordBar.fromJson(Map<String, dynamic> json) => ChordBar(
        id: json['id'] as String? ?? '',
        beats: (json['beats'] as List? ?? [])
            .map((b) => b?.toString() ?? '')
            .toList(),
        isRepeat: json['isRepeat'] as bool? ?? false,
        repeatCount: json['repeatCount'] as int?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'beats': beats,
        'isRepeat': isRepeat,
        if (repeatCount != null) 'repeatCount': repeatCount,
      };
}

class ChordGroup {
  ChordGroup({required this.id, required this.name, required this.bars});

  String id;
  String name;
  List<ChordBar> bars;

  factory ChordGroup.fromJson(Map<String, dynamic> json) => ChordGroup(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        bars: (json['bars'] as List? ?? [])
            .whereType<Map>()
            .map((b) => ChordBar.fromJson(Map<String, dynamic>.from(b)))
            .toList(),
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'bars': bars.map((b) => b.toJson()).toList()};
}

class ChordSheet {
  ChordSheet({
    required this.id,
    required this.title,
    required this.key,
    required this.groups,
    this.tempo,
    this.timeSignature,
    this.artist,
    this.userId,
    this.isPublic = false,
    this.createdAt,
    this.updatedAt,
    this.userDisplayName,
  });

  final String id;
  String title;
  String key;
  List<ChordGroup> groups;
  int? tempo;
  String? timeSignature;
  String? artist;
  String? userId;
  bool isPublic;
  DateTime? createdAt;
  DateTime? updatedAt;
  String? userDisplayName;

  factory ChordSheet.fromRow(Map<String, dynamic> row) => ChordSheet(
        id: row['id'] as String,
        title: row['title'] as String? ?? '',
        key: row['key'] as String? ?? 'C',
        groups: _parseGroups(row['groups']),
        tempo: (row['tempo'] as num?)?.toInt(),
        timeSignature: row['time_signature'] as String?,
        artist: row['artist'] as String?,
        userId: row['user_id'] as String?,
        isPublic: row['is_public'] as bool? ?? false,
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
        updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? ''),
      );

  static List<ChordGroup> _parseGroups(dynamic groups) {
    if (groups is List) {
      return groups
          .whereType<Map>()
          .map((g) => ChordGroup.fromJson(Map<String, dynamic>.from(g)))
          .toList();
    }
    return [];
  }

  Map<String, dynamic> toInsertJson() => {
        'title': title,
        'key': key,
        'groups': groups.map((g) => g.toJson()).toList(),
        'tempo': tempo,
        'time_signature': timeSignature,
        'artist': artist,
        'is_public': isPublic,
        'user_id': userId,
      };
}

const timeSignatures = <String>['3/4', '4/4', '6/8'];

int getBeatsPerBar(String? timeSignature) {
  switch (timeSignature) {
    case '3/4':
      return 3;
    case '6/8':
      return 6;
    default:
      return 4;
  }
}

const musicalKeys = <String>[
  'C', 'C#', 'Db', 'D', 'D#', 'Eb', 'E', 'F', 'F#', 'Gb', 'G', 'G#', 'Ab',
  'A', 'A#', 'Bb', 'B',
];

const groupNames = <String>[
  'Intro', 'Verse', 'Pre-Chorus', 'Chorus', 'Solo', 'Bridge', 'Ending',
];

const commonChords = <String>[
  'C', 'C#', 'Db', 'D', 'D#', 'Eb', 'E', 'F', 'F#', 'Gb', 'G', 'G#', 'Ab',
  'A', 'A#', 'Bb', 'B',
  'Cm', 'C#m', 'Dbm', 'Dm', 'D#m', 'Ebm', 'Em', 'Fm', 'F#m', 'Gbm', 'Gm',
  'G#m', 'Abm', 'Am', 'A#m', 'Bbm', 'Bm',
  'C7', 'C#7', 'Db7', 'D7', 'D#7', 'Eb7', 'E7', 'F7', 'F#7', 'Gb7', 'G7',
  'G#7', 'Ab7', 'A7', 'A#7', 'Bb7', 'B7',
  'Cmaj7', 'C#maj7', 'Dbmaj7', 'Dmaj7', 'D#maj7', 'Ebmaj7', 'Emaj7', 'Fmaj7',
  'F#maj7', 'Gbmaj7', 'Gmaj7', 'G#maj7', 'Abmaj7', 'Amaj7', 'A#maj7',
  'Bbmaj7', 'Bmaj7',
  'Cm7', 'C#m7', 'Dbm7', 'Dm7', 'D#m7', 'Ebm7', 'Em7', 'Fm7', 'F#m7',
  'Gbm7', 'Gm7', 'G#m7', 'Abm7', 'Am7', 'A#m7', 'Bbm7', 'Bm7',
  'Csus2', 'Csus4', 'Dsus2', 'Dsus4', 'Esus2', 'Esus4', 'Fsus2', 'Fsus4',
  'Gsus2', 'Gsus4', 'Asus2', 'Asus4', 'Bsus2', 'Bsus4',
  'Cdim', 'Ddim', 'Edim', 'Fdim', 'Gdim', 'Adim', 'Bdim',
  'Caug', 'Daug', 'Eaug', 'Faug', 'Gaug', 'Aaug', 'Baug',
  'C6', 'D6', 'E6', 'F6', 'G6', 'A6', 'B6',
  'Cm6', 'Dm6', 'Em6', 'Fm6', 'Gm6', 'Am6', 'Bm6',
];

// ---------------------------------------------------------------------------
// Profile / auth-related
// ---------------------------------------------------------------------------

class Profile {
  Profile({
    required this.id,
    required this.userId,
    this.displayName,
    this.profilePhoto,
    this.status,
  });

  final String id;
  final String userId;
  String? displayName;
  String? profilePhoto;
  String? status;

  factory Profile.fromRow(Map<String, dynamic> row) => Profile(
        id: row['id'] as String,
        userId: row['user_id'] as String,
        displayName: row['display_name'] as String?,
        profilePhoto: row['profile_photo'] as String?,
        status: row['status'] as String?,
      );
}

enum UserRole { admin, moderator, user }

UserRole userRoleFromString(String? s) {
  switch (s) {
    case 'admin':
      return UserRole.admin;
    case 'moderator':
      return UserRole.moderator;
    default:
      return UserRole.user;
  }
}

// ---------------------------------------------------------------------------
// App settings / navigation / custom content
// ---------------------------------------------------------------------------

class AppSetting {
  AppSetting({
    required this.id,
    required this.key,
    this.value,
    this.description,
    this.settingType = 'text',
  });

  final String id;
  final String key;
  String? value;
  String? description;
  String settingType;

  factory AppSetting.fromRow(Map<String, dynamic> row) => AppSetting(
        id: row['id'] as String,
        key: row['key'] as String,
        value: row['value'] as String?,
        description: row['description'] as String?,
        settingType: row['setting_type'] as String? ?? 'text',
      );
}

class NavigationItem {
  NavigationItem({
    required this.id,
    required this.title,
    required this.url,
    required this.position,
    required this.isActive,
    required this.isBuiltIn,
    required this.authRequired,
    required this.adminOnly,
    this.icon,
    this.description,
  });

  final String id;
  String title;
  String url;
  int position;
  bool isActive;
  bool isBuiltIn;
  bool authRequired;
  bool adminOnly;
  String? icon;
  String? description;

  factory NavigationItem.fromRow(Map<String, dynamic> row) =>
      NavigationItem(
        id: row['id'] as String,
        title: row['title'] as String? ?? '',
        url: row['url'] as String? ?? '/',
        position: (row['position'] as num?)?.toInt() ?? 0,
        isActive: row['is_active'] as bool? ?? true,
        isBuiltIn: row['is_built_in'] as bool? ?? false,
        authRequired: row['auth_required'] as bool? ?? false,
        adminOnly: row['admin_only'] as bool? ?? false,
        icon: row['icon'] as String?,
        description: row['description'] as String?,
      );
}

class CustomContent {
  CustomContent({
    required this.id,
    required this.key,
    this.title,
    this.content,
    this.isActive = true,
  });

  final String id;
  final String key;
  String? title;
  String? content;
  bool isActive;

  factory CustomContent.fromRow(Map<String, dynamic> row) => CustomContent(
        id: row['id'] as String,
        key: row['key'] as String,
        title: row['title'] as String?,
        content: row['content'] as String?,
        isActive: row['is_active'] as bool? ?? true,
      );
}

class CustomMenuItem {
  CustomMenuItem({
    required this.id,
    required this.title,
    required this.url,
    this.icon,
    this.position,
    this.isActive = true,
  });

  final String id;
  String title;
  String url;
  String? icon;
  int? position;
  bool isActive;

  factory CustomMenuItem.fromRow(Map<String, dynamic> row) =>
      CustomMenuItem(
        id: row['id'] as String,
        title: row['title'] as String? ?? '',
        url: row['url'] as String? ?? '',
        icon: row['icon'] as String?,
        position: (row['position'] as num?)?.toInt(),
        isActive: row['is_active'] as bool? ?? true,
      );
}

// ---------------------------------------------------------------------------
// Social: posts, comments, replies, likes
// ---------------------------------------------------------------------------

class Post {
  Post({
    required this.id,
    required this.userId,
    required this.content,
    this.createdAt,
    this.updatedAt,
    this.likeCount = 0,
    this.commentCount = 0,
    this.likedByMe = false,
    this.authorDisplayName,
    this.authorPhoto,
  });

  final String id;
  final String userId;
  String content;
  DateTime? createdAt;
  DateTime? updatedAt;
  int likeCount;
  int commentCount;
  bool likedByMe;
  String? authorDisplayName;
  String? authorPhoto;

  factory Post.fromRow(Map<String, dynamic> row) => Post(
        id: row['id'] as String,
        userId: row['user_id'] as String,
        content: row['content'] as String? ?? '',
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
        updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? ''),
      );
}

class PostComment {
  PostComment({
    required this.id,
    required this.postId,
    required this.userId,
    required this.content,
    this.createdAt,
    this.updatedAt,
    this.replies = const [],
    this.authorDisplayName,
    this.authorPhoto,
  });

  final String id;
  final String postId;
  final String userId;
  String content;
  DateTime? createdAt;
  DateTime? updatedAt;
  List<PostCommentReply> replies;
  String? authorDisplayName;
  String? authorPhoto;

  factory PostComment.fromRow(Map<String, dynamic> row) => PostComment(
        id: row['id'] as String,
        postId: row['post_id'] as String,
        userId: row['user_id'] as String,
        content: row['content'] as String? ?? '',
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
        updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? ''),
      );
}

class PostCommentReply {
  PostCommentReply({
    required this.id,
    required this.commentId,
    required this.userId,
    required this.content,
    this.createdAt,
    this.authorDisplayName,
    this.authorPhoto,
  });

  final String id;
  final String commentId;
  final String userId;
  String content;
  DateTime? createdAt;
  String? authorDisplayName;
  String? authorPhoto;

  factory PostCommentReply.fromRow(Map<String, dynamic> row) =>
      PostCommentReply(
        id: row['id'] as String,
        commentId: row['comment_id'] as String,
        userId: row['user_id'] as String,
        content: row['content'] as String? ?? '',
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
      );
}

class SongComment {
  SongComment({
    required this.id,
    required this.userId,
    required this.content,
    this.lyricsId,
    this.chordSheetId,
    this.profileId,
    this.createdAt,
    this.authorDisplayName,
    this.authorPhoto,
  });

  final String id;
  final String userId;
  String content;
  String? lyricsId;
  String? chordSheetId;
  String? profileId;
  DateTime? createdAt;
  String? authorDisplayName;
  String? authorPhoto;

  factory SongComment.fromRow(Map<String, dynamic> row) => SongComment(
        id: row['id'] as String,
        userId: row['user_id'] as String,
        content: row['content'] as String? ?? '',
        lyricsId: row['lyrics_id'] as String?,
        chordSheetId: row['chord_sheet_id'] as String?,
        profileId: row['profile_id'] as String?,
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
      );
}

// ---------------------------------------------------------------------------
// Slideshow queue
// ---------------------------------------------------------------------------

class SlideshowQueueItem {
  SlideshowQueueItem({
    required this.id,
    required this.userId,
    required this.position,
    this.itemType = 'lyrics',
    this.lyricsId,
    this.canvasId,
    this.createdAt,
    this.customText,
    this.backgroundImage,
  });

  final String id;
  final String userId;
  int position;
  String itemType; // 'lyrics' | 'canvas'
  String? lyricsId;
  String? canvasId;
  DateTime? createdAt;
  String? customText;
  String? backgroundImage;

  factory SlideshowQueueItem.fromRow(Map<String, dynamic> row) =>
      SlideshowQueueItem(
        id: row['id'] as String,
        userId: row['user_id'] as String,
        position: (row['position'] as num?)?.toInt() ?? 0,
        itemType: row['item_type'] as String? ?? 'lyrics',
        lyricsId: row['lyrics_id'] as String?,
        canvasId: row['canvas_id'] as String?,
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
      );
}
