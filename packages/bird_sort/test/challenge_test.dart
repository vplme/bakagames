import 'package:bird_sort/bird_sort.dart';
import 'package:test/test.dart';

void main() {
  test('strategy targets increase at each displayed tier boundary', () {
    expect(strategyTierFor(999), isNull);
    for (final (start, end, tier) in [
      (1000, 1999, StrategyTier.master),
      (2000, 3499, StrategyTier.grandmaster),
      (3500, 4999, StrategyTier.legendary),
      (5000, 99999, StrategyTier.maximum),
    ]) {
      expect(strategyTierFor(start), tier);
      expect(strategyTierFor(end), tier);
      expect(speciesFor(start), 10);
      expect(speciesFor(start + 4), 6);
    }
    expect(challengeLevelFor(999), challengeLevelFor(999, legacy: true));
  });

  test('ten-level rhythm and tier boundaries use displayed level numbers', () {
    expect(
      List.generate(10, (i) => challengeFor(500 + i).name),
      'hard hard expert hard relaxed hard expert hard relaxed master'.split(
        ' ',
      ),
    );
    expect([60, 149, 150, 300, 500, 504, 750, 1009].map(speciesFor), [
      6,
      6,
      7,
      8,
      9,
      6,
      10,
      10,
    ]);
  });
  test('advanced deals are repeatable and solvable with one free branch', () {
    for (final index in [
      60,
      64,
      150,
      300,
      500,
      502,
      504,
      508,
      509,
      5008,
      750,
      759,
      1000,
      2000,
      3500,
      5000,
      12349,
    ]) {
      final level = challengeLevelFor(index);
      expect(level, challengeLevelFor(index));
      expect(level.colourCount, speciesFor(index));
      expect(level.branches.where((b) => b.isEmpty), hasLength(1));
      final result = solveLevel(level);
      expect(result.moves.length, greaterThanOrEqualTo(level.colourCount * 3));
      expect(
        result.moves.fold(GameState.initial(level), applyMove).isWon,
        isTrue,
      );
    }
  });
}
