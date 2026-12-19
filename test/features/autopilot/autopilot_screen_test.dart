import 'package:cull/core/theme/app_theme.dart';
import 'package:cull/data/models/media_item.dart';
import 'package:cull/features/deck/deck_controller.dart';
import 'package:cull/features/deck/deck_screen.dart';
import 'package:cull/intelligence/models/analysis_result.dart';
import 'package:cull/intelligence/models/cull_badge.dart';
import 'package:cull/intelligence/models/tier2_signals.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fakes.dart';

void main() {
  testWidgets('Auto-Pilot pre-checks safe junk, rescues & trains learner, selects Smart Suggestions, and batch-trashes safely', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const mb = 1024 * 1024;
    const album = MediaAlbum(
      id: 'all',
      name: 'All Photos',
      assetCount: 4,
      isAll: true,
    );
    final items = <MediaItem>[
      MediaItem(
        id: 'safe-1',
        sizeBytes: 4 * mb,
        width: 4000,
        height: 3000,
        createdAt: DateTime(2026, 12, 18),
        albumId: 'all',
        albumName: 'Camera',
      ),
      MediaItem(
        id: 'safe-2',
        sizeBytes: 6 * mb,
        width: 4000,
        height: 3000,
        createdAt: DateTime(2026, 12, 17),
        albumId: 'all',
        albumName: 'Camera',
      ),
      MediaItem(
        id: 'smart-meme',
        sizeBytes: 2 * mb,
        width: 1080,
        height: 1080,
        createdAt: DateTime(2026, 12, 16),
        albumId: 'all',
        albumName: 'WhatsApp Images',
      ),
      MediaItem(
        id: 'doc-safe',
        sizeBytes: 3 * mb,
        width: 1080,
        height: 2241,
        createdAt: DateTime(2026, 12, 15),
        albumId: 'all',
        albumName: 'Screenshots',
      ),
    ];

    final gallery = FakeGalleryRepository(
      albums: const <MediaAlbum>[album],
      mediaByAlbum: <String, List<MediaItem>>{'all': items},
    );
    final store = FakeReviewStore();
    await store.upsertAnalysisBatch(<AnalysisResult>[
      AnalysisResult(
        mediaId: 'safe-1',
        modifiedAt: items[0].modifiedAtMs,
        dHash: 0x0000000000000000,
        laplacianVar: 10,
        meanLuma: 5,
        stdLuma: 4,
        cullScore: 95,
        primaryBadge: CullBadge.darkPocketShot,
        tierCompleted: 2,
        analyzedAt: items[0].modifiedAtMs,
        sceneLabels: const <String>['indoor'],
        aiZone: AiZone.safeClean,
      ),
      AnalysisResult(
        mediaId: 'safe-2',
        modifiedAt: items[1].modifiedAtMs,
        dHash: 0x00000000FFFFFFFF,
        laplacianVar: 15,
        meanLuma: 10,
        stdLuma: 5,
        cullScore: 92,
        primaryBadge: CullBadge.darkPocketShot,
        tierCompleted: 2,
        analyzedAt: items[1].modifiedAtMs,
        aiZone: AiZone.safeClean,
      ),
      AnalysisResult(
        mediaId: 'smart-meme',
        modifiedAt: items[2].modifiedAtMs,
        dHash: 0x0000FFFF0000FFFF,
        laplacianVar: 150,
        meanLuma: 128,
        stdLuma: 45,
        cullScore: 82,
        primaryBadge: CullBadge.memeOrForward,
        tierCompleted: 2,
        analyzedAt: items[2].modifiedAtMs,
        memeScore: 0.9,
        sceneLabels: const <String>['poster'],
        aiZone: AiZone.smartSuggest,
      ),
      AnalysisResult(
        mediaId: 'doc-safe',
        modifiedAt: items[3].modifiedAtMs,
        dHash: 0x00FF00FF00FF00FF,
        laplacianVar: 200,
        meanLuma: 220,
        stdLuma: 55,
        cullScore: 15,
        primaryBadge: CullBadge.possibleDocument,
        tierCompleted: 2,
        analyzedAt: items[3].modifiedAtMs,
        ocrCategory: OcrCategory.document,
        aiZone: AiZone.protected,
      ),
    ]);

    final container = ProviderContainer(
      overrides: [
        galleryRepositoryProvider.overrideWithValue(gallery),
        reviewStoreProvider.overrideWithValue(store),
        mlSignalProvider.overrideWithValue(FakeMlSignalProvider()),
        embeddingProvider.overrideWithValue(FakeEmbeddingProvider()),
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

    // Switch to Auto-Pilot (1st tab in top switcher).
    await tester.tap(find.byKey(const ValueKey<String>('mode-autoPilot')));
    await tester.pumpAndSettle();

    // Safe Auto-Clean (safe-1 4MB + safe-2 6MB = 10MB) starts pre-checked.
    expect(find.textContaining('Confirm & Recycle 2 Photos (10.0 MB)'), findsOneWidget);
    final protectedBarFinder = find.byKey(
      const ValueKey<String>('autopilot-protected-bar'),
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(protectedBarFinder, findsOneWidget);
    expect(find.textContaining('1 Photo Locked Safe'), findsOneWidget);

    // Scroll back up to tap safe-1 to rescue it -> updates CTA bytes & records rescue in AdaptiveLearner.
    await tester.drag(find.byType(ListView).first, const Offset(0, 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('autopilot-item-safe-1')));
    await tester.pumpAndSettle();
    await container.read(deckControllerProvider.notifier).flushPendingWrites();

    expect(find.textContaining('Confirm & Recycle 1 Photo (6.0 MB)'), findsOneWidget);
    expect(find.text('Rescued · AI learned'), findsOneWidget);
    expect(store.preferenceWeights['label:indoor']?.weight, closeTo(-3.0, 0.001));
    expect(store.preferenceWeights['label:indoor']?.rescues, 1);
    expect(store.preferenceWeights['badge:darkPocketShot']?.weight, closeTo(-3.0, 0.001));

    // Scroll down so Smart Suggestions memes bucket is built, then tap Select All.
    final selectAllFinder = find.byKey(
      const ValueKey<String>('autopilot-bucket-toggle-memes_forwards'),
    );
    await tester.scrollUntilVisible(
      selectAllFinder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(selectAllFinder);
    await tester.pumpAndSettle();
    expect(find.textContaining('Confirm & Recycle 2 Photos (8.0 MB)'), findsOneWidget);

    // Test cancel path: items remain safely in Trash Tray.
    gallery.onMoveToTrash = (_) async => const <String>[];
    await tester.tap(find.byKey(const ValueKey<String>('autopilot-confirm-recycle')));
    await tester.pumpAndSettle();
    expect(gallery.moveToTrashCallCount, 1);
    expect(container.read(deckControllerProvider).stagedCount, 2);

    // Open Trash Tray & confirm -> single batch trash succeeds (let SnackBar dismiss first).
    gallery.onMoveToTrash = (batch) async => batch.map((e) => e.id).toList();
    await tester.tap(find.byKey(const ValueKey<String>('trash-tray-pill')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Move 2 Photos to Recycle Bin'));
    await tester.pumpAndSettle();
    expect(gallery.moveToTrashCallCount, 2);
    expect(find.text('Round Complete'), findsOneWidget);
  });
}
