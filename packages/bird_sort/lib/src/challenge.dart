import 'engine.dart';
import 'models.dart';
import 'rng.dart';
import 'solver.dart';

enum Challenge { relaxed, hard, expert, master }

/// Zero-based. The first six habitats retain the introductory progression.
Challenge challengeFor(int index, {bool previousRhythm = false}) =>
    switch (index % 10) {
      8 when !previousRhythm => Challenge.relaxed,
      4 => Challenge.relaxed,
      2 || 6 || 8 => Challenge.expert,
      9 => Challenge.master,
      _ => Challenge.hard,
    };

enum StrategyTier {
  master(8, 5),
  grandmaster(9, 8),
  legendary(10, 12),
  maximum(null, 16);

  const StrategyTier(this.pointsPerSpecies, this.samples);
  final int? pointsPerSpecies;
  final int samples;
}

StrategyTier? strategyTierFor(int index) => switch (index) {
  < 1000 => null,
  < 2000 => StrategyTier.master,
  < 3500 => StrategyTier.grandmaster,
  < 5000 => StrategyTier.legendary,
  _ => StrategyTier.maximum,
};

int speciesFor(int index, {bool legacy = false}) =>
    _speciesFor(index, challengeFor(index, previousRhythm: legacy), legacy);

int _speciesFor(int index, Challenge challenge, bool legacy) {
  final normal = switch (index) {
    < 150 => 6,
    < 300 => 7,
    < 500 => 8,
    < 750 => 9,
    < 1000 => 10,
    _ => legacy ? 8 + hash32(index ~/ 10) % 3 : 10,
  };
  return switch (challenge) {
    Challenge.relaxed => normal < 8 ? normal - 1 : 6,
    Challenge.master when index >= 1000 => 10,
    _ => normal,
  };
}

/// Start with a solvable cycle, then walk through solvable permutations.
/// Swapping individual birds preserves the four copies of each species.
Level _board(List<int> birds, int seed) => Level(
  capacity: 4,
  removeBranchOnComplete: true,
  seed: seed,
  branches: [
    for (var i = 0; i < birds.length; i += 4)
      Branch(
        side: i % 8 == 0 ? Side.left : Side.right,
        birds: birds.sublist(i, i + 4),
      ),
    Branch(side: birds.length % 8 == 0 ? Side.left : Side.right, birds: []),
  ],
);

/// Count losing openings only when proved. Reward deceptive moves that
/// allow further play, and decisions along the solver's winning path.
int strategyScore(Level level, List<Move> path) {
  var state = GameState.initial(level);
  var score = path.length;
  for (final move in validMoves(state)) {
    final next = applyMove(state, move);
    if (next.isStuck) {
      score++;
      continue;
    }
    final result = solve(next, maxNodes: 120);
    if (!result.solvable && !result.budgetExceeded) score += 4;
  }
  for (final step in path) {
    final choices = validMoves(state).where((m) => !isTrivialMove(state, m));
    if (choices.length > 1) score += 2;
    state = stripHistory(applyMove(state, step));
  }
  return score;
}

Level challengeLevelFor(
  int index, {
  bool legacy = false,
  bool previousRhythm = false,
}) {
  final tier = legacy ? null : strategyTierFor(index);
  final challenge = challengeFor(
    index,
    previousRhythm: legacy || previousRhythm,
  );
  final count = _speciesFor(index, challenge, legacy);
  final seed = hash32(index);
  final rng = Rng(seed);
  // Legacy targets are part of saved layouts. Maximum difficulty and
  // finales select the strongest candidate without a target ceiling.
  final base = tier == null ? 7 : tier.pointsPerSpecies;
  final points = switch (challenge) {
    Challenge.hard => base,
    Challenge.expert when base != null => base + (tier == null ? 2 : 1),
    _ => null,
  };
  final samples = tier?.samples;
  final target = samples == null
      ? switch (challenge) {
          Challenge.relaxed => 1,
          Challenge.hard => 3,
          Challenge.expert => 5,
          Challenge.master => 10,
        }
      : switch (challenge) {
          Challenge.relaxed => 1,
          Challenge.hard => samples,
          Challenge.expert => samples + 3,
          Challenge.master => samples + 7,
        };
  final order = List.generate(count, (i) => i);
  rng.shuffle(order);
  var birds = [
    for (final i in order)
      for (var j = 0; j < 4; j++) (i + j) % count,
  ];
  var best = _board(birds, seed);
  int? high;
  // Mix before ranking so the original cycle is less recognizable.
  const warmup = 5;
  var accepted = 0;
  final attempts = tier == null ? 80 : 160;
  for (var i = 0; i < attempts && accepted < target + warmup; i++) {
    final next = birds.toList();
    final a = rng.nextInt(next.length);
    final b = rng.nextInt(next.length);
    if (next[a] == next[b]) continue;
    next[a] = birds[b];
    next[b] = birds[a];
    final level = _board(next, seed);
    if (level.branches.any((b) => isComplete(b, 4))) continue;
    final result = solveLevel(level, maxNodes: 500);
    if (!result.solvable || result.moves.length < count * 3) continue;
    birds = next;
    accepted++;
    if (accepted <= warmup) {
      best = level;
      continue;
    }
    final complexity = strategyScore(level, result.moves);
    // Keep room for a harder finale even when a regular puzzle has
    // unusually many traps. More demanding slots sample more candidates.
    final score = points == null
        ? complexity
        : -(complexity - points * count).abs();
    if (high == null || score > high) {
      high = score;
      best = level;
    }
  }
  return best;
}
