import 'dart:async';
import 'dart:typed_data';
import 'package:badgemagic/communication/completed_state.dart';
import 'package:badgemagic/communication/datagenerator.dart';
import 'package:badgemagic/others/globals.dart';
import 'package:badgemagic/providers/badge_message_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/next_gen_provider.dart';
import 'package:badgemagic/providers/speed_dial_provider.dart';
import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/converters.dart';
import 'package:badgemagic/badge_animation/ani_splitting.dart';
import 'package:badgemagic/badge_animation/ani_down.dart';
import 'package:badgemagic/badge_animation/ani_fixed.dart';
import 'package:badgemagic/badge_animation/ani_laser.dart';
import 'package:badgemagic/badge_animation/ani_left.dart';
import 'package:badgemagic/badge_animation/ani_picture.dart';
import 'package:badgemagic/badge_animation/ani_right.dart';
import 'package:badgemagic/badge_animation/ani_snowflake.dart';
import 'package:badgemagic/badge_animation/ani_up.dart';
import 'package:badgemagic/badge_animation/ani_pacman.dart';
import 'package:badgemagic/badge_animation/ani_chevron_left.dart';
import 'package:badgemagic/badge_animation/ani_diamond.dart';
import 'package:badgemagic/badge_animation/ani_broken_hearts.dart';
import 'package:badgemagic/badge_animation/ani_cupid.dart';
import 'package:badgemagic/badge_animation/ani_feet.dart';
import 'package:badgemagic/badge_animation/ani_fish.dart';
import 'package:badgemagic/badge_animation/ani_diagonal.dart';
import 'package:badgemagic/badge_animation/ani_emergency.dart';
import 'package:badgemagic/badge_animation/ani_beating_hearts.dart';
import 'package:badgemagic/badge_animation/ani_fireworks.dart';
import 'package:badgemagic/badge_animation/animation_abstract.dart';
import 'package:badgemagic/badge_effect/badge_effect_abstract.dart';
import 'package:badgemagic/badge_effect/flash_effect.dart';
import 'package:badgemagic/badge_effect/invert_led_effect.dart';
import 'package:badgemagic/badge_effect/marquee_effect.dart';
import 'package:badgemagic/constants.dart';
import 'package:material_ui/material_ui.dart';
import 'package:badgemagic/badge_animation/ani_equalizer.dart';
import 'package:badgemagic/badge_animation/ani_cycle.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:badgemagic/models/mode.dart';
import 'package:badgemagic/badge_animation/ani_gif.dart';
import 'package:badgemagic/others/custom_transfers/gif_transfer.dart';

Map<int, BadgeAnimation?> animationMap = {
  0: LeftAnimation(),
  1: RightAnimation(),
  2: UpAnimation(),
  3: DownAnimation(),
  4: FixedAnimation(),
  5: SplittingAnimation(),
  6: SnowFlakeAnimation(),
  7: PictureAnimation(),
  8: LaserAnimation(),
  9: PacmanClassicAnimation(),
  10: LeftChevronAnimation(),
  11: DiamondAnimation(),
  12: BrokenHeartsAnimation(),
  13: CupidAnimation(),
  14: FeetAnimation(),
  15: FishAnimation(),
  16: DiagonalAnimation(),
  17: EmergencyAnimation(),
  18: BeatingHeartsAnimation(),
  19: FireworksAnimation(),
  20: EqualizerAnimation(),
  21: CycleAnimation(),
};

Map<int, BadgeEffect> effectMap = {
  0: InvertLEDEffect(),
  1: FlashEffect(),
  2: MarqueeEffect(),
};

enum EffectType { flash, invert, marquee }

class AnimationBadgeProvider extends ChangeNotifier {
  bool _disposed = false;
  int _animationIndex = 0;
  int _animationSpeed = aniSpeedStrategy(0);
  Timer? _timer;

  List<List<bool>> _paintGrid =
      List.generate(11, (i) => List.generate(44, (j) => false));

  BadgeAnimation _currentAnimation = LeftAnimation();

  bool _isGif = false;
  List<List<List<bool>>>? _gifFrames;

  bool get isGifActive => _isGif;
  List<List<List<bool>>>? get gifFrames => _gifFrames;

  final Set<BadgeEffect?> _currentEffect = {};

  void playGif(List<List<List<bool>>> frames) {
    _gifFrames = frames;
    _isGif = true;
    _animationIndex = 0;
    _currentAnimation = GifBadgeAnimation(frames);
    _animationSpeed = 150000;
    _timer?.cancel();
    startTimer();
    notifyListeners();
  }

  void clearGif() {
    _isGif = false;
    _gifFrames = null;
  }

  List<List<bool>> getPaintGrid() => _paintGrid;

  bool isSpecialAnimationSelected() {
    int idx = getAnimationIndex() ?? 0;
    return [9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21].contains(idx);
  }

  void resetToTextAnimation() {
    setAnimationMode(LeftAnimation());
  }

  int _speedLevel = 1;

  /// Frame interval in microseconds for [speed] (1..8) in the current mode.
  int _durationFor(int speed) {
    int idx = getAnimationIndex() ?? 0;
    int newSpeed;
    if (idx == 9 ||
        idx == 10 ||
        idx == 11 ||
        idx == 12 ||
        idx == 20 ||
        idx == 21) {
      newSpeed = aniSpeedStrategy(speed - 1);
    } else {
      const int originalBase = 200000;
      const int minSpeed = 25000;
      newSpeed = originalBase - ((speed - 1) * (originalBase - minSpeed) ~/ 8);
    }
    return newSpeed;
  }

  void calculateDuration(int speed) {
    _speedLevel = speed;
    final newSpeed = _durationFor(speed);
    if (newSpeed != _animationSpeed) {
      _animationSpeed = newSpeed;
      _timer?.cancel();
      startTimer();
    }
  }

  List<List<bool>> _newGrid =
      List.generate(11, (i) => List.generate(44, (j) => false));

  List<List<bool>> getNewGrid() => _newGrid;

  void setNewGrid(List<List<bool>> grid) {
    _newGrid = grid;
    _animationIndex = 0;
    notifyListeners();
  }

  Set<BadgeEffect?> get getCurrentEffect => _currentEffect;

  /// Clears all currently active effects
  void clearAllEffects() {
    _currentEffect.clear();
    notifyListeners();
  }

  void addEffect(BadgeEffect? effect) {
    _currentEffect.add(effect);
    logger.i("Effect Added: $effect : $_currentEffect");
    notifyListeners();
  }

  void removeEffect(BadgeEffect? effect) {
    _currentEffect.remove(effect);
    notifyListeners();
  }

  bool isEffectActive(BadgeEffect? effect) {
    return _currentEffect.contains(effect);
  }

  void initializeAnimation() {
    if (_timer == null) {
      startTimer();
    }
  }

  void stopAnimation() {
    logger.d("Timer stopped  ${_timer?.tick.toString()}");
    _timer?.cancel();

    _animationIndex = 0;
  }

  void stopAllAnimations() {
    stopAnimation();
    clearGif();
    _currentAnimation = LeftAnimation();
    _paintGrid = List.generate(11, (i) => List.generate(44, (j) => false));
    _newGrid = List.generate(11, (i) => List.generate(44, (j) => false));
    logger.d("All animations stopped");
    notifyListeners();
  }

  Future<void> _releaseConnection(BleDevice? device) async {
    await stopLiveStreaming();
    if (device == null || device.deviceId.isEmpty) return;
    try {
      await UniversalBle.disconnect(device.deviceId);
    } catch (e) {
      logger.w('Could not disconnect the badge after closing the editor: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_releaseConnection(_ngDevice));
    _timer?.cancel();
    _cancelNgConnectionSubscription();
    _ngNotifySubscription?.cancel();
    _ngNotifySubscription = null;
    if (_frameAckCompleter != null && !_frameAckCompleter!.isCompleted) {
      _frameAckCompleter!.completeError("Provider disposed");
    }
    super.dispose();
  }

  void startTimer() {
    _timer =
        Timer.periodic(Duration(microseconds: _animationSpeed), (Timer timer) {
      renderGrid(getNewGrid());
      if (_currentAnimation is CupidAnimation) {
        int frameLimit =
            CupidAnimation.frameCount(_paintGrid[0].length, _paintGrid.length);
        _animationIndex = (_animationIndex + 1) % frameLimit;
      } else {
        _animationIndex++;
      }
    });
  }

  void setAnimationMode(BadgeAnimation? animation) {
    if (animation is! GifBadgeAnimation) {
      clearGif();
    }

    _animationIndex = 0;
    _currentAnimation = animation ?? LeftAnimation();
    // The frame interval depends on the mode, so work it out again.
    if (_currentAnimation is! GifBadgeAnimation) {
      _animationSpeed = _durationFor(_speedLevel);
    }
    _timer?.cancel();
    startTimer();
    notifyListeners();
    logger.i("Animation Mode set to: $_currentAnimation and timer restarted");
  }

  int? getAnimationIndex() {
    for (var animation in animationMap.entries) {
      if (animation.value != null && animation.value == _currentAnimation) {
        return animation.key;
      }
    }
    return null;
  }

  bool isAnimationActive(BadgeAnimation? badgeAnimation) {
    bool isActive = _currentAnimation == badgeAnimation;
    return isActive;
  }

  StreamSubscription<Uint8List>? _ngNotifySubscription;
  StreamSubscription<dynamic>? _ngConnectionSubscription;
  Completer<void>? _frameAckCompleter;

  bool _isNgConnected = false;
  bool get isNgConnected => _isNgConnected;

  String _ngDeviceName = "LED Badge Magic";
  String get ngDeviceName => _ngDeviceName;

  int _ngBrightness = 1;
  int get ngBrightness => _ngBrightness;

  DataTransferManager? _ngManager;
  DataTransferManager? get ngManager => _ngManager;

  BleDevice? _ngDevice;
  BleDevice? get ngDevice => _ngDevice;

  bool _isStreaming = false;
  bool get isStreaming => _isStreaming;

  void _cancelNgConnectionSubscription() {
    _ngConnectionSubscription?.cancel();
    _ngConnectionSubscription = null;
  }

  void _handleUnexpectedNgDisconnect() {
    logger.w("Next-Gen device disconnected unexpectedly.");
    _cancelNgConnectionSubscription();

    _ngNotifySubscription?.cancel();
    _ngNotifySubscription = null;

    if (_frameAckCompleter != null && !_frameAckCompleter!.isCompleted) {
      _frameAckCompleter!.completeError("Device disconnected");
    }

    _isStreaming = false;
    _isNgConnected = false;
    _ngManager = null;
    _ngDevice = null;

    notifyListeners();
  }

  void setNgConnected(bool connected,
      {DataTransferManager? manager, BleDevice? device}) {
    if (_disposed) {
      // The transfer dialog can finish after the editor has closed.
      if (connected) unawaited(_releaseConnection(device));
      return;
    }
    if (!connected) {
      _cancelNgConnectionSubscription();
      _ngNotifySubscription?.cancel();
      _ngNotifySubscription = null;
      if (_frameAckCompleter != null && !_frameAckCompleter!.isCompleted) {
        _frameAckCompleter!.completeError("Connection closed");
      }
      _isStreaming = false;
      _isNgConnected = false;
      _ngManager = null;
      _ngDevice = null;
      notifyListeners();
      return;
    }

    _isNgConnected = true;
    _ngManager = manager;
    _ngDevice = device;
    if (device != null && device.name != null && device.name!.isNotEmpty) {
      _ngDeviceName = device.name!;
    }

    _cancelNgConnectionSubscription();

    if (device != null && device.deviceId.isNotEmpty) {
      _ngConnectionSubscription =
          UniversalBle.connectionStream(device.deviceId).listen(
        (event) {
          final bool isDisconnected =
              (event == false) || (event.toString().contains('disconnected'));

          if (isDisconnected) {
            _handleUnexpectedNgDisconnect();
          }
        },
        onError: (e) {
          logger.w("Error on connection stream: $e");
          _handleUnexpectedNgDisconnect();
        },
      );
    }

    notifyListeners();
  }

  void setNgDeviceName(String newName) {
    _ngDeviceName = newName;
    notifyListeners();
  }

  void setNgBrightness(int level) {
    _ngBrightness = level;
    notifyListeners();
  }

  void badgeAnimation(
      String message, Converters converters, bool isInverted) async {
    if (message.isNotEmpty) {
      clearGif();
    } else if (_isGif) {
      return;
    }
    bool isSpecial = isSpecialAnimationSelected();
    if (message.isEmpty && !isSpecial) {
      stopAllAnimations();
      return;
    }
    if (_timer == null || !_timer!.isActive) {
      startTimer();
    }
    List<String> hexString = await converters.messageTohex(message, isInverted);
    if (_disposed) return;
    List<List<bool>> binaryArray = hexStringToBool(hexString.join());
    setNewGrid(binaryArray);
  }

  void renderGrid(List<List<bool>> newGrid) {
    int badgeWidth = _paintGrid[0].length;
    int badgeHeight = _paintGrid.length;

    var canvas = List.generate(
        badgeHeight, (i) => List.generate(badgeWidth, (j) => false));

    _currentAnimation.processAnimation(
        badgeHeight, badgeWidth, _animationIndex, newGrid, canvas);

    for (var effect in _currentEffect) {
      effect?.processEffect(_animationIndex, canvas, badgeHeight, badgeWidth);
    }

    _paintGrid = canvas;
    notifyListeners();
  }

  /// Handles animation transfer selection logic for the current animation index.
  Future<CompletedState?> handleAnimationTransfer({
    required BadgeMessageProvider badgeData,
    required InlineImageProvider inlineImageProvider,
    required SpeedDialProvider speedDialProvider,
    required bool flash,
    required bool marquee,
    required bool invert,
    required BuildContext context,
  }) async {
    final int selectedSpeed = speedDialProvider.getOuterValue();
    CompletedState? transferResult;
    Future<void> sink(DataTransferManager manager) =>
        badgeData.transferData(manager, context: context);

    if (isGifActive) {
      await customTransferGifAnimation(sink, _gifFrames!, selectedSpeed);
      return null;
    }
    final int aniIndex = getAnimationIndex() ?? 0;
    if (aniIndex == 9) {
      await transferPacmanAnimation(badgeData, selectedSpeed, sink: sink);
    } else if (aniIndex == 10) {
      await transferChevronAnimation(badgeData, selectedSpeed, sink: sink);
    } else if (aniIndex == 11) {
      await transferDiamondAnimation(badgeData, selectedSpeed, sink: sink);
    } else if (aniIndex == 12) {
      await transferBrokenHeartsAnimation(badgeData, selectedSpeed, sink: sink);
    } else if (aniIndex == 13) {
      await transferCupidAnimation(badgeData, selectedSpeed, sink: sink);
      setAnimationMode(CupidAnimation());
      _animationIndex = 0;
      if (_timer == null || !_timer!.isActive) startTimer();
    } else if (aniIndex == 14) {
      await transferFeetAnimation(badgeData, selectedSpeed, sink: sink);
    } else if (aniIndex == 15) {
      await transferFishAnimation(badgeData, selectedSpeed, sink: sink);
    } else if (aniIndex == 16) {
      await transferDiagonalAnimation(badgeData, selectedSpeed, sink: sink);
    } else if (aniIndex == 17) {
      await transferEmergencyAnimation(badgeData, selectedSpeed, sink: sink);
    } else if (aniIndex == 18) {
      await transferBeatingHeartsAnimation(badgeData, selectedSpeed,
          sink: sink);
    } else if (aniIndex == 19) {
      await transferFireworksAnimation(badgeData, selectedSpeed, sink: sink);
    } else if (aniIndex == 20) {
      await transferEqualizerAnimation(badgeData, selectedSpeed, sink: sink);
    } else if (aniIndex == 21) {
      await transferCycleAnimation(badgeData, selectedSpeed, sink: sink);
    } else {
      transferResult = await badgeData.checkAndTransfer(
        inlineImageProvider.getController().text,
        flash,
        marquee,
        invert,
        selectedSpeed,
        modeValueMap[aniIndex],
        null,
        false,
        context,
      );
    }
    return transferResult;
  }

  Future<void> sendDirectLegacyUpdate({
    required String text,
    required dynamic badgeData,
    required bool flash,
    required bool marquee,
    required bool invert,
    required int speed,
  }) async {
    if (!_isNgConnected || _ngDevice == null) return;

    final String? deviceId = _ngDevice?.deviceId;

    try {
      final data = await badgeData.generateData(
        text,
        flash,
        marquee,
        invert,
        speedMap[speed],
        animationMap[getAnimationIndex() ?? 0],
        null,
      );

      final DataTransferManager temporaryManager = DataTransferManager(data);
      List<List<int>> dataChunks = await temporaryManager.generateDataChunk();

      logger.d(
          "Next-Gen Channel: Starting writing legacy packets on active link");

      for (List<int> chunk in dataChunks) {
        if (!_isNgConnected) break;
        await UniversalBle.write(
          deviceId!,
          serviceUuid, // 0xFEE0
          characteristicUuid, // 0xFEE1
          Uint8List.fromList(chunk),
          withoutResponse: false,
        );
        await Future.delayed(const Duration(milliseconds: 50));
      }

      logger.i("Next-Gen Channel: Badge updated successfully via direct flow!");
    } catch (e) {
      logger.e("Error during direct Next-Gen update: $e");
    }
  }

  Uint8List encodeGridToNgFrame(List<List<bool>> grid) {
    final Uint8List packet = Uint8List(89);
    packet[0] = 0x03;

    final int rows = grid.length; // 11
    final int cols = grid[0].length; // 44

    for (int c = 0; c < cols; c++) {
      int columnWord = 0;
      for (int r = 0; r < rows; r++) {
        if (grid[r][c]) {
          columnWord |= (1 << r);
        }
      }

      int byteOffset = 1 + (c * 2);
      packet[byteOffset] = columnWord & 0xFF; // LSB
      packet[byteOffset + 1] = (columnWord >> 8) & 0xFF; // MSB
    }

    return packet;
  }

  /// Starts the real-time streaming session on the badge
  Future<void> startLiveStreaming() async {
    if (!_isNgConnected || _ngDevice == null || _isStreaming) return;

    final String? deviceId = _ngDevice?.deviceId;
    _isStreaming = true;
    notifyListeners();

    try {
      await UniversalBle.subscribeNotifications(
          deviceId!, ngServiceUuid, ngNotifyCharUuid);

      if (!_isStreaming || _disposed) {
        await UniversalBle.unsubscribe(
            deviceId, ngServiceUuid, ngNotifyCharUuid);
        return;
      }
      _ngNotifySubscription =
          UniversalBle.characteristicValueStream(deviceId, ngNotifyCharUuid)
              .listen(
        (Uint8List value) {
          if (value.isNotEmpty && value[0] == 0x00) {
            if (_frameAckCompleter != null &&
                !_frameAckCompleter!.isCompleted) {
              _frameAckCompleter!.complete();
            }
          } else if (value.isNotEmpty) {
            logger.w(
                "Next-Gen Badge returned an error or warning code: 0x${value[0].toRadixString(16)}");
          }
        },
      );

      await UniversalBle.write(
        deviceId,
        ngServiceUuid,
        ngWriteCharUuid,
        Uint8List.fromList(NgCommand.enterStreaming()),
        withoutResponse: false,
      );

      logger.i("Live Streaming mode activated on the badge.");

      _runStreamingLoop();
    } catch (e) {
      logger.e("Unable to activate Live Streaming: $e");
      stopLiveStreaming();
    }
  }

  /// Internal asynchronous loop throttled at ~25-30 FPS with GATT backpressure control
  void _runStreamingLoop() async {
    final String? deviceId = _ngDevice?.deviceId;
    final Duration frameDuration = const Duration(milliseconds: 40);

    while (_isStreaming && _isNgConnected) {
      final DateTime frameStartTime = DateTime.now();
      _frameAckCompleter = Completer<void>();

      try {
        final Uint8List framePayload = encodeGridToNgFrame(_paintGrid);

        await UniversalBle.write(
          deviceId!,
          ngServiceUuid,
          ngWriteCharUuid,
          framePayload,
          withoutResponse: false,
        );

        await _frameAckCompleter!.future
            .timeout(const Duration(milliseconds: 150));
      } catch (e) {
        if (!_isStreaming || !_isNgConnected) break;
        logger.w("Slow frame or missed notification timeout: $e");
      }

      final Duration elapsed = DateTime.now().difference(frameStartTime);
      if (elapsed < frameDuration) {
        await Future.delayed(frameDuration - elapsed);
      }
    }
  }

  /// Safely deactivates streaming and restores the badge memory
  Future<void> stopLiveStreaming() async {
    if (!_isStreaming) return;
    _isStreaming = false;

    _ngNotifySubscription?.cancel();
    _ngNotifySubscription = null;

    if (_frameAckCompleter != null && !_frameAckCompleter!.isCompleted) {
      _frameAckCompleter!.completeError("Live streaming stopped");
    }

    if (_ngDevice != null && _isNgConnected) {
      try {
        await UniversalBle.write(
          _ngDevice!.deviceId,
          ngServiceUuid,
          ngWriteCharUuid,
          Uint8List.fromList(NgCommand.leaveStreaming()),
          withoutResponse: false,
        );

        await UniversalBle.unsubscribe(
            _ngDevice!.deviceId, ngServiceUuid, ngNotifyCharUuid);
        logger.i(
            "Live Streaming stopped. The badge has returned to standard mode.");
      } catch (e) {
        logger.e("Error during streaming channel deactivation: $e");
      }
    }
    if (!_disposed) notifyListeners();
  }

  Future<List<int>?> generateLegacyPayload({
    required String text,
    required bool flash,
    required bool marquee,
    required bool invert,
    required int speed,
    required BadgeMessageProvider badgeData,
  }) async {
    if (text.trim().isEmpty) return null;

    try {
      final dataObj = await badgeData.generateData(
        text,
        flash,
        marquee,
        invert,
        speedMap[speed],
        _currentAnimation == LeftAnimation()
            ? Mode.left
            : modeValueMap[getAnimationIndex() ?? 0],
        null,
      );

      final transferManager = DataTransferManager(dataObj);

      final List<List<int>> chunks = await transferManager.generateDataChunk();

      if (chunks.isEmpty) {
        debugPrint("Error: Native converter returned empty chunks.");
        return null;
      }

      final List<int> flatPayload = chunks.expand((chunk) => chunk).toList();

      debugPrint(
          "USB payload generated via native converter. Size: ${flatPayload.length} bytes.");
      return flatPayload;
    } catch (e, stack) {
      debugPrint(
          "Error during payload generation with native converter: $e\n$stack");
      return null;
    }
  }

  Future<List<int>?> generateAnimationUsbPayload(
    BadgeMessageProvider badgeData,
    int speedLevel,
  ) async {
    List<int>? payload;
    Future<void> capture(DataTransferManager manager) async {
      final chunks = await manager.generateDataChunk();
      if (chunks.isNotEmpty) {
        payload = chunks.expand((chunk) => chunk).toList();
      }
    }

    if (isGifActive && _gifFrames != null) {
      await transferGifAnimation(badgeData, _gifFrames!, speedLevel,
          sink: capture, skipAdapterCheck: true);
      return payload;
    }

    final int aniIndex = getAnimationIndex() ?? 0;
    switch (aniIndex) {
      case 9:
        await transferPacmanAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 10:
        await transferChevronAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 11:
        await transferDiamondAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 12:
        await transferBrokenHeartsAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 13:
        await transferCupidAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 14:
        await transferFeetAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 15:
        await transferFishAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 16:
        await transferDiagonalAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 17:
        await transferEmergencyAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 18:
        await transferBeatingHeartsAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 19:
        await transferFireworksAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 20:
        await transferEqualizerAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      case 21:
        await transferCycleAnimation(badgeData, speedLevel,
            sink: capture, skipAdapterCheck: true);
        break;
      default:
        return null;
    }
    return payload;
  }
}
