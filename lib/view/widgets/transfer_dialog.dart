import 'package:badgemagic/communication/connect_state.dart';
import 'package:badgemagic/constants.dart';
import 'package:badgemagic/others/app_logger.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/others/toast_utils.dart';
import 'package:badgemagic/theme/app_radius.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog_controller.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';

/// Shows a small dialog while [transfer] runs.
///
/// It closes by itself on success, followed by a short message, and stays open
/// on an error until the user closes it.
Future<T?> runWithTransferDialog<T>(
    BuildContext context, Future<T?> Function() transfer) async {
  final controller = GetIt.instance<BleDialogController>();
  final l10n = GetIt.instance.get<LocalizationService>().l10n;
  controller.update(BleDialogStatus.searching, l10n.searchingDeviceBLE);

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _TransferDialog(controller: controller),
  );

  try {
    return await transfer();
  } catch (error) {
    logger.e('Transfer failed: $error');
    controller.update(BleDialogStatus.error, l10n.unknownError);
    return null;
  }
}

class _TransferDialog extends StatefulWidget {
  final BleDialogController controller;

  const _TransferDialog({required this.controller});

  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  final l10n = GetIt.instance.get<LocalizationService>().l10n;

  BleDialogController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    controller.status.addListener(_closeOnSuccess);
  }

  @override
  void dispose() {
    controller.status.removeListener(_closeOnSuccess);
    super.dispose();
  }

  void _closeOnSuccess() {
    if (controller.status.value != BleDialogStatus.success) return;
    controller.status.removeListener(_closeOnSuccess);
    final route = ModalRoute.of(context);
    // Already closed with Cancel, only its exit animation is still running.
    if (route == null || !route.isActive) return;
    // Another dialog may have opened on top, so close only this one.
    if (route.isCurrent) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).removeRoute(route);
    }
    ToastUtils().showToast(l10n.transferSucceeded);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: ListenableBuilder(
        listenable: Listenable.merge(
            [controller.status, controller.progress, controller.message]),
        builder: (context, _) {
          final failed = controller.status.value == BleDialogStatus.error;
          final labels = MaterialLocalizations.of(context);
          return AlertDialog(
            backgroundColor: colorSurface,
            surfaceTintColor: colorTransparent,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.large.r)),
            contentPadding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 8.h),
            actionsPadding: EdgeInsets.only(bottom: 8.h),
            content: SizedBox(
              width: 180.w,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (failed) ...[
                    const Icon(Icons.error_outline_rounded,
                        size: 36, color: colorError),
                    SizedBox(height: 12.h),
                  ],
                  Text(
                    failed ? controller.message.value : l10n.transferring,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                      color: colorTextStrong,
                    ),
                  ),
                  if (!failed) ...[
                    SizedBox(height: 16.h),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.small.r),
                      child: LinearProgressIndicator(
                        value: controller.status.value ==
                                BleDialogStatus.transferring
                            ? controller.progress.value
                            : null,
                        backgroundColor: colorSurfaceMuted,
                        color: indicatorColor,
                        minHeight: 6.h,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actionsAlignment: MainAxisAlignment.center,
            actions: [
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: colorOnSurface,
                  textStyle:
                      TextStyle(fontSize: 14.sp, fontWeight: FontWeight.bold),
                ),
                onPressed: () {
                  if (!failed) ConnectState.stopAllBleOperations();
                  Navigator.of(context).pop();
                },
                child: Text(
                    failed ? labels.okButtonLabel : labels.cancelButtonLabel),
              ),
            ],
          );
        },
      ),
    );
  }
}
