import 'package:badgemagic/view/widgets/save_badge_card.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:badgemagic/providers/badge_slot_provider.dart';

class BadgeListView extends StatelessWidget {
  final List<MapEntry<String, Map<String, dynamic>>> badges;
  final bool isTransferEnabled;
  final Future<void> Function(MapEntry<String, Map<String, dynamic>>)
      refreshBadgesCallback;
  final void Function()? onSelectionChanged;

  const BadgeListView({
    super.key,
    required this.isTransferEnabled,
    required this.badges,
    required this.refreshBadgesCallback,
    this.onSelectionChanged,
  });

  @override
  Widget build(BuildContext context) {
    final savedBadges = badges
        .where((entry) => entry.key != 'badge_original_texts.json')
        .toList();
    return Consumer<BadgeSlotProvider>(
      builder: (context, slotProvider, _) => Padding(
        padding: EdgeInsets.only(bottom: isTransferEnabled ? 75.0 : 0),
        child: ListView.builder(
          itemCount: savedBadges.length,
          itemBuilder: (context, index) {
            final badgeKey = savedBadges[index].key;
            final isSelected = slotProvider.isSelected(badgeKey);
            return SaveBadgeCard(
              badgeData: savedBadges[index],
              refreshBadgesCallback: refreshBadgesCallback,
              isSelected: isSelected,
              onLongPress: () {
                if (slotProvider.canSelectMore || isSelected) {
                  slotProvider.toggleSelection(badgeKey);
                  onSelectionChanged?.call();
                }
              },
              onTap: () {
                if (slotProvider.selectedBadges.isNotEmpty &&
                    (slotProvider.canSelectMore || isSelected)) {
                  slotProvider.toggleSelection(badgeKey);
                  onSelectionChanged?.call();
                }
              },
            );
          },
        ),
      ),
    );
  }
}
