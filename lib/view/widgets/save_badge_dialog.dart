import 'package:badgemagic/constants.dart';
import 'package:badgemagic/others/toast_utils.dart';
import 'package:badgemagic/badge_effect/flash_effect.dart';
import 'package:badgemagic/badge_effect/marquee_effect.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/saved_badge_provider.dart';
import 'package:badgemagic/providers/speed_dial_provider.dart';
import 'package:badgemagic/theme/app_radius.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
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
    badgeNameController.text = '${l10n.badge} ${DateTime.now().toString()}';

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
                    final trimmedBadgeName = badgeNameController.text.trim();
                    if (trimmedBadgeName.isEmpty) {
                      ToastUtils().showToast(l10n.badgeNameEmpty);
                      return;
                    }
                    if (FileHelper.hasPathSeparator(trimmedBadgeName)) {
                      ToastUtils().showToast(l10n.badgeNameInvalidCharacters);
                      return;
                    }
                    final directory = await getApplicationDocumentsDirectory();
                    final filePath = '${directory.path}/$trimmedBadgeName.json';
                    final file = File(filePath);

                    final files = directory.listSync();
                    List<String> caseInsensitiveMatches = [];
                    for (var f in files) {
                      if (f is File) {
                        final filename =
                            f.path.split(Platform.pathSeparator).last;
                        if (filename.toLowerCase().endsWith('.json')) {
                          final baseName =
                              filename.substring(0, filename.length - 5).trim();
                          if (baseName.toLowerCase() ==
                              trimmedBadgeName.toLowerCase()) {
                            caseInsensitiveMatches.add(filename);
                          }
                        }
                      }
                    }
                    String? caseInsensitiveMatch =
                        caseInsensitiveMatches.isNotEmpty
                            ? caseInsensitiveMatches.first
                            : null;

                    bool caseSensitiveExists = await file.exists();

                    if (caseSensitiveExists) {
                      if (!context.mounted) return;
                      final result = await showDialog<String>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(l10n.badgeNameExists),
                          content: Text(l10n.badgeExistsMessage),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, 'rename'),
                              child: Text(l10n.rename),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(context, 'update'),
                              child: Text(l10n.overwrite),
                            ),
                          ],
                        ),
                      );
                      if (!context.mounted) return;
                      if (result == 'rename') {
                        ToastUtils().showToast(l10n.pleaseEnterNewBadgeName);
                        return;
                      } else if (result == 'update') {
                        final saved = await savedBadgeProvider.saveBadgeData(
                          badgeNameController.text,
                          textController.text,
                          animationProvider.isEffectActive(FlashEffect()),
                          animationProvider.isEffectActive(MarqueeEffect()),
                          isInverse,
                          speed.getOuterValue(),
                          animationProvider.getAnimationIndex() ?? 1,
                        );
                        if (!context.mounted) return;
                        if (!saved) {
                          ToastUtils().showToast(l10n.couldNotSaveBadge);
                          return;
                        }
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(l10n.badgeUpdatedSuccessfully)),
                        );
                        Future.delayed(const Duration(milliseconds: 100), () {
                          if (context.mounted) {
                            Navigator.of(context, rootNavigator: true)
                                .pushNamedAndRemoveUntil(
                                    '/savedBadge', (route) => false);
                          }
                        });
                        return;
                      } else {
                        return;
                      }
                    } else if (caseInsensitiveMatch != null) {
                      if (!context.mounted) return;
                      final result = await showDialog<String>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(l10n.similarBadgeExists),
                          content: Builder(
                            builder: (context) {
                              final badgeName = caseInsensitiveMatch.substring(
                                  0, caseInsensitiveMatch.length - 5);
                              final message =
                                  l10n.similarBadgeExistsMessage(badgeName);
                              return Text(message);
                            },
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, 'rename'),
                              child: Text(l10n.rename),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(context, 'update'),
                              child: Text(l10n.overwrite),
                            ),
                          ],
                        ),
                      );
                      if (!context.mounted) return;
                      if (result == 'rename') {
                        ToastUtils().showToast(l10n.pleaseEnterNewBadgeName);
                        return;
                      } else if (result == 'update') {
                        final existingFilePath =
                            '${directory.path}/$caseInsensitiveMatch';
                        final existingFile = File(existingFilePath);
                        await existingFile.writeAsString('');
                        if (!context.mounted) return;
                        final saved = await savedBadgeProvider.saveBadgeData(
                          caseInsensitiveMatch.substring(
                              0, caseInsensitiveMatch.length - 5),
                          textController.text,
                          animationProvider.isEffectActive(FlashEffect()),
                          animationProvider.isEffectActive(MarqueeEffect()),
                          isInverse,
                          speed.getOuterValue(),
                          animationProvider.getAnimationIndex() ?? 1,
                        );
                        if (!context.mounted) return;
                        if (!saved) {
                          ToastUtils().showToast(l10n.couldNotSaveBadge);
                          return;
                        }
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content: Text(l10n.badgeUpdatedSuccessfully)),
                        );
                        Future.delayed(const Duration(milliseconds: 100), () {
                          if (context.mounted) {
                            Navigator.of(context, rootNavigator: true)
                                .pushNamedAndRemoveUntil(
                                    '/savedBadge', (route) => false);
                          }
                        });
                        return;
                      } else {
                        return;
                      }
                    } else {
                      if (!context.mounted) return;
                      final saved = await savedBadgeProvider.saveBadgeData(
                        badgeNameController.text,
                        textController.text,
                        animationProvider.isEffectActive(FlashEffect()),
                        animationProvider.isEffectActive(MarqueeEffect()),
                        isInverse,
                        speed.getOuterValue(),
                        animationProvider.getAnimationIndex() ?? 1,
                      );
                      if (!context.mounted) return;
                      if (!saved) {
                        ToastUtils().showToast(l10n.couldNotSaveBadge);
                        return;
                      }
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.badgeSavedSuccessfully)),
                      );
                      if (context.mounted) {
                        Navigator.of(context).pop();
                      }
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
