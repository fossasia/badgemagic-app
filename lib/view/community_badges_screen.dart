import 'package:badgemagic/constants.dart';
import 'package:badgemagic/models/community_badge.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/others/toast_utils.dart';
import 'package:badgemagic/providers/community_badge_provider.dart';
import 'package:badgemagic/view/widgets/common_scaffold_widget.dart';
import 'package:badgemagic/view/widgets/community_badge_card.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class CommunityBadgesScreen extends StatelessWidget {
  static const double _maxCardWidth = 420;

  final CommunityBadgeProvider Function()? createProvider;

  const CommunityBadgesScreen({super.key, this.createProvider});

  Future<void> _save(
      CommunityBadgeProvider provider, CommunityBadge badge) async {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    if (await provider.save(badge)) {
      ToastUtils().showToast(l10n.addedToSavedBadges);
    } else {
      ToastUtils().showToast(l10n.couldNotAddDesign);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    return ChangeNotifierProvider<CommunityBadgeProvider>(
      create: (_) =>
          (createProvider?.call() ?? CommunityBadgeProvider())..load(),
      child: CommonScaffold(
        key: const Key(communityBadgesScreen),
        index: 11,
        title: l10n.communityBadges,
        body: Consumer<CommunityBadgeProvider>(
          builder: (context, provider, _) {
            if (provider.isLoading && provider.badges.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (provider.badges.isEmpty) {
              return Center(
                child: TextButton.icon(
                  onPressed: provider.load,
                  icon: const Icon(Icons.refresh),
                  label: Text(l10n.couldNotLoadDesign),
                ),
              );
            }
            return RefreshIndicator(
              onRefresh: provider.load,
              child: LayoutBuilder(
                builder: (context, constraints) =>
                    _buildGrid(provider, constraints.maxWidth),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Rows instead of a grid view, because the card height depends on the name
  /// and on the text size of the system.
  Widget _buildGrid(CommunityBadgeProvider provider, double width) {
    final columns = (width / _maxCardWidth).ceil();
    final badges = provider.badges;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(8),
      itemCount: (badges.length / columns).ceil(),
      itemBuilder: (context, row) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = row * columns; i < (row + 1) * columns; i++)
            Expanded(
              child: i < badges.length
                  ? _buildCard(provider, badges[i])
                  : const SizedBox.shrink(),
            ),
        ],
      ),
    );
  }

  Widget _buildCard(CommunityBadgeProvider provider, CommunityBadge badge) {
    return CommunityBadgeCard(
      key: ValueKey(badge.id),
      badge: badge,
      frames: provider.framesOf(badge),
      isSaving: provider.isSaving(badge),
      isSaved: provider.isSaved(badge),
      onSave: () => _save(provider, badge),
      onRetry: () => provider.retry(badge),
    );
  }
}
