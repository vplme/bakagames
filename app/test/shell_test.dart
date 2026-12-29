import 'package:baka_games/games/bird_sort/bird_sort_game.dart';
import 'package:baka_games/games/match_three/match_three_game.dart';
import 'package:baka_games/main.dart';
import 'package:baka_games/shell/progress_store.dart';
import 'package:baka_games/shell/registry.dart';
import 'package:baka_games/shell/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_core/game_core.dart';
import 'package:match_three/levels.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'game_menu_helpers.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  BakaGamesApp buildApp() {
    final settings = AppSettings();
    settings.reducedMotion.value = true;
    final store = SharedPrefsProgressStore();
    return BakaGamesApp(
      registry: GameRegistry([birdSortEntry(store: store, settings: settings)]),
      store: store,
      settings: settings,
    );
  }

  testWidgets('home lists the registered game and a level can be opened', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // Home lists Bird Sort with a progress summary.
    expect(find.text('Baka Games'), findsOneWidget);
    expect(find.text('Pocket Aviary'), findsOneWidget);
    expect(find.text('Ready for your first level'), findsOneWidget);
    expect(find.text('My birds'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('game-card-bird_sort')));
    await tester.pumpAndSettle();
    expect(find.text('All games'), findsOneWidget);
    expect(find.text('Play level 1'), findsOneWidget);
    expect(find.text('Kiwi is getting closer!'), findsOneWidget);
    expect(find.text('3 levels to discover · 3/15 birds'), findsOneWidget);

    // Open level select: level 1 unlocked, level 3 locked.
    await tester.scrollUntilVisible(
      find.text('Level path'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Level path'));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);

    // Open level 1; the level generates in an isolate.
    await tester.tap(find.text('1'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Level 1 · Moves: 0'), findsOneWidget);
    expect(find.text('Kiwi is getting closer!'), findsNothing);
  });

  testWidgets('library supports another game and returning from its picker', (
    tester,
  ) async {
    final store = SharedPrefsProgressStore();
    final settings = AppSettings();
    await store.save('test_puzzle', GameProgress().withCompleted(0, 7));
    final second = GameEntry(
      definition: _TestGame(),
      buildPlayScreen: (_, _) => const SizedBox.shrink(),
      buildLevelSelect: (_) =>
          Scaffold(appBar: AppBar(title: const Text('Test puzzle levels'))),
    );
    await tester.pumpWidget(
      BakaGamesApp(
        registry: GameRegistry([
          birdSortEntry(store: store, settings: settings),
          second,
        ]),
        store: store,
        settings: settings,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pocket Aviary'), findsOneWidget);
    expect(find.text('Test Puzzle'), findsOneWidget);
    expect(find.text('1 levels completed · Level 2 next'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('game-card-test_puzzle')));
    await tester.pumpAndSettle();
    expect(find.text('Test puzzle levels'), findsOneWidget);
    expect(find.text('My birds'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Baka Games'), findsOneWidget);
  });

  testWidgets('compact library card opens aviary and returns to all games', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Pocket Aviary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pocket Aviary'));
    await tester.pumpAndSettle();
    expect(find.text('All games'), findsOneWidget);
    await tester.tap(find.text('All games'));
    await tester.pumpAndSettle();
    expect(find.text('All games'), findsNothing);
    expect(find.byKey(const ValueKey('game-card-bird_sort')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Pocket Sweets opens its campaign and preserves Aviary progress',
    (tester) async {
      final store = SharedPrefsProgressStore();
      final aviaryProgress = GameProgress().withCompleted(3, 8);
      await store.save('bird_sort', aviaryProgress);
      await store.save('match_three', GameProgress().withCompleted(4, 12));
      final settings = AppSettings();
      settings.reducedMotion.value = true;
      settings.soundOn.value = false;
      await tester.pumpWidget(
        BakaGamesApp(
          registry: GameRegistry([
            birdSortEntry(store: store, settings: settings),
            matchThreeEntry(store: store, settings: settings),
          ]),
          store: store,
          settings: settings,
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('game-card-match_three')),
      );
      await tester.tap(find.byKey(const ValueKey('game-card-match_three')));
      await tester.pumpAndSettle();
      expect(find.text('Play level 6'), findsOneWidget);
      await tester.tap(find.text('Play level 6'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('${sweetLevels[5].moveLimit} left · Moves: 0'),
        findsOneWidget,
      );
      await openGameMenu(tester);
      expect(find.text('LOVELY LINES'), findsOneWidget);
      await closeGameMenu(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Level path'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Level path'));
      await tester.pumpAndSettle();
      expect(find.text('6'), findsOneWidget);
      expect(await store.load('bird_sort'), aviaryProgress);
      expect((await store.load('match_three')).completedCount, 1);
    },
  );

  testWidgets('library restores most recently played order', (tester) async {
    final original = AppSettings();
    await original.recordPlay('test_puzzle');
    final settings = AppSettings();
    final store = SharedPrefsProgressStore();
    await tester.pumpWidget(
      BakaGamesApp(
        registry: GameRegistry([
          birdSortEntry(store: store, settings: settings),
          GameEntry(
            definition: _TestGame(),
            buildPlayScreen: (_, _) => const SizedBox(),
            buildLevelSelect: (_) =>
                Scaffold(appBar: AppBar(title: const Text('Picker'))),
          ),
        ]),
        store: store,
        settings: settings,
      ),
    );
    await tester.pumpAndSettle();
    final recent = find.byKey(const ValueKey('game-card-test_puzzle'));
    final aviary = find.byKey(const ValueKey('game-card-bird_sort'));
    expect(
      tester.getTopLeft(recent).dx,
      lessThan(tester.getTopLeft(aviary).dx),
    );
    await tester.tap(recent);
    await tester.pumpAndSettle();
    await settings.recordPlay('bird_sort');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(aviary).dx,
      lessThan(tester.getTopLeft(recent).dx),
    );
    final restored = AppSettings();
    await restored.loadRecency(['bird_sort', 'test_puzzle']);
    expect(
      restored.lastPlayed['bird_sort'],
      greaterThan(restored.lastPlayed['test_puzzle']!),
    );
  });

  testWidgets('settings screen toggles persist', (tester) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    expect(find.text('Sound'), findsOneWidget);
    await tester.tap(find.text('Haptics'));
    await tester.pumpAndSettle();

    // A fresh AppSettings sees the persisted value.
    final fresh = AppSettings();
    await tester.runAsync(fresh.load);
    expect(fresh.hapticsOn.value, isFalse);
    expect(fresh.soundOn.value, isTrue);
  });

  test('SharedPrefsProgressStore round-trips progress per game id', () async {
    final store = SharedPrefsProgressStore();
    expect((await store.load('bird_sort')).highestUnlocked, 0);
    final p = GameProgress(
      highestUnlocked: 3,
      results: {2: const LevelResult(completed: true, bestMoves: 9)},
    );
    await store.save('bird_sort', p);
    expect(await store.load('bird_sort'), p);
    // Other game ids are unaffected.
    expect((await store.load('other_game')).results, isEmpty);
  });
}

class _TestGame implements GameDefinition {
  @override
  String get id => 'test_puzzle';
  @override
  String get title => 'Test Puzzle';
  @override
  String get iconName => 'puzzle';
  @override
  int get levelCount => 10;
}
