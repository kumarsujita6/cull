import 'package:cull/core/theme/app_theme.dart';
import 'package:cull/data/models/media_item.dart';
import 'package:cull/features/deck/deck_controller.dart';
import 'package:cull/features/deck/deck_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fakes.dart';

void main() {
  testWidgets('renders card metadata, handles button actions, and updates Trash Tray badge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const album = MediaAlbum(
      id: 'all',
      name: 'Recent',
      assetCount: 2,
      isAll: true,
    );
    final items = <MediaItem>[
      MediaItem(
        id: 'photo-1',
        sizeBytes: (4.2 * 1024 * 1024).round(),
        width: 4000,
        height: 3000,
        createdAt: DateTime(2026, 12, 19),
        albumId: 'all',
      ),
      MediaItem(
        id: 'photo-2',
        sizeBytes: (2.0 * 1024 * 1024).round(),
        width: 1920,
        height: 1080,
        createdAt: DateTime(2026, 12, 18),
        albumId: 'all',
      ),
    ];

    final gallery = FakeGalleryRepository(
      albums: const <MediaAlbum>[album],
      mediaByAlbum: <String, List<MediaItem>>{'all': items},
    );
    final store = FakeReviewStore();

    final container = ProviderContainer(
      overrides: [
        galleryRepositoryProvider.overrideWithValue(gallery),
        reviewStoreProvider.overrideWithValue(store),
        mlSignalProvider.overrideWithValue(FakeMlSignalProvider()),
        galleryIndexerProvider.overrideWithValue(
          createNoopIndexer(gallery: gallery, store: store),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(deckControllerProvider.notifier).initialize();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const DeckScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // First card metadata & initial HUD state.
    expect(find.textContaining('Dec 19, 2026'), findsOneWidget);
    expect(find.textContaining('4000x3000'), findsOneWidget);
    expect(find.textContaining('4.2 MB'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);

    // Tap Trash button -> card animates out, second card appears, badge updates to 1.
    await tester.tap(find.byKey(const ValueKey<String>('action-trash')));
    await tester.pumpAndSettle();

    expect(find.text('1'), findsOneWidget);
    expect(find.textContaining('4.2 MB staged'), findsOneWidget);
    expect(find.textContaining('Dec 18, 2026'), findsOneWidget);
    expect(find.textContaining('1920x1080'), findsOneWidget);

    // Tap Keep button -> deck clears and celebration state shows.
    await tester.tap(find.byKey(const ValueKey<String>('action-keep')));
    await tester.pumpAndSettle();

    expect(find.text('Deck Cleared!'), findsOneWidget);

    // Open Trash Tray via top HUD pill and rescue photo-1 back to deck.
    await tester.tap(find.byKey(const ValueKey<String>('trash-tray-pill')));
    await tester.pumpAndSettle();

    expect(find.text('Trash Tray'), findsOneWidget);
    expect(find.text('Move 1 Photo to Recycle Bin (4.2 MB)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('tray-item-photo-1')));
    await tester.pumpAndSettle();

    expect(find.text('Trash Tray is empty'), findsOneWidget);

    await tester.tap(find.text('Back to Deck'));
    await tester.pumpAndSettle();

    expect(find.text('0'), findsOneWidget);
    expect(find.textContaining('Dec 19, 2026'), findsOneWidget);
  });
}
