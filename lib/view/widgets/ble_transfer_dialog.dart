import 'package:badgemagic/others/app_logger.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog_controller.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the Bluetooth progress dialog while [transfer] runs.
///
/// The dialog follows [BleDialogController], which the transfer states update,
/// and stays open on success or error until the user closes it.
Future<T?> runWithBleProgressDialog<T>(
    BuildContext context, Future<T?> Function() transfer) async {
  final controller = GetIt.instance<BleDialogController>();
  final l10n = GetIt.instance.get<LocalizationService>().l10n;
  controller.update(BleDialogStatus.searching, l10n.searchingDeviceBLE);

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => ListenableBuilder(
      listenable: Listenable.merge(
          [controller.status, controller.progress, controller.message]),
      builder: (context, _) => BleProgressDialog(
        status: controller.status.value,
        progress: controller.progress.value,
        message: controller.message.value,
      ),
    ),
  );

  try {
    return await transfer();
  } catch (error) {
    logger.e('Transfer failed: $error');
    controller.update(BleDialogStatus.error, l10n.unknownError);
    return null;
  }
}
