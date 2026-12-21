import 'dart:io';
import 'dart:async';
import 'package:badgemagic/communication/base_ble_state.dart';
import 'package:badgemagic/communication/completed_state.dart';
import 'package:badgemagic/communication/datagenerator.dart';
import 'package:badgemagic/others/converters.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/communication/scan_state.dart';
import 'package:badgemagic/communication/transfer_cancellation.dart';
import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/models/messages.dart';
import 'package:badgemagic/models/mode.dart';
import 'package:badgemagic/models/speed.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:badgemagic/others/custom_transfers/transfers.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:get_it/get_it.dart';
import 'package:badgemagic/others/app_logger.dart';
import 'package:provider/provider.dart';

import 'package:badgemagic/view/widgets/ble_progress_dialog.dart';
import 'package:badgemagic/view/widgets/ble_progress_dialog_controller.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

Map<int, Mode> modeValueMap = {
  0: Mode.left,
  1: Mode.right,
  2: Mode.up,
  3: Mode.down,
  4: Mode.fixed,
  5: Mode.animation,
  6: Mode.snowflake,
  7: Mode.picture,
  8: Mode.laser,
  9: Mode.pacman,
  10: Mode.chevronleft,
  11: Mode.diamond,
  12: Mode.brokenhearts,
  13: Mode.cupid,
  14: Mode.feet,
};

Map<int, Speed> speedMap = {
  1: Speed.one,
  2: Speed.two,
  3: Speed.three,
  4: Speed.four,
  5: Speed.five,
  6: Speed.six,
  7: Speed.seven,
  8: Speed.eight,
};

class BadgeMessageProvider {
  InlineImageProvider controllerData =
      GetIt.instance.get<InlineImageProvider>();
  FileHelper fileHelper = FileHelper();
  Converters converters = Converters();
  DataTransferManager? deviceManager;

  bool isHardwareUnlocked = false;
  String? savedPin;

  Future<Data> getBadgeData(String text, bool flash, bool marq, Speed speed,
      Mode mode, bool isInverted) async {
    List<String> message = await converters.messageTohex(text, isInverted);
    Data data = Data(messages: [
      Message(
        text: message,
        flash: flash,
        marquee: marq,
        speed: speed,
        mode: mode,
      )
    ]);
    return data;
  }

  Future<Data> generateData(
      String? text,
      bool? flash,
      bool? marq,
      bool? inverted,
      Speed? speed,
      Mode? mode,
      Map<String, dynamic>? jsonData) async {
    if (jsonData != null) {
      return fileHelper.jsonToData(jsonData);
    } else {
      return getBadgeData(text ?? '', flash ?? false, marq ?? false,
          speed ?? Speed.one, mode ?? Mode.left, inverted ?? false);
    }
  }

  Future<CompletedState?> transferData(
    DataTransferManager manager, {
    BuildContext? context,
  }) async {
    final cancellation = TransferCancellation.startNew();
    deviceManager = manager;
    final scanProvider = context != null
        ? Provider.of<BadgeScanProvider>(context, listen: false)
        : null;

    final BleState initialState = ScanState(
        cancellation: cancellation,
        manager: manager,
        mode: scanProvider?.mode ?? BadgeScanMode.any,
        allowedNames: scanProvider?.getSelectedBadgeNames() ?? <String>[],
        context: context!);

    BleState? state = initialState;
    DateTime now = DateTime.now();
    dynamic lastState;

    while (state != null) {
      lastState = state;
      state = await state.process();
    }

    logger.d("Time to transfer data: ${DateTime.now().difference(now)}");
    logger.d(".......Data transfer completed.......");

    if (lastState is CompletedState) {
      return lastState;
    }

    return null;
  }

  Future<CompletedState?> checkAndTransfer(
      String? text,
      bool? flash,
      bool? marq,
      bool? isInverted,
      int? speed,
      Mode? mode,
      Map<String, dynamic>? jsonData,
      bool isSavedBadge,
      BuildContext context,
      {TextStyle? textStyle}) async {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    final bleDialogController = GetIt.instance<BleDialogController>();

    if (controllerData.getController().text.isEmpty && isSavedBadge == false) {
      bool isFireworks = false;
      try {
        int fireworksIndex = 19;
        int cycleIndex = 20;
        if (mode == Mode.fixed &&
            modeValueMap.containsKey(fireworksIndex) &&
            modeValueMap[fireworksIndex] == Mode.fixed) {
          isFireworks = true;
        }
        if (mode == Mode.cycle &&
            modeValueMap.containsKey(cycleIndex) &&
            modeValueMap[cycleIndex] == Mode.cycle) {}
      } catch (_) {}
      if (mode != Mode.pacman && !isFireworks) {
        bleDialogController.update(
            BleDialogStatus.error, l10n.pleaseEnterMessage);
        return null;
      }
    }

    if (!kIsWeb && Platform.isAndroid) {
      PermissionStatus connectStatus = await Permission.bluetoothConnect.status;

      if (!connectStatus.isGranted) {
        connectStatus = await Permission.bluetoothConnect.request();

        if (!connectStatus.isGranted) {
          bleDialogController.update(BleDialogStatus.error, l10n.turnBLEOn);
          return null;
        }
      }
    }

    AvailabilityState adapterState =
        await UniversalBle.getBluetoothAvailabilityState();

    if (adapterState != AvailabilityState.poweredOn) {
      try {
        await UniversalBle.enableBluetooth();
      } catch (e) {
        bleDialogController.update(
            BleDialogStatus.error, l10n.turnOnBluetoothMessage);
      }
      logger.w('Bluetooth is currently disabled/unavailable: $adapterState');
      return null;
    }

    final prefs = await SharedPreferences.getInstance();
    bool usePin = prefs.getBool('secure_connection_pin') ?? false;

    Data data;
    if (jsonData != null) {
      data = fileHelper.jsonToData(jsonData);
    } else {
      data = await generateData(
          text, flash, marq, isInverted, speedMap[speed], mode, jsonData);
    }

    if (usePin) {
      const maxAttempts = 3;
      for (int attempt = 1; attempt <= maxAttempts; attempt++) {
        final combinedManager =
            RawDataTransferManager(pin: savedPin ?? '', textData: data);

        CompletedState? result;
        try {
          result = await transferData(combinedManager, context: context);
        } catch (e) {
          logger.e("Transfer attempt $attempt failed with exception: $e");
          result = null;
        }

        final bool success = result?.isSuccess ?? false;

        if (success) {
          savedPin = combinedManager.pin;
          isHardwareUnlocked = true;
          return result;
        }

        savedPin = null;
        isHardwareUnlocked = false;

        if (combinedManager.cancelledByUser) {
          bleDialogController.update(
              BleDialogStatus.error, l10n.transferCanceledByUser);
          return null;
        }
        if (attempt < maxAttempts) {
          await Future.delayed(const Duration(milliseconds: 1500));
        }
      }
      bleDialogController.update(BleDialogStatus.error, l10n.transferFailed);
      return null;
    }

    DataTransferManager manager = DataTransferManager(data);
    if (!context.mounted) return null;
    return await transferData(manager, context: context);
  }
}

Future<void> transferFireworksAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferFireworksAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferGifAnimation(BadgeMessageProvider badgeDataProvider,
    List<List<List<bool>>> frames, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferGifAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager),
      frames,
      speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferBeatingHeartsAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferBeatingHeartsAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferEmergencyAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferEmergencyAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferDiagonalAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferDiagonalAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferFishAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferFishAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferEqualizerAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferEqualizerAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferPacmanAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferPacmanAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferChevronAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferChevronAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferDiamondAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferDiamondAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferBrokenHeartsAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferBrokenHeartsAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferFeetAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferFeetAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferCupidAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferCupidAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}

Future<void> transferCycleAnimation(
    BadgeMessageProvider badgeDataProvider, int speedLevel,
    {Future<void> Function(DataTransferManager)? sink,
    bool skipAdapterCheck = false}) async {
  return customTransferCycleAnimation(
      sink ?? (manager) => badgeDataProvider.transferData(manager), speedLevel,
      skipAdapterCheck: skipAdapterCheck);
}
