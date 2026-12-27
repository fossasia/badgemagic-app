import 'package:badgemagic/models/speed.dart';
import 'package:badgemagic/others/converters.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/others/toast_utils.dart';
import 'package:badgemagic/constants.dart';
import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_message_provider.dart';
import 'package:badgemagic/providers/badge_slot_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/saved_badge_provider.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/theme/app_radius.dart';
import 'package:badgemagic/utils/preserve_text_editing_value.dart';
import 'package:badgemagic/view/home_screen.dart';
import 'package:badgemagic/view/widgets/badge_delete_dialog.dart';
import 'package:badgemagic/view/widgets/transfer_dialog.dart';
import 'package:badgemagic/view/widgets/qr_share_dialog.dart';
import 'package:badgemagic/view/widgets/rename_badge_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';

class SaveBadgeCard extends StatelessWidget {
  final MapEntry<String, Map<String, dynamic>> badgeData;

  final Future<void> Function(MapEntry<String, Map<String, dynamic>>)
      refreshBadgesCallback;
  final FileHelper file = FileHelper();
  final Converters converters = Converters();
  final ToastUtils toastUtils = ToastUtils();
  final bool isSelected;
  final VoidCallback? onLongPress;
  final VoidCallback? onTap;

  SaveBadgeCard({
    super.key,
    required this.badgeData,
    required this.refreshBadgesCallback,
    this.isSelected = false,
    this.onLongPress,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    BadgeMessageProvider badge = BadgeMessageProvider();
    return InkWell(
      onLongPress: onLongPress,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.small.dg),
      child: Container(
        width: 370.w,
        padding: EdgeInsets.all(6.dg),
        margin: EdgeInsets.all(10.dg),
        decoration: BoxDecoration(
          color: isSelected ? Colors.grey.shade300 : colorSurface,
          borderRadius: BorderRadius.circular(AppRadius.small.dg),
          boxShadow: [
            BoxShadow(
              color: colorShadow.withValues(alpha: 0.5),
              spreadRadius: 2,
              blurRadius: 5,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(
                  child: Padding(
                    padding: EdgeInsets.only(right: 8.w),
                    child: InkWell(
                      onTap: () {
                        final slotProvider = Provider.of<BadgeSlotProvider>(
                            context,
                            listen: false);
                        showDialog<void>(
                          context: context,
                          builder: (_) => RenameBadgeDialog(
                            currentFilename: badgeData.key,
                            badgeData: badgeData,
                            refreshBadgesCallback: (renamedBadge) {
                              slotProvider.renameSelection(
                                  badgeData.key, renamedBadge.key);
                              return refreshBadgesCallback(renamedBadge);
                            },
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(AppRadius.small.r),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 8.w, vertical: 4.h),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Colors.grey.shade400,
                            width: 1,
                          ),
                          borderRadius:
                              BorderRadius.circular(AppRadius.small.r),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                badgeData.key
                                    .substring(0, badgeData.key.length - 5),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                                softWrap: true,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ),
                            SizedBox(width: 4.w),
                            Icon(
                              Icons.edit_outlined,
                              size: 14,
                              color: Colors.grey.shade600,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Consumer<SavedBadgeProvider>(
                  builder: (context, provider, widget) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Image.asset(
                          "assets/icons/t_play.png",
                          height: 20,
                          color: colorOnSurface,
                        ),
                        onPressed: () {
                          provider.savedBadgeAnimation(
                              badgeData.value,
                              Provider.of<AnimationBadgeProvider>(context,
                                  listen: false));
                        },
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.edit,
                          color: colorOnSurface,
                        ),
                        onPressed: () async {
                          final navigator = Navigator.of(context);
                          final confirmed =
                              await provider.showEditBadgeConfirmation(context);
                          if (confirmed && context.mounted) {
                            final controller = Provider.of<InlineImageProvider>(
                              context,
                              listen: false,
                            ).getController();
                            await preserveTextEditingValue(
                              controller,
                              () => navigator.push<void>(
                                MaterialPageRoute(
                                  builder: (context) => HomeScreen(
                                    savedBadgeFilename: badgeData.key,
                                  ),
                                ),
                              ),
                            );
                          }
                        },
                      ),
                      IconButton(
                        icon: Image.asset(
                          "assets/icons/t_updown.png",
                          height: 24.h,
                          color: colorOnSurface,
                        ),
                        onPressed: () {
                          runWithTransferDialog(
                            context,
                            () => badge.checkAndTransfer(null, null, null, null,
                                null, null, badgeData.value, true, context),
                          );
                        },
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.share,
                          color: colorOnSurface,
                        ),
                        onPressed: () {
                          _showShareOptions(context);
                        },
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.delete,
                          color: colorOnSurface,
                        ),
                        onPressed: () async {
                          final slotProvider = Provider.of<BadgeSlotProvider>(
                              context,
                              listen: false);
                          final imgProvider = Provider.of<InlineImageProvider>(
                              context,
                              listen: false);
                          final aniProvider =
                              Provider.of<AnimationBadgeProvider>(context,
                                  listen: false);
                          final confirmed = await _showDeleteDialog(context);
                          if (confirmed == true) {
                            file.deleteFile(badgeData.key);
                            if (slotProvider.isSelected(badgeData.key)) {
                              slotProvider.toggleSelection(badgeData.key);
                            }
                            toastUtils.showToast("Badge Deleted Successfully");
                            await refreshBadgesCallback(badgeData);
                            provider.updateSelectionPreview(
                                slotProvider.selectedBadges,
                                imgProvider.savedBadgeCache,
                                aniProvider);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: 8.h),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8.w,
                    runSpacing: 6.h,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (file.jsonToData(badgeData.value).messages[0].flash)
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 10.w, vertical: 4.h),
                          decoration: BoxDecoration(
                            color: colorPrimary,
                            borderRadius:
                                BorderRadius.circular(AppRadius.large),
                          ),
                          child: Image.asset(
                            "assets/icons/flash.png",
                            color: colorOnPrimary,
                            height: 14.h,
                          ),
                        ),
                      if (file.jsonToData(badgeData.value).messages[0].marquee)
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 12.w, vertical: 4.h),
                          decoration: BoxDecoration(
                            color: colorPrimary,
                            borderRadius:
                                BorderRadius.circular(AppRadius.large),
                          ),
                          child: Image.asset(
                            "assets/icons/square.png",
                            color: colorOnPrimary,
                            height: 14.h,
                          ),
                        ),
                      if (badgeData.value['messages'][0]['invert'] ?? false)
                        Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 12.w, vertical: 4.h),
                          decoration: BoxDecoration(
                            color: colorPrimary,
                            borderRadius:
                                BorderRadius.circular(AppRadius.large),
                          ),
                          child: Image.asset(
                            "assets/icons/t_invert.png",
                            color: colorOnPrimary,
                            height: 14.h,
                          ),
                        ),
                      Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 12.w, vertical: 4.h),
                        decoration: BoxDecoration(
                          color: colorPrimary,
                          borderRadius: BorderRadius.circular(AppRadius.large),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Image.asset(
                              "assets/icons/t_double.png",
                              color: colorOnPrimary,
                              height: 14.h,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              Speed.getIntValue(
                                file
                                    .jsonToData(badgeData.value)
                                    .messages[0]
                                    .speed,
                              ).toString(),
                              style: const TextStyle(color: colorOnPrimary),
                            )
                          ],
                        ),
                      ),
                      Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 12.w, vertical: 4.h),
                        decoration: BoxDecoration(
                          color: colorPrimary,
                          borderRadius: BorderRadius.circular(AppRadius.large),
                        ),
                        child: Text(
                          file
                              .jsonToData(badgeData.value)
                              .messages[0]
                              .mode
                              .toString()
                              .split('.')
                              .last
                              .toUpperCase(),
                          style: const TextStyle(color: colorOnPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                Consumer<BadgeSlotProvider>(
                  builder: (context, selectionProvider, _) {
                    final isSelected =
                        selectionProvider.isSelected(badgeData.key);
                    return Switch(
                      value: isSelected,
                      onChanged: (selectionProvider.canSelectMore || isSelected)
                          ? (value) {
                              selectionProvider.toggleSelection(badgeData.key);
                              final cache = Provider.of<InlineImageProvider>(
                                      context,
                                      listen: false)
                                  .savedBadgeCache;
                              final aniProvider =
                                  Provider.of<AnimationBadgeProvider>(context,
                                      listen: false);
                              Provider.of<SavedBadgeProvider>(context,
                                      listen: false)
                                  .updateSelectionPreview(
                                      selectionProvider.selectedBadges,
                                      cache,
                                      aniProvider);
                            }
                          : null,
                      activeThumbColor: colorPrimary,
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _showDeleteDialog(BuildContext context) async {
    return await showDialog(
      context: context,
      builder: (BuildContext context) {
        return DeleteBadgeDialog();
      },
    );
  }

  void _showShareOptions(BuildContext context) {
    final AppLocalizations l10n =
        GetIt.instance.get<LocalizationService>().l10n;
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.insert_drive_file),
                title: Text(l10n.shareAsFile),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  file.shareBadgeData(badgeData.key);
                },
              ),
              ListTile(
                leading: const Icon(Icons.qr_code),
                title: Text(l10n.shareViaQrCode),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  final String badgeName = badgeData.key.endsWith('.json')
                      ? badgeData.key.substring(0, badgeData.key.length - 5)
                      : badgeData.key;
                  showBadgeQrDialog(context, badgeData.value, badgeName);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
