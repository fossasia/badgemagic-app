import 'dart:typed_data';

import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/speed_dial_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

/// Keeps edits to a saved badge separate from the home screen's draft.
class SavedBadgeEditorScope extends StatelessWidget {
  final Map<Object, Uint8List?> imageCache;
  final List<String> vectors;
  final Widget child;

  const SavedBadgeEditorScope({
    super.key,
    required this.imageCache,
    required this.vectors,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => InlineImageProvider()
            ..imageCache = Map.of(imageCache)
            ..vectors = List.of(vectors)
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
