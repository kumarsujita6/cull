import 'package:cull/core/theme/app_theme.dart';
import 'package:cull/data/models/media_item.dart';
import 'package:cull/features/deck/deck_controller.dart';
import 'package:cull/features/deck/deck_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fakes.dart';

void main() {
  testWidgets('renders Light Table, switches to Pop Grid, handles actions, and updates Trash Tray badge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const album = MediaAlbum(
      id: 'all',
      name: 'Recent',
      assetCount: 4,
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
      MediaItem(
        id: 'photo-3',
        sizeBytes: (3.0 * 1024 * 1024).round(),
        width: 3000,
        height: 3000,
        createdAt: DateTime(2026, 12, 17),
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

    // Light Table viewport + Filmstrip + mode switcher pills.
    expect(find.text('Light Table'), findsOneWidget);
    expect(find.text('Pop Grid'), findsOneWidget);
    expect(find.text('Showdown'), findsOneWidget);
    expect(find.text('Boss Fight'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('filmstrip-scrubber')), findsOneWidget);
    expect(find.textContaining('Dec 19, 2026'), findsOneWidget);
    expect(find.textContaining('4000x3000'), findsOneWidget);
    expect(find.textContaining('4.2 MB'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('trash-tray-badge')), findsOneWidget);

    // Tap Incinerate -> photo-1 staged into Trash Tray, photo-2 appears.
    await tester.tap(find.byKey(const ValueKey<String>('action-trash')));
    await tester.pumpAndSettle();

    expect(find.textContaining('4.2 MB staged'), findsOneWidget);
    expect(find.textContaining('Dec 18, 2026'), findsOneWidget);

    // Switch to Pop Grid -> shows remaining 2 photos, pop photo-2, commit.
    await tester.tap(find.byKey(const ValueKey<String>('mode-popGrid')));
    await tester.pumpAndSettle();

    expect(find.text('Vault All 2 & Next'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('pop-tile-photo-2')));
    await tester.pumpAndSettle();
    expect(find.text('Incinerate 1 & Vault Rest'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('pop-grid-commit')));
    await tester.pumpAndSettle();
    expect(find.text('Deck Cleared!'), findsOneWidget);

    // Open Trash Tray and rescue photo-1.
    await tester.tap(find.byKey(const ValueKey<String>('trash-tray-pill')));
    await tester.pumpAndSettle();
    expect(find.text('Trash Tray'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('tray-item-photo-1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('mode-lightTable')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dec 19, 2026'), findsOneWidget);
  });
}
