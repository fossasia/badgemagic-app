import 'dart:async';
import 'package:badgemagic/communication/connect_state.dart';
import 'package:badgemagic/communication/datagenerator.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:get_it/get_it.dart';
import 'package:badgemagic/others/app_logger.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog_controller.dart';
import 'package:provider/provider.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:badgemagic/others/globals.dart';
import 'base_ble_state.dart';
import 'transfer_cancellation.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

class ScanState extends NormalBleState {
  final BuildContext context;
  final DataTransferManager manager;
  final TransferCancellation cancellation;
  final BadgeScanMode mode;
  final List<String> allowedNames;
  final bleDialogController = GetIt.instance<BleDialogController>();
  final l10n = GetIt.instance.get<LocalizationService>().l10n;

  final String targetServiceUuid = serviceUuid;

  ScanState({
    required this.cancellation,
    required this.manager,
    required this.mode,
    required this.allowedNames,
    required this.context,
  });

  @override
  Future<BleState?> processState() async {
    final badgeScanProvider =
        Provider.of<BadgeScanProvider>(context, listen: false);
    manager.clearConnectedDevice();
    await UniversalBle.stopScan();
    bleDialogController.update(
        BleDialogStatus.searching, l10n.searchingDeviceBLE);

    Completer<BleState?> nextStateCompleter = Completer();
    StreamSubscription<BleDevice>? subscription;
    Timer? timeoutTimer;

    bool isCompleted = false;
    try {
      subscription = UniversalBle.scanStream.listen(
        (device) async {
          if (isCompleted) return;

          try {
            final normalizedAllowedNames = allowedNames
                .map((e) => e.trim().toLowerCase())
                .where((e) => e.isNotEmpty)
                .toList();

            final matchesUuid =
                kIsWeb || device.services.contains(targetServiceUuid);

            final deviceName = (device.name ?? "").trim().toLowerCase();
            final matchesName = mode == BadgeScanMode.any ||
                normalizedAllowedNames.contains(deviceName);

            if (matchesUuid && matchesName) {
              badgeScanProvider.addBadgeName(deviceName);
              isCompleted = true;
              timeoutTimer?.cancel();
              timeoutTimer = null;
              await subscription?.cancel();
              await UniversalBle.stopScan();
              bleDialogController.update(
                  BleDialogStatus.connecting, l10n.deviceFound);

              nextStateCompleter.complete(ConnectState(
                cancellation: cancellation,
                scanResult: device,
                manager: manager,
                context: context,
              ));
            }
          } catch (e) {
            logger.w("Device discovered but filtered out: $e");
          }
        },
        onError: (e) {
          if (!isCompleted) {
            isCompleted = true;
            timeoutTimer?.cancel();
            UniversalBle.stopScan();
            logger.e("Scan error: $e");
            bleDialogController.update(BleDialogStatus.error, l10n.scanError);
            nextStateCompleter.completeError(
              Exception("Error during scanning: $e"),
            );
          }
        },
      );

      await UniversalBle.startScan(
        scanFilter: ScanFilter(
          withServices: [targetServiceUuid],
        ),
        platformConfig: PlatformConfig(
          web: WebOptions(
            optionalServices: [targetServiceUuid, ngServiceUuid],
          ),
        ),
      );

      timeoutTimer = Timer(const Duration(seconds: 15), () async {
        if (!isCompleted) {
          isCompleted = true;
          await UniversalBle.stopScan();
          bleDialogController.update(BleDialogStatus.error, l10n.noBadgesFound);
          nextStateCompleter.completeError(Exception('Device not found.'));
        }
      });

      return await nextStateCompleter.future;
    } catch (e) {
      timeoutTimer?.cancel();
      logger.e("Exception during scanning: $e");
      throw Exception("Please check if the device is turned on and retry");
    } finally {
      await subscription?.cancel();
      await UniversalBle.stopScan();
    }
  }
}
