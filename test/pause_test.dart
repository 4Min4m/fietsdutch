import 'package:fietsdutch/ride/steps.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Duration ms(int v) => Duration(milliseconds: v);

  test('short clips get the 2 s minimum', () {
    expect(computePause(ms(500)), ms(2000)); // 1.7 s → 2 s
    expect(computePause(Duration.zero), ms(2000));
  });

  test('pause is 1.4 × nl + 1 s in the middle range', () {
    expect(computePause(ms(2000)), ms(3800));
    expect(computePause(ms(3000)), ms(5200));
  });

  test('long clips are capped at 8 s', () {
    expect(computePause(ms(6000)), ms(8000)); // 9.4 s → 8 s
  });

  test('multiplier scales the clamped pause', () {
    expect(computePause(ms(2000), multiplier: 1.5), ms(5700));
    expect(computePause(ms(6000), multiplier: 0.5), ms(4000));
    expect(computePause(ms(500), multiplier: 2), ms(4000));
  });
}
