import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:get_it/get_it.dart';
import 'package:hid_tool/hid_tool.dart';
import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/others/toast_utils.dart';

enum UsbConnectionType { none, hid }

class UsbTransferProvider with ChangeNotifier {
  static const int _badgeVendorId = 0x0416;
  static const int _badgeProductId = 0x5020;

  AppLocalizations get _l10n => GetIt.instance.get<LocalizationService>().l10n;

  UsbConnectionType _connectionType = UsbConnectionType.none;
  bool get isConnected => _connectionType != UsbConnectionType.none;
  UsbConnectionType get connectionType => _connectionType;

  HidDevice? _activeHidDevice;

  StreamSubscription<HidDeviceEvent>? _attachSubscription;
  StreamSubscription<HidDeviceEvent>? _detachSubscription;
  bool _prewarming = false;
  bool _permissionPrewarmed = false;

  Future<void> startUsbMonitoring() async {
    if (!Platform.isAndroid) return;
    if (_attachSubscription != null) return;
    await HidDeviceEvents.startListening();
    _attachSubscription = HidDeviceEvents.onConnected.listen((event) {
      if (event.vendorId == _badgeVendorId &&
          event.productId == _badgeProductId) {
        _prewarmPermission();
      }
    });
    _detachSubscription = HidDeviceEvents.onDisconnected.listen((event) {
      if (event.vendorId == _badgeVendorId &&
          event.productId == _badgeProductId) {
        _permissionPrewarmed = false;
      }
    });
  }

  Future<void> stopUsbMonitoring() async {
    if (_attachSubscription == null && _detachSubscription == null) return;
    await _attachSubscription?.cancel();
    await _detachSubscription?.cancel();
    _attachSubscription = null;
    _detachSubscription = null;
    _permissionPrewarmed = false;
    if (Platform.isAndroid) {
      try {
        await HidDeviceEvents.stopListening();
      } catch (e) {
        debugPrint("Error stopping USB monitoring: $e");
      }
    }
  }

  Future<void> _prewarmPermission() async {
    if (_prewarming || _permissionPrewarmed || isConnected) return;
    _prewarming = true;
    try {
      final devices = await Hid.getDevices(
          vendorId: _badgeVendorId, productId: _badgeProductId);
      if (devices.isEmpty) return;
      final device = devices.first;
      await device.open();
      if (device.isOpen) {
        _permissionPrewarmed = true;
        await device.close();
      }
    } catch (e) {
      debugPrint("USB permission pre-warm skipped: $e");
    } finally {
      _prewarming = false;
    }
  }

  Future<bool> connectHid({bool silent = false}) async {
    await disconnectUsb();
    try {
      final availableDevices = await Hid.getDevices(
          vendorId: _badgeVendorId, productId: _badgeProductId);

      if (availableDevices.isEmpty) {
        if (!silent) ToastUtils().showErrorToast(_l10n.noUsbHidDeviceDetected);
        return false;
      }

      final targetDevice = availableDevices.first;
      await targetDevice.open();

      if (!targetDevice.isOpen) {
        if (!silent) ToastUtils().showErrorToast(_l10n.errorOpeningHidDevice);
        return false;
      }

      _activeHidDevice = targetDevice;
      _connectionType = UsbConnectionType.hid;
      notifyListeners();

      if (!silent) {
        ToastUtils().showToast(_l10n.badgeConnectedViaUsb);
      }
      return true;
    } catch (e) {
      debugPrint("HID connection error: $e");
      if (!silent) ToastUtils().showErrorToast(_l10n.hidConnectionError('$e'));
      await disconnectUsb();
      return false;
    }
  }

  /// Reports the written share to [onProgress] and stops early, returning
  /// false, once [isCancelled] is true.
  Future<bool> writeBytes(List<int> bytes,
      {bool silent = false,
      void Function(double progress)? onProgress,
      bool Function()? isCancelled}) async {
    if (!isConnected) {
      if (!silent) ToastUtils().showErrorToast(_l10n.noBadgeConnectedViaUsb);
      return false;
    }

    try {
      const int hidDataChunkSize = 64;

      for (int i = 0; i < bytes.length; i += hidDataChunkSize) {
        if (isCancelled?.call() ?? false) return false;
        int end = (i + hidDataChunkSize < bytes.length)
            ? i + hidDataChunkSize
            : bytes.length;
        List<int> chunk = bytes.sublist(i, end);

        if (chunk.length < hidDataChunkSize) {
          chunk = List<int>.from(chunk)
            ..addAll(List<int>.filled(hidDataChunkSize - chunk.length, 0));
        }

        if (Platform.isAndroid) {
          await _activeHidDevice!.sendReport(
            Uint8List.fromList(chunk.sublist(1)),
            reportId: chunk[0],
          );
        } else {
          await _activeHidDevice!
              .sendReport(Uint8List.fromList(chunk), reportId: 0x00);
        }

        onProgress?.call(end / bytes.length);
        await Future.delayed(const Duration(milliseconds: 50));
      }

      if (isCancelled?.call() ?? false) return false;

      debugPrint("USB HID write completed successfully.");
      return true;
    } catch (e) {
      debugPrint("Error writing data: $e");
      if (!silent) ToastUtils().showErrorToast(_l10n.usbDataTransmissionError);
      return false;
    }
  }

  Future<void> disconnectUsb() async {
    if (_activeHidDevice != null) {
      try {
        await _activeHidDevice!.close();
      } catch (e) {
        debugPrint("Error releasing HID device: $e");
      }
      _activeHidDevice = null;
    }

    _connectionType = UsbConnectionType.none;
    notifyListeners();
  }

  @override
  void dispose() {
    _attachSubscription?.cancel();
    _detachSubscription?.cancel();
    disconnectUsb();
    super.dispose();
  }
}
