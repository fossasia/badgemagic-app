import 'package:badgemagic/constants.dart';
import 'package:badgemagic/models/community_badge.dart';
import 'package:badgemagic/others/community_badge_converter.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/theme/app_radius.dart';
import 'package:badgemagic/view/widgets/badge_frames_preview.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';

class CommunityBadgeCard extends StatelessWidget {
  final CommunityBadge badge;
  final Future<BadgeFrames> frames;
  final bool isSaving;
  final bool isSaved;
  final VoidCallback onSave;
  final VoidCallback onRetry;

  const CommunityBadgeCard({
    super.key,
    required this.badge,
    required this.frames,
    required this.isSaving,
    required this.isSaved,
    required this.onSave,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: colorSurface,
      surfaceTintColor: colorTransparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.medium),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: FutureBuilder<BadgeFrames>(
          future: frames,
          builder: (context, snapshot) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(aspectRatio: 3.2, child: _buildPreview(snapshot)),
              const SizedBox(height: 8),
              _buildDetails(snapshot.data),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreview(AsyncSnapshot<BadgeFrames> snapshot) {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: Text(l10n.couldNotLoadDesign, textAlign: TextAlign.center),
        ),
      );
    }
    return BadgeFramesPreview(frames: snapshot.data!, speed: badge.speed);
  }

  Widget _buildDetails(BadgeFrames? loadedFrames) {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                badge.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              Text(
                l10n.designCredit(badge.author, badge.license),
                style: const TextStyle(color: colorTextMuted, fontSize: 12),
              ),
              if (loadedFrames != null)
                Text(
                  l10n.frameCount(loadedFrames.length),
                  style: const TextStyle(color: colorTextMuted, fontSize: 12),
                ),
            ],
          ),
        ),
        IconButton(
          tooltip: isSaved ? l10n.addedToSavedBadges : l10n.addToSavedBadges,
          color: colorPrimary,
          onPressed:
              loadedFrames == null || isSaving || isSaved ? null : onSave,
          icon: Icon(isSaved ? Icons.check : Icons.add),
        ),
      ],
    );
  }
}
