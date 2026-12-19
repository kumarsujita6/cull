import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'data/models/review_status.dart';
import 'features/deck/deck_controller.dart';
import 'features/deck/deck_screen.dart';
import 'features/onboarding/permission_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
    DeviceOrientation.portraitUp,
  ]);
  SystemChrome.setSystemUIOverlayStyle(AppTheme.overlayStyle);

  runApp(
    const ProviderScope(
      child: CullApp(),
    ),
  );
}

class CullApp extends ConsumerStatefulWidget {
  const CullApp({super.key});

  @override
  ConsumerState<CullApp> createState() => _CullAppState();
}

class _CullAppState extends ConsumerState<CullApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future<void>.microtask(
      () => ref.read(deckControllerProvider.notifier).initialize(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(
        ref.read(deckControllerProvider.notifier).refreshPermissionOnResume(),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final permissionStatus = ref.watch(
      deckControllerProvider.select((state) => state.permissionStatus),
    );
    final isInitializing = ref.watch(
      deckControllerProvider.select((state) => state.isInitializing),
    );

    Widget home;
    if (permissionStatus.hasMediaAccess) {
      home = const DeckScreen();
    } else if (permissionStatus == GalleryPermissionStatus.unknown &&
        isInitializing) {
      home = const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      );
    } else {
      home = const PermissionScreen();
    }

    return MaterialApp(
      title: 'Cull',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.dark,
      home: home,
    );
  }
}
