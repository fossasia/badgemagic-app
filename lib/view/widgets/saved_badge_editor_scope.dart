import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/speed_dial_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

/// Keeps edits to a saved badge separate from the home screen's draft.
class SavedBadgeEditorScope extends StatelessWidget {
  final InlineImageProvider library;
  final Widget child;

  const SavedBadgeEditorScope({
    super.key,
    required this.library,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => InlineImageProvider.forEditor(library)
            ..isCacheInitialized = true,
        ),
        ChangeNotifierProvider(create: (_) => AnimationBadgeProvider()),
        ChangeNotifierProvider(
          create: (context) =>
              SpeedDialProvider(context.read<AnimationBadgeProvider>()),
        ),
      ],
      child: child,
    );
  }
}
