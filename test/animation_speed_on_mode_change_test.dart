import 'package:badgemagic/badge_animation/ani_left.dart';
import 'package:badgemagic/badge_animation/ani_pacman.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:flutter_test/flutter_test.dart';

Future<int> framesIn(
    WidgetTester tester, AnimationBadgeProvider provider, int ms) async {
  var frames = 0;
  void listener() => frames++;
  provider.addListener(listener);
  await tester.pump(Duration(milliseconds: ms));
  provider.removeListener(listener);
  return frames;
}

void main() {
  testWidgets('picking Pacman after setting the speed uses the Pacman timing',
      (tester) async {
    final provider = AnimationBadgeProvider();
    addTearDown(provider.dispose);

    provider.calculateDuration(1);
    provider.setAnimationMode(PacmanClassicAnimation());

    // Speed 1 of the special animations is one frame every 400 ms.
    expect(await framesIn(tester, provider, 399), 0);
    expect(await framesIn(tester, provider, 1), 1);
  });

  testWidgets('going back to a text mode uses the text timing again',
      (tester) async {
    final provider = AnimationBadgeProvider();
    addTearDown(provider.dispose);

    provider.setAnimationMode(PacmanClassicAnimation());
    provider.calculateDuration(1);
    provider.setAnimationMode(LeftAnimation());

    // Speed 1 of the text modes is one frame every 200 ms.
    expect(await framesIn(tester, provider, 199), 0);
    expect(await framesIn(tester, provider, 1), 1);
  });
}
