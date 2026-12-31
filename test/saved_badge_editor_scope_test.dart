import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/speed_dial_provider.dart';
import 'package:badgemagic/view/widgets/saved_badge_editor_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('saved badge editing does not mutate the home draft',
      (tester) async {
    final homeImages = InlineImageProvider();
    final homeAnimation = AnimationBadgeProvider();
    final homeSpeed = SpeedDialProvider(homeAnimation);
    homeImages.getController().text = 'Home draft';
    homeSpeed.setDialValue(3);
    late InlineImageProvider editorImages;
    late SpeedDialProvider editorSpeed;
    await tester.pumpWidget(
      SavedBadgeEditorScope(
        library: homeImages,
        child: Builder(builder: (context) {
          editorImages = context.read<InlineImageProvider>();
          editorSpeed = context.read<SpeedDialProvider>();
          return const SizedBox();
        }),
      ),
    );
    editorImages.getController().text = 'Saved badge';
    editorSpeed.setDialValue(7);
    var notifications = 0;
    editorImages.addListener(() => notifications++);
    homeImages.imageCache[42] = null;
    homeImages.notify();
    expect(notifications, 1);
    expect(editorImages.getController().text, 'Saved badge');
    expect(homeImages.getController().text, 'Home draft');
    expect(homeSpeed.getOuterValue(), 3);
    expect(editorImages.imageCache.containsKey(42), isTrue);
    await tester.pumpWidget(const SizedBox());
    homeImages.notify();
    homeSpeed.dispose();
    homeAnimation.dispose();
    homeImages.dispose();
  });
}
