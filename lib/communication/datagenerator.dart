import 'dart:io';

import 'package:badgemagic/communication/transfer_cancellation.dart';
import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/others/app_logger.dart';
import 'package:badgemagic/others/data_to_bytearray_converter.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/providers/badge_message_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:get_it/get_it.dart';

import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog_controller.dart';

/// Returns whether the transfer can go on, asking the person to allow Bluetooth
/// and to turn it on if necessary. Shows an error in the dialog if they don't.
Future<bool> checkAdapterState() async {
  // Lets Cancel work before the transfer itself starts.
  final cancellation = TransferCancellation.startNew();
  final l10n = GetIt.instance.get<LocalizationService>().l10n;
  final bleDialogController = GetIt.instance<BleDialogController>();

  if (Platform.isAndroid) {
    PermissionStatus connectStatus = await Permission.bluetoothConnect.status;

    if (!connectStatus.isGranted) {
      connectStatus = await Permission.bluetoothConnect.request();

      if (!connectStatus.isGranted) {
        bleDialogController.update(BleDialogStatus.error, l10n.turnBLEOn);
        return false;
      }
    }
  }

  final adapterState = await UniversalBle.getBluetoothAvailabilityState();
  if (adapterState == AvailabilityState.poweredOn) {
    return !cancellation.isCancelled;
  }

  logger.w('Bluetooth is currently disabled/unavailable: $adapterState');
  bool isOn = false;
  try {
    // Leave time to answer the system prompt, the default is 10 seconds.
    final accepted =
        await UniversalBle.enableBluetooth(timeout: const Duration(minutes: 1));
    // The adapter can be on a moment after the answer. Linux may even answer
    // false first, but on Android false means that the person declined.
    final canTurnOn = accepted || !Platform.isAndroid;
    for (int i = 0; canTurnOn && !isOn && i < 10; i++) {
      if (i > 0) await Future.delayed(const Duration(milliseconds: 200));
      isOn = await UniversalBle.getBluetoothAvailabilityState() ==
          AvailabilityState.poweredOn;
    }
  } catch (e) {
    logger.w('Could not turn on Bluetooth: $e');
  }
  if (cancellation.isCancelled) return false;
  if (!isOn) {
    bleDialogController.update(
        BleDialogStatus.error, l10n.turnOnBluetoothMessage);
  }
  return isOn;
}

class DataTransferManager {
  final Data data;

  BleDevice? connectedDevice;

  final BadgeMessageProvider badgeData = BadgeMessageProvider();
  final DataToByteArrayConverter converter = DataToByteArrayConverter();
  final FileHelper fileHelper = FileHelper();
  final InlineImageProvider controllerData =
      GetIt.instance<InlineImageProvider>();

  DataTransferManager(this.data);

  Future<List<List<int>>> generateDataChunk() async {
    return converter.convert(data);
  }

  /// Helper to clear the currently connected device.
  void clearConnectedDevice() {
    connectedDevice = null;
  }
}

class RawDataTransferManager extends DataTransferManager {
  String pin;
  bool cancelledByUser = false;
  final Data textData;

  RawDataTransferManager({required this.pin, required this.textData})
      : super(textData);

  @override
  Future<List<List<int>>> generateDataChunk() async {
    List<List<int>> textChunks = await converter.convert(textData);

    List<String> pinHex = pin.codeUnits
        .map((char) => char.toRadixString(16).padLeft(2, '0'))
        .toList();

    while (pinHex.length < 16) {
      pinHex.add("00");
    }
    List<int> parsedPinBytes =
        pinHex.map((h) => int.parse(h, radix: 16)).toList();
    return [parsedPinBytes, ...textChunks];
  }
}
