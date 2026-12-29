import 'package:flutter_test/flutter_test.dart';
import 'package:worship_lyrics/services/media_player_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('dispose(null) completes without touching native players', () async {
    await MediaPlayerRegistry.dispose(null);
  });

  test(
    'disposeAll is idempotent and closes the registry for new players',
    () async {
      final first = MediaPlayerRegistry.disposeAll();
      final second = MediaPlayerRegistry.disposeAll();
      expect(identical(first, second), isTrue);
      await first;
      expect(MediaPlayerRegistry.isShuttingDown, isTrue);
      expect(MediaPlayerRegistry.create, throwsStateError);
    },
  );
}
