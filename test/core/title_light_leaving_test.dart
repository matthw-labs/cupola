import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/pinned_image_cache.dart';
import 'package:cupola/core/room_art.dart';
import 'package:cupola/core/title_light.dart';

import '../test_helpers/demo_artwork.dart';

final _pixels = FutureProvider.autoDispose.family<ArtworkPixels?, String>(
  decodeArtworkPixels,
);

/// Found on a wall of five hundred posters: the image cache let go of a picture
/// before the light read from it was left, and leaving it threw.
void main() {
  testWidgets('a light is left in peace after the cache dropped its picture', (
    tester,
  ) async {
    // Another test's cache would be asked for the picture, and never answer.
    resetPinnedImageCaches();
    useDemoArtworkFiles();
    final container = ProviderContainer();
    final read = await tester.runAsync(() {
      final one = _pixels('https://art.example/agent-327-poster.jpg');
      container.listen(one, (_, _) {});
      return container.read(one.future);
    });
    expect(read?.width, greaterThan(0));

    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    // The cache lets go of a picture after the next frame, and asks for none.
    tester.binding.scheduleFrame();
    await tester.pump();
    container.dispose();
    expect(tester.takeException(), isNull);
  });
}
