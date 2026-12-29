import '../../shell/game_play_layout.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flame/game.dart';
import 'package:material_ui/material_ui.dart';
import 'package:game_core/game_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shell/registry.dart';
import '../shared/arcade_home.dart';
import '../../shell/settings.dart';
import '../../shell/settings_screen.dart';
import 'pusher_game.dart';
import 'pusher_model.dart';
import 'pusher_audio.dart';

class CoinPusherDefinition implements GameDefinition {
  @override
  String get id => 'coin_pusher';
  @override
  String get title => 'Pocket Pusher';
  @override
  String get iconName => 'coins';
  @override
  int get levelCount => 1;
}

GameEntry coinPusherEntry({required AppSettings settings}) => GameEntry(
  definition: CoinPusherDefinition(),
  category: 'Arcade',
  subtitle: 'A cosy little arcade. A shelf full of friends.',
  accentColor: teal,
  buildHomeScreen: (_) => _PusherHome(settings: settings),
  buildPlayScreen: (_, _) => PusherScreen(settings: settings),
  buildLevelSelect: (_) => PusherScreen(settings: settings),
  buildPreview: (_) => const _Preview(),
);

class _Preview extends StatelessWidget {
  const _Preview();
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/pusher/cosy-preview.webp',
    fit: BoxFit.cover,
    width: double.infinity,
    height: double.infinity,
    semanticLabel: 'A cosy wooden coin pusher filled with plush toy prizes',
  );
}

class PusherScreen extends StatefulWidget {
  final AppSettings settings;
  const PusherScreen({super.key, required this.settings});
  @override
  State<PusherScreen> createState() => _PusherScreenState();
}

class _PusherScreenState extends State<PusherScreen>
    with WidgetsBindingObserver {
  final _prefs = SharedPreferencesAsync();
  PusherGame? _game;
  late final PusherAudio _audio;
  Timer? _timer;
  Future<void> _writes = Future.value();
  String? _error;
  bool _paused = false, _leaving = false;
  int _backgroundPauses = 0;
  double _aim = 5;
  String _message = 'Choose a spot, then drop a coin.';
  static const _key = 'coin_pusher.session.v1';

  final _playLayoutKey = GlobalKey<GamePlayLayoutState>();

  @override
  void initState() {
    super.initState();
    widget.settings.recordPlay('coin_pusher');
    _audio = PusherAudio(widget.settings);
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    try {
      final raw = await _prefs.getString(_key);
      if (!mounted) return;
      final model = PusherModel(
        saved: raw == null ? null : jsonDecode(raw) as Map<String, dynamic>,
      );
      model.introducePrizes();
      setState(() {
        _error = null;
        _game = PusherGame(
          model,
          _tick,
          () =>
              widget.settings.reducedMotion.value ||
              (mounted && MediaQuery.disableAnimationsOf(context)),
          onSounds: _audio.update,
        );
      });
      if (_paused) _game!.pauseEngine();
      _timer = Timer.periodic(const Duration(seconds: 2), (_) {
        if (!_paused) _save();
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not load your machine. Retry to keep your saved game.',
        );
      }
    }
  }

  String _boostPresentation = '';

  void _tick(int earned) {
    if (!mounted) return;
    final model = _game!.model;
    final presentation =
        '${model.boostCharge}:${model.boostLabel}:${model.lastPerk}:${model.rainbowRemaining.ceil()}';
    if (presentation != _boostPresentation) {
      _boostPresentation = presentation;
      setState(() {});
    }
    if (earned > 0 || _game!.model.justRewards.isNotEmpty) {
      widget.settings.hapticTap();
      setState(
        () => _message = _game!.model.justRewards.isNotEmpty
            ? _game!.model.justRewards.join(' · ')
            : _game!.model.justUnlocked.isNotEmpty
            ? '${_game!.model.justUnlocked.join(' & ')} unlocked! New toys can now appear.'
            : _game!.model.justCollected.isEmpty
            ? '+$earned coins in the tray!'
            : '${_game!.model.justCollected.join(' & ')} collected!',
      );
      _save();
    }
  }

  Future<void> _save() {
    if (_game == null) return Future.value();
    final snapshot = jsonEncode(_game!.model.toJson());
    _writes = _writes.then((_) async {
      try {
        await _prefs.setString(_key, snapshot);
        if (mounted && _error != null) setState(() => _error = null);
      } catch (_) {
        if (mounted) {
          setState(
            () => _error = 'Save failed. Keep this screen open and retry.',
          );
        }
      }
    });
    return _writes;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _audio.stop();
      _backgroundPauses++;
      _game?.pauseEngine();
      if (mounted) setState(() => _paused = true);
      _save();
    }
  }

  Future<void> _exit() async {
    _audio.stop();
    _game?.pauseEngine();
    setState(() => _paused = true);
    await _save();
    if (!mounted || (_game != null && _error != null)) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _resetBoard() async {
    final game = _game;
    if (game == null) return;
    final wasPaused = _paused;
    _audio.stop();
    game.pauseEngine();
    setState(() => _paused = true);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset this machine?'),
        content: const Text(
          'Replace the current board with fresh coins, new toys and 40 coins to spend. Your collected toys and lifetime total are kept. The bonus and boost meters and active perks will reset.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirmPusherReset'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset board'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed == true) {
      game.model.resetBoard();
      setState(() => _message = 'Fresh coins, new friends. Ready to play!');
      await _save();
      if (!mounted) return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!wasPaused &&
        _error == null &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed)) {
      setState(() => _paused = false);
      game.resumeEngine();
    }
  }

  void _drop() {
    if (_paused || _game == null) return;
    final ok = _game!.model.drop(_aim);
    setState(
      () => _message = ok
          ? 'Watch the next push…'
          : (_game!.model.dropBlockedReason ?? 'Try another spot.'),
    );
    if (ok) {
      widget.settings.hapticTap();
      _save();
    }
  }

  Future<void> _openCollection() async {
    _audio.stop();
    final game = _game;
    if (game == null) return;
    final wasPaused = _paused;
    final backgroundPauses = _backgroundPauses;
    game.pauseEngine();
    setState(() => _paused = true);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFFFFF6DF),
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .72,
        minChildSize: .4,
        maxChildSize: .92,
        builder: (context, scroll) => Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: 'Close collection',
                onPressed: () => Navigator.pop(sheetContext),
                icon: const Icon(Icons.close),
              ),
            ),
            Expanded(
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [_collectionShelf(_collectionSnapshot(game.model))],
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (!wasPaused && _backgroundPauses == backgroundPauses && _error == null) {
      setState(() => _paused = false);
      game.resumeEngine();
    }
  }

  @override
  void dispose() {
    _audio.dispose();
    _game?.disposeResources();
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = _game;
    return PopScope(
      canPop: _leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !(_playLayoutKey.currentState?.closeMenu() ?? false)) {
          _exit();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFFFF6DF),
        body: SafeArea(
          child: game == null
              ? Center(
                  child: _error == null
                      ? const CircularProgressIndicator()
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!),
                            TextButton(
                              onPressed: _load,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                )
              : GamePlayLayout(
                  key: _playLayoutKey,
                  title: 'Pocket Pusher',
                  status:
                      '${game.model.balance} coins · ${game.model.collected} collected',
                  color: const Color(0xFFFFF6DF),
                  foregroundColor: teal,
                  actions: [
                    IconButton(
                      key: const Key('pusherDrop'),
                      tooltip: game.model.balance == 0
                          ? 'Refill 40 coins · Free'
                          : 'Drop coin · 1',
                      onPressed: game.model.balance == 0
                          ? () {
                              setState(() {
                                game.model.refill();
                              });
                              _save();
                            }
                          : _paused
                          ? null
                          : _drop,
                      icon: const Icon(Icons.monetization_on),
                    ),
                  ],
                  paused: _paused,
                  onTogglePause: () {
                    setState(() => _paused = !_paused);
                    if (_paused) {
                      _audio.stop();
                      game.pauseEngine();
                      _save();
                    } else {
                      game.resumeEngine();
                    }
                  },
                  onBack: _exit,
                  onMenuOpened: () {
                    _audio.stop();
                    game.pauseEngine();
                    setState(() => _paused = true);
                    _save();
                  },
                  overlay: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${game.model.boostLabel}${_paused ? ' · Paused' : ''}',
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        width: 180,
                        child: LinearProgressIndicator(
                          key: const Key('pusherBoost'),
                          value: game.model.boostProgress,
                          color: game.model.turboRemaining > 0
                              ? Colors.orange
                              : teal,
                          semanticsLabel:
                              'Boost charge: ${game.model.boostCharge} of ${PusherModel.boostTarget}',
                        ),
                      ),
                      if (game.model.rainbowRemaining > 0)
                        Text(
                          'Rainbow ×2 · ${game.model.rainbowRemaining.ceil()}s',
                          key: const Key('pusherRainbow'),
                          style: const TextStyle(
                            color: Colors.deepPurple,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      if (game.model.lastPerk != null)
                        Text(
                          game.model.lastPerk == 'Mega coin'
                              ? 'Mega coin · worth 25'
                              : game.model.lastPerk!,
                        ),
                    ],
                  ),
                  menu: Column(
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          tooltip: 'Settings',
                          icon: const Icon(Icons.settings),
                          onPressed: () async {
                            _audio.stop();
                            game.pauseEngine();
                            setState(() => _paused = true);
                            await _save();
                            if (!context.mounted) return;
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    SettingsScreen(settings: widget.settings),
                              ),
                            );
                          },
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              '${game.model.balance} coins',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: teal,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Reset board',
                            icon: const Icon(Icons.restart_alt),
                            onPressed: _resetBoard,
                          ),
                        ],
                      ),
                      Text(
                        '${game.model.collected} collected · ${game.model.bonusRemaining} to +10 bonus',
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: game.model.bonus / 20,
                        color: teal,
                        backgroundColor: const Color(0xFFE6D8B4),
                      ),
                      const SizedBox(height: 12),
                      const SizedBox(height: 8),
                      Text(
                        _paused ? 'Machine paused' : _message,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),

                      const SizedBox(height: 8),
                      ExpansionTile(
                        title: const Text('Guide & collection'),
                        children: [
                          const Text(
                            'Tap the machine to choose where to drop. The button repeats your last position.\nStack up to 3 coins. Front pays; sides lose. Blue coins pay 5. Rare rainbow coins double all tray earnings for 60 seconds; another refreshes the timer. Very rare heart coins fill the boost bar for an instant perk. Collect special coins at the front to activate them.\nCollect 5 coins within 1 second for a large coin (10); collect 10 for a gold bar (25). Push rewards into the tray to cash in.\nBoost: fallen coins add 1 charge, animals add 4, including sides. At ${PusherModel.boostTarget}, get a random perk: a 40-coin shower, 10 seconds of turbo pushing, or a mega coin worth 25.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              key: const Key('pusherCollection'),
                              onPressed: _openCollection,
                              icon: const Icon(Icons.toys_outlined),
                              label: const Text('Cuddly collection'),
                            ),
                          ),
                        ],
                      ),
                      if (_error != null) ...[
                        Text(
                          _error!,
                          style: const TextStyle(color: Colors.red),
                        ),
                        TextButton(
                          onPressed: _save,
                          child: const Text('Retry save'),
                        ),
                      ],
                    ],
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(
                          top:
                              24 +
                              MediaQuery.textScalerOf(context).scale(16) *
                                  (2 +
                                      (game.model.lastPerk != null ? 1 : 0) +
                                      (game.model.rainbowRemaining > 0
                                          ? 1
                                          : 0)),
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            // Portrait uses the available height; landscape
                            // keeps the cabinet from becoming short and wide.
                            final width = constraints.maxWidth
                                .clamp(0.0, constraints.maxHeight * 12 / 12.6)
                                .toDouble();
                            return Center(
                              child: SizedBox(
                                width: width,
                                height: constraints.maxHeight,
                                child: GestureDetector(
                                  onTapDown: _paused
                                      ? null
                                      : (details) {
                                          _aim = aimFromBoard(
                                            details.localPosition.dx,
                                            width,
                                            game.model.pusherY + 1,
                                          );
                                          _drop();
                                        },
                                  child: GameWidget(game: game),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      if (game.model.balance == 0)
                        Positioned(
                          bottom: 16,
                          left: 24,
                          right: 24,
                          child: FilledButton(
                            onPressed: () {
                              setState(() {
                                game.model.refill();
                              });
                              _save();
                            },
                            child: const Text('Refill 40 coins · Free'),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

typedef _Collection = ({
  int collected,
  int? nextPrizeIndex,
  Map<String, int> collection,
});

_Collection _collectionSnapshot(PusherModel model) => (
  collected: model.collected,
  nextPrizeIndex: model.nextPrizeIndex,
  collection: Map.unmodifiable(model.collection),
);

Widget _collectionShelf(_Collection model) => Container(
  margin: const EdgeInsets.symmetric(vertical: 10),
  padding: const EdgeInsets.all(12),
  decoration: BoxDecoration(
    color: const Color(0xFFFFECD5),
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: const Color(0xFFE8C5A1)),
  ),
  child: Column(
    children: [
      const Text(
        'Your cuddly collection',
        style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF684A38)),
      ),
      const SizedBox(height: 8),
      Text(
        model.nextPrizeIndex == null
            ? 'All 8 milestones reached · All 11 toys unlocked!'
            : '${model.collected} / ${prizeUnlockCoins[model.nextPrizeIndex!]} coins'
                  ' · Next: ${prizeNames[model.nextPrizeIndex!]}',
        key: const Key('pusherUnlockProgress'),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 8),
      LinearProgressIndicator(
        value: model.nextPrizeIndex == null ? 1 : (model.collected % 250) / 250,
        color: teal,
        backgroundColor: const Color(0xFFE6D8B4),
        semanticsLabel: 'Progress to the next toy unlock',
      ),
      const SizedBox(height: 12),
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth < 330 ? 2 : 3;
          final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < prizeIds.length; i++)
                SizedBox(
                  width: width,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF7E9),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        Opacity(
                          opacity: model.collected >= prizeUnlockCoins[i]
                              ? 1
                              : .4,
                          child: Image.asset(
                            'assets/pusher/${prizeIds[i]}.webp',
                            height: 64,
                            semanticLabel: prizeNames[i],
                          ),
                        ),
                        Text(
                          prizeNames[i],
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12),
                        ),
                        if (model.collected < prizeUnlockCoins[i]) ...[
                          const Icon(Icons.lock_outline, size: 16, color: teal),
                          Text(
                            '${prizeUnlockCoins[i]} coins',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ] else
                          Text(
                            '×${model.collection[prizeIds[i]] ?? 0}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 8),
      const Text(
        'Unlock a new friend every 250 lifetime coins, up to 2,000. Unlocked toys can appear in the machine; push them into the front tray to keep them.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12),
      ),
    ],
  ),
);

class _PusherHome extends StatefulWidget {
  final AppSettings settings;
  const _PusherHome({required this.settings});
  @override
  State<_PusherHome> createState() => _PusherHomeState();
}

class _PusherHomeState extends State<_PusherHome> {
  late Future<_Collection> _future = _load();
  Future<_Collection> _load() async {
    final raw = await SharedPreferencesAsync().getString(
      'coin_pusher.session.v1',
    );
    final model = PusherModel(
      saved: raw == null ? null : jsonDecode(raw) as Map<String, dynamic>,
    );
    try {
      return _collectionSnapshot(model);
    } finally {
      model.dispose();
    }
  }

  void _reload() {
    if (mounted) setState(() => _future = _load());
  }

  Widget _toy(int index) => Image.asset(
    'assets/pusher/${prizeIds[index]}.webp',
    fit: BoxFit.contain,
    semanticLabel: prizeNames[index],
  );
  @override
  Widget build(BuildContext context) => FutureBuilder<_Collection>(
    future: _future,
    builder: (context, snapshot) {
      if (!snapshot.hasData) {
        return Scaffold(
          body: Center(
            child: snapshot.hasError
                ? TextButton(
                    onPressed: _reload,
                    child: const Text('Retry loading your toys'),
                  )
                : const CircularProgressIndicator(),
          ),
        );
      }
      final model = snapshot.data!;
      final next = model.nextPrizeIndex;
      return ArcadeHome(
        title: 'Pocket Pusher',
        subtitle: 'Little treasures. Cuddly companions.\nA whole shelf of friends to bring together.',
        action: 'Play the arcade',
        summary:
            '${model.collected} coins collected · every push a little closer',
        accent: teal,
        background: const Color(0xFFFFF6DF),
        settings: widget.settings,
        preview: ArcadeCharacters(
          shelf: const Color(0xFFC39972),
          characters: [_toy(0), _toy(1), _toy(2)],
        ),
        progressArt: _toy(next ?? 10),
        progressTitle: next == null
            ? 'Every friend, together.'
            : '${prizeNames[next]} is getting closer!',
        progressDetail: next == null
            ? 'All 11 toys unlocked'
            : '${prizeUnlockCoins[next] - model.collected} coins to discover · $next/11 toys',
        progress: next == null ? 1 : (model.collected % 250) / 250,
        firstLabel: 'How to play',
        firstIcon: Icons.explore_outlined,
        secondLabel: 'My toys',
        secondIcon: Icons.favorite_border_rounded,
        footer: 'PUSH • COLLECT • UNWIND',
        onReturn: _reload,
        play: (_) => PusherScreen(settings: widget.settings),
        firstDestination: (_) => Scaffold(
          appBar: AppBar(title: const Text('How to play')),
          body: const SingleChildScrollView(
            padding: EdgeInsets.all(28),
            child: Text(
              'Tap the machine to choose where to drop. The drop button repeats your last position.\n\n'
              'Stack up to 3 coins. Front pays; sides lose. Blue coins pay 5. Rare rainbow coins double all tray earnings for 60 seconds; another refreshes the timer. Very rare heart coins fill the boost bar for an instant perk. Collect special coins at the front to activate them.\n\n'
              'Collect 5 coins within 1 second for a large coin (10); collect 10 for a gold bar (25). Push rewards into the tray to cash in.\nBoost: fallen coins add 1 charge, animals add 4, including sides. At ${PusherModel.boostTarget}, get a random perk: a 40-coin shower, 10 seconds of turbo pushing, or a mega coin worth 25.\n\n'
              'Unlock new toys every 250 lifetime coins. Push them into the front tray to keep them. Refills are always free.',
              style: TextStyle(fontSize: 16, height: 1.6),
            ),
          ),
        ),
        secondDestination: (_) => Scaffold(
          backgroundColor: const Color(0xFFFFF6DF),
          appBar: AppBar(title: const Text('My toys')),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: _collectionShelf(model),
            ),
          ),
        ),
      );
    },
  );
}
