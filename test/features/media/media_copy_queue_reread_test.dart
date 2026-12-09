import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/media/presentation/media_copy_panel_card.dart';
import 'package:cupola/features/media/presentation/media_sources_provider.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';

import '../../test_helpers/fake_services.dart';

const _copy = (connectionId: 'radarr', movieId: 7);

/// A Radarr whose copy's download is read from a counted queue.
class _Radarr extends FakeRadarrService {
  int queueReads = 0;

  @override
  Future<List<Map<String, dynamic>>> getMovieQueue(int movieId) async {
    queueReads++;
    return const [];
  }
}

void main() {
  testWidgets(
    'removing or retrying a download reads the copy queue again at once',
    (tester) async {
      final radarr = _Radarr();
      final container = ProviderContainer(
        overrides: [radarrServiceForProvider.overrideWith((ref, id) => radarr)],
      );
      addTearDown(container.dispose);
      // The copy panel is showing the download: its queue is watched.
      final sub = container.listen(mediaRadarrQueueProvider(_copy), (_, _) {});
      addTearDown(sub.close);
      await tester.pump();
      expect(radarr.queueReads, 1);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => readRadarrCopyQueueAgain(
                  ref,
                  connectionId: _copy.connectionId,
                  movieId: _copy.movieId,
                ),
                child: const Text('Remove'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Remove'));
      await tester.pump();
      await tester.pump();

      expect(
        radarr.queueReads,
        2,
        reason: 'the panel must stop showing a download that was removed',
      );
    },
  );
}
