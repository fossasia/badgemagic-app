import 'package:badgemagic/constants.dart';
import 'package:badgemagic/l10n/app_localizations.dart';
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

class SaveBadgeDialog extends StatefulWidget {
  final SpeedDialProvider speed;
  final bool isInverse;
  final AnimationBadgeProvider animationProvider;
  final TextEditingController textController;
  final String? initialName;
  final String? sourceFilename;
  final bool isSaveAs;

  const SaveBadgeDialog({
    super.key,
    required this.textController,
    required this.isInverse,
    required this.animationProvider,
    required this.speed,
    this.initialName,
    this.sourceFilename,
    this.isSaveAs = false,
  });

  @override
  State<SaveBadgeDialog> createState() => _SaveBadgeDialogState();
}

class _SaveBadgeDialogState extends State<SaveBadgeDialog> {
  late final TextEditingController _badgeNameController;
  final SavedBadgeProvider _savedBadgeProvider = SavedBadgeProvider();

  @override
  void initState() {
    super.initState();
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    final defaultName =
        widget.initialName ?? '${l10n.badge} ${DateTime.now().toString()}';
    _badgeNameController = TextEditingController(text: defaultName);
    _badgeNameController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: defaultName.length,
    );
  }

  @override
  void dispose() {
    _badgeNameController.dispose();
    super.dispose();
  }

  Future<String?> _askOverwriteAction({
    required String title,
    required String message,
    required AppLocalizations l10n,
  }) {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'rename'),
            child: Text(l10n.rename),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'update'),
            child: Text(l10n.overwrite),
          ),
        ],
      ),
    );
  }

  Future<void> _persistBadge({
    required String targetName,
    required bool isUpdate,
    required AppLocalizations l10n,
  }) async {
    final saved = await _savedBadgeProvider.saveBadgeData(
      targetName,
      widget.textController.text,
      widget.animationProvider.isEffectActive(FlashEffect()),
      widget.animationProvider.isEffectActive(MarqueeEffect()),
      widget.isInverse,
      widget.speed.getOuterValue(),
      widget.animationProvider.getAnimationIndex() ?? 1,
    );
    if (!mounted) return;
    if (!saved) {
      ToastUtils().showToast(l10n.couldNotSaveBadge);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isUpdate
              ? l10n.badgeUpdatedSuccessfully
              : l10n.badgeSavedSuccessfully,
        ),
      ),
    );
    if (isUpdate && !widget.isSaveAs) {
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) {
          Navigator.of(context, rootNavigator: true)
              .pushNamedAndRemoveUntil('/savedBadge', (route) => false);
        }
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  Future<void> _handleSavePressed() async {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    final trimmedBadgeName = _badgeNameController.text.trim();
    if (trimmedBadgeName.isEmpty) {
      ToastUtils().showToast(l10n.badgeNameEmpty);
      return;
    }
    if (FileHelper.hasPathSeparator(trimmedBadgeName) ||
        FileHelper.isReservedBadgeName(trimmedBadgeName)) {
      ToastUtils().showToast(l10n.badgeNameInvalidCharacters);
      return;
    }

    String? sourceBase;
    if (widget.isSaveAs && widget.sourceFilename != null) {
      final trimmedSource = widget.sourceFilename!.trim();
      final candidateBase = trimmedSource.toLowerCase().endsWith('.json')
          ? trimmedSource.substring(0, trimmedSource.length - 5).trim()
          : trimmedSource;
      if (candidateBase.isNotEmpty) {
        if (trimmedBadgeName.toLowerCase() == candidateBase.toLowerCase()) {
          ToastUtils().showToast(l10n.pleaseEnterNewBadgeName);
          return;
        }
        sourceBase = candidateBase;
      }
    }

    String? caseInsensitiveMatch;
    late final bool caseSensitiveExists;
    try {
      final directory = await getApplicationDocumentsDirectory();
      final filePath = '${directory.path}/$trimmedBadgeName.json';
      final file = File(filePath);
      caseSensitiveExists = await file.exists();

      if (sourceBase != null) {
        final sourcePath = '${directory.path}/$sourceBase.json';
        if (caseSensitiveExists &&
            await File(sourcePath).exists() &&
            await FileSystemEntity.identical(filePath, sourcePath)) {
          if (mounted) {
            ToastUtils().showToast(l10n.pleaseEnterNewBadgeName);
          }
          return;
        }
      }

      final files = directory.listSync();
      for (final f in files) {
        if (f is File) {
          final filename = f.path.split(Platform.pathSeparator).last;
          if (filename.toLowerCase() == 'badge_original_texts.json') continue;
          if (filename.toLowerCase().endsWith('.json')) {
            final baseName = filename.substring(0, filename.length - 5).trim();
            if (baseName.toLowerCase() == trimmedBadgeName.toLowerCase()) {
              caseInsensitiveMatch = filename;
              break;
            }
          }
        }
      }
    } catch (_) {
      if (mounted) {
        ToastUtils().showToast(l10n.couldNotSaveBadge);
      }
      return;
    }
    if (!mounted) return;

    if (caseSensitiveExists) {
      final result = await _askOverwriteAction(
        title: l10n.badgeNameExists,
        message: l10n.badgeExistsMessage,
        l10n: l10n,
      );
      if (!mounted) return;
      if (result == 'rename') {
        ToastUtils().showToast(l10n.pleaseEnterNewBadgeName);
      } else if (result == 'update') {
        await _persistBadge(
          targetName: trimmedBadgeName,
          isUpdate: true,
          l10n: l10n,
        );
      }
      return;
    }

    if (caseInsensitiveMatch != null) {
      final existingName =
          caseInsensitiveMatch.substring(0, caseInsensitiveMatch.length - 5);
      final result = await _askOverwriteAction(
        title: l10n.similarBadgeExists,
        message: l10n.similarBadgeExistsMessage(existingName),
        l10n: l10n,
      );
      if (!mounted) return;
      if (result == 'rename') {
        ToastUtils().showToast(l10n.pleaseEnterNewBadgeName);
      } else if (result == 'update') {
        await _persistBadge(
          targetName: existingName,
          isUpdate: true,
          l10n: l10n,
        );
      }
      return;
    }

    await _persistBadge(
      targetName: trimmedBadgeName,
      isUpdate: false,
      l10n: l10n,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.small.r),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 300.w),
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 14.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.isSaveAs ? l10n.saveAs : l10n.saveBadge,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 12.h),
              Text(
                widget.isSaveAs ? l10n.badgeNameHint : l10n.badgeName,
                style: const TextStyle(
                  fontWeight: FontWeight.w400,
                  color: colorError,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _badgeNameController,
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
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      l10n.cancel,
                      style: const TextStyle(color: colorError),
                    ),
                  ),
                  TextButton(
                    onPressed: _handleSavePressed,
                    child: Text(
                      l10n.save,
                      style: const TextStyle(color: colorError),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
