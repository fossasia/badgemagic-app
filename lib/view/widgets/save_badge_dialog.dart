import 'package:badgemagic/constants.dart';
import 'package:badgemagic/badge_effect/flash_effect.dart';
import 'package:badgemagic/badge_effect/marquee_effect.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/saved_badge_provider.dart';
import 'package:badgemagic/providers/speed_dial_provider.dart';
import 'package:badgemagic/theme/app_radius.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:get_it/get_it.dart';

class SaveBadgeDialog extends StatelessWidget {
  final SpeedDialProvider speed;
  final bool isInverse;
  final AnimationBadgeProvider animationProvider;
  final TextEditingController textController;

  const SaveBadgeDialog({
    super.key,
    required this.textController,
    required this.isInverse,
    required this.animationProvider,
    required this.speed,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    SavedBadgeProvider savedBadgeProvider = SavedBadgeProvider();
    TextEditingController badgeNameController = TextEditingController();
    badgeNameController.text =
        '${l10n.badge} ${DateTime.now().toString().replaceAll(':', '-')}';

    badgeNameController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: badgeNameController.text.length,
    );
    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.small.r),
      ),
      child: Container(
        height: 180.h,
        width: 300.w,
        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 10.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            Expanded(
              flex: 1,
              child: Text(
                l10n.saveBadge,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Text(
              l10n.badgeName,
              style: const TextStyle(
                fontWeight: FontWeight.w400,
                color: colorError,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: badgeNameController,
              autofocus: true,
              maxLength: 200,
              decoration: const InputDecoration(
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: colorError),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: colorError, width: 2),
                ),
              ),
              buildCounter: (context,
                  {required currentLength, required isFocused, maxLength}) {
                return Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '$currentLength/${maxLength ?? 0}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: colorTextSecondary,
                    ),
                  ),
                );
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                    onPressed: () {
                      Navigator.pop(context);
                    },
                    child: Text(
                      l10n.cancel,
                      style: const TextStyle(color: colorError),
                    )),
                TextButton(
                  onPressed: () async {
                    final name = badgeNameController.text.trim();
                    final messenger = ScaffoldMessenger.of(context);
                    if (!SavedBadgeProvider.isValidBadgeName(name)) {
                      messenger.showSnackBar(SnackBar(
                          content: Text(name.isEmpty
                              ? l10n.badgeNameEmpty
                              : l10n.pleaseEnterNewBadgeName)));
                      return;
                    }

                    final String? existing;
                    try {
                      existing =
                          await SavedBadgeProvider.matchingBadgeName(name);
                    } catch (_) {
                      if (context.mounted) {
                        messenger.showSnackBar(
                            SnackBar(content: Text(l10n.failedToSaveBadge)));
                      }
                      return;
                    }
                    if (!context.mounted) return;
                    if (existing != null) {
                      final exact = name == existing;
                      final message = exact
                          ? l10n.badgeExistsMessage
                          : l10n.similarBadgeExistsMessage(existing);
                      final overwrite = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(exact
                              ? l10n.badgeNameExists
                              : l10n.similarBadgeExists),
                          content: Text(message),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: Text(l10n.rename),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: Text(l10n.overwrite),
                            ),
                          ],
                        ),
                      );
                      if (!context.mounted || overwrite != true) return;
                    }

                    final saved = await savedBadgeProvider.saveBadgeData(
                      existing ?? name,
                      textController.text,
                      animationProvider.isEffectActive(FlashEffect()),
                      animationProvider.isEffectActive(MarqueeEffect()),
                      isInverse,
                      speed.getOuterValue(),
                      animationProvider.getAnimationIndex() ?? 1,
                      overwrite: existing != null,
                    );
                    if (!context.mounted) return;
                    if (!saved) {
                      messenger.showSnackBar(
                          SnackBar(content: Text(l10n.failedToSaveBadge)));
                      return;
                    }
                    messenger.showSnackBar(SnackBar(
                        content: Text(existing == null
                            ? l10n.badgeSavedSuccessfully
                            : l10n.badgeUpdatedSuccessfully)));
                    if (existing == null) {
                      Navigator.of(context).pop();
                    } else {
                      Navigator.of(context, rootNavigator: true)
                          .pushNamedAndRemoveUntil(
                              '/savedBadge', (route) => false);
                    }
                  },
                  child: Text(
                    l10n.save,
                    style: const TextStyle(color: colorError),
                  ),
                ),
              ],
            )
          ],
        ),
      ),
    );
  }
}
