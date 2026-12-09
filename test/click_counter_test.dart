import 'package:fietsdutch/ride/click_counter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const window = Duration(milliseconds: 60);
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  test('single, double and triple presses', () async {
    final got = <int>[];
    final c = ClickCounter(got.add, window: window);

    c.press();
    await wait(120);
    expect(got, [1]);

    c.press();
    await wait(20);
    c.press();
    await wait(120);
    expect(got, [1, 2]);

    c.press();
    c.press();
    c.press(); // triple fires at once
    expect(got, [1, 2, 3]);
    await wait(120);
    expect(got, [1, 2, 3]);
  });

  test('presses further apart than the window count separately', () async {
    final got = <int>[];
    final c = ClickCounter(got.add, window: window);
    c.press();
    await wait(120);
    c.press();
    await wait(120);
    expect(got, [1, 1]);
  });
}
