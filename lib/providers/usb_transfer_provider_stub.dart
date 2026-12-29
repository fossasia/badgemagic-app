import 'package:material_ui/material_ui.dart';

enum UsbConnectionType { none, hid }

/// Web stub for [UsbTransferProvider] where `dart:ffi` / `hid_tool` are unavailable.
class UsbTransferProvider with ChangeNotifier {
  bool get isConnected => false;
  UsbConnectionType get connectionType => UsbConnectionType.none;

  Future<void> startUsbMonitoring() async {}

  Future<void> stopUsbMonitoring() async {}

  Future<bool> connectHid({bool silent = false}) async => false;

  Future<bool> writeBytes(List<int> bytes,
          {bool silent = false,
          void Function(double progress)? onProgress,
          bool Function()? isCancelled}) async =>
      false;

  Future<void> disconnectUsb() async {}
}
