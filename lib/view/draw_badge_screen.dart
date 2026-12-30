import 'dart:async';
import 'dart:io';

import 'package:badgemagic/others/clipart_agent.dart';
import 'package:badgemagic/others/clipart_log.dart';
import 'package:badgemagic/others/clipart_prompt.dart';
import 'package:badgemagic/others/converters.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/others/toast_utils.dart';
import 'package:badgemagic/constants.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:badgemagic/providers/clipart_model_download.dart';
import 'package:badgemagic/providers/draw_badge_provider.dart';
import 'package:badgemagic/view/widgets/clipart_prompt_bar.dart';
import 'package:badgemagic/view/widgets/common_scaffold_widget.dart';
import 'package:badgemagic/view/widgets/draw_badge.dart';
import 'package:badgemagic/view/widgets/draw_shape_options_bar.dart';
import 'package:badgemagic/view/widgets/draw_tool_button.dart';
import 'package:badgemagic/view/widgets/save_clipart_name_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../providers/image_converter_provider.dart';
import '../utils/image_crop_screen.dart';

class DrawBadge extends StatefulWidget {
  final String? filename;
  final bool? isSavedCard;
  final bool? isSavedClipart;
  final List<List<int>>? badgeGrid;

  const DrawBadge({
    super.key,
    this.filename,
    this.isSavedCard = false,
    this.isSavedClipart = false,
    this.badgeGrid,
  });

  @override
  State<DrawBadge> createState() => _DrawBadgeState();
}

bool isDesktop =
    kIsWeb || Platform.isWindows || Platform.isMacOS || Platform.isLinux;

enum _PromptStage { idle, thinking, painting, review, partial }

class _DrawBadgeState extends State<DrawBadge> {
  final drawToggle = DrawBadgeProvider();
  final _prompt = TextEditingController();
  late final _model = GetIt.instance.get<ClipartModelDownload>();
  final _agent = ClipartAgent();
  Timer? _deadline;
  ClipartInference? _inference;
  _PromptStage _stage = _PromptStage.idle;
  int _request = 0;
  bool _pixelTools = false;
  bool get _previewing => _stage != _PromptStage.idle;
  bool get _reviewing =>
      _stage == _PromptStage.review || _stage == _PromptStage.partial;
  bool get _showPrompt =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      widget.isSavedCard != true &&
      GetIt.instance.isRegistered<ClipartInference>();
  bool _showShapeOptions = false;

  final l10n = GetIt.instance.get<LocalizationService>().l10n;

  @override
  void initState() {
    super.initState();
    if (_showPrompt) _model.addListener(_onModelChanged);
    final grid = widget.badgeGrid;
    if (grid != null) {
      drawToggle.updateDrawViewGrid(
          grid.map((row) => row.map((e) => e == 1).toList()).toList());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _setLandscapeOrientation();
  }

  @override
  void dispose() {
    _deadline?.cancel();
    if (_showPrompt) _model.removeListener(_onModelChanged);
    _releaseInference();
    _prompt.dispose();
    drawToggle.dispose();
    _resetPortraitOrientation();
    super.dispose();
  }

  void _onModelChanged() {
    if (_model.status != ModelStatus.ready) {
      _finishPreview();
      _releaseInference();
    }
  }

  void _releaseInference() {
    final session = _inference;
    _inference = null;
    if (session != null) {
      unawaited(session.dispose().catchError((Object error, StackTrace stack) {
        ClipartLog.error('release', error, stack);
      }));
    }
  }

  Future<void> _submitPrompt() async {
    final text = _prompt.text.trim();
    final path = _model.modelPath;
    if (_previewing ||
        text.isEmpty ||
        drawToggle.strokeInProgress ||
        path == null) {
      ClipartLog.trace('ignored submit stage=${_stage.name} '
          'model=${_model.status.name} empty=${text.isEmpty} '
          'manualStroke=${drawToggle.strokeInProgress}');
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    final messenger = ScaffoldMessenger.of(context)..removeCurrentSnackBar();
    final id = ++_request;
    bool current() => mounted && id == _request;
    void trace(String message) => ClipartLog.trace('request=$id $message');
    var phase = 'prepare';
    void interrupted(Object error, [StackTrace? stack]) {
      if (!current()) return;
      ClipartLog.error('request=$id phase=$phase', error, stack);
      if (drawToggle.hasPendingPreview) {
        _stopGeneration();
        setState(() => _stage = _PromptStage.partial);
        return;
      }
      _finishPreview();
      final message = error is FormatException
          ? l10n.clipartPromptUnchanged
          : l10n.clipartInferenceFailed;
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }

    trace('start');
    setState(() => _stage = _PromptStage.thinking);
    _deadline = Timer(const Duration(minutes: 2), () {
      interrupted(TimeoutException('Two-minute drawing limit reached'));
    });
    try {
      var wholeScene = false;
      final actions = _agent.draw(
        text,
        pixelTools: _pixelTools,
        trace: kDebugMode ? trace : null,
        snapshot: drawToggle.getDrawViewGrid,
        onToolError: (error, stack) =>
            ClipartLog.error('request=$id phase=resolve', error, stack),
        generate: (prompt) async {
          if (!current()) throw StateError('Request cancelled');
          phase = 'inference';
          setState(() => _stage = _PromptStage.thinking);
          final session = _inference ??= GetIt.instance.get<ClipartInference>();
          final reply = await session.generate(path, prompt);
          if (!current()) throw StateError('Request cancelled');
          wholeScene = reply.scene != null;
          phase = 'resolve';
          // The engine is idle again, even if the answer is a no-op.
          _stage = _PromptStage.painting;
          return reply;
        },
      );
      await for (final changes in actions) {
        if (!current()) return;
        phase = 'paint';
        if (wholeScene) {
          drawToggle.applyPreviewDelta(changes);
          continue;
        }
        setState(() => _stage = _PromptStage.painting);
        final edits = changes.toList();
        final batch = (edits.length / 60).ceil();
        var painted = 0;
        for (var i = 0; i < edits.length; i += batch) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          if (!current()) return;
          final pixels = edits.skip(i).take(batch);
          if (drawToggle.applyPreviewDelta(pixels)) painted += pixels.length;
        }
        trace('painted=$painted');
        phase = 'resolve';
      }
      if (!current()) return;
      if (drawToggle.hasPendingPreview) {
        _stopGeneration();
        trace('preview ready');
        setState(() => _stage = _agent.hasPartialPreview
            ? _PromptStage.partial
            : _PromptStage.review);
      } else {
        trace('no preview');
        _finishPreview();
        messenger
            .showSnackBar(SnackBar(content: Text(l10n.clipartPromptUnchanged)));
      }
    } catch (error, stack) {
      if (!mounted || id != _request) {
        trace('discarded after cancellation: ${error.runtimeType}');
        return;
      }
      interrupted(error, stack);
    }
  }

  void _stopGeneration() {
    _request++;
    if (_stage == _PromptStage.thinking) _releaseInference();
    _deadline?.cancel();
    _deadline = null;
  }

  void _finishPreview({bool keep = false}) {
    if (!_previewing || (keep && !_reviewing)) return;
    ClipartLog.trace(
        'request=$_request ${keep ? 'keep' : 'discard'} stage=${_stage.name}');
    _stopGeneration();
    if (keep) {
      drawToggle.commitGridUpdate();
      _agent.remember(drawToggle.getDrawViewGrid());
      _prompt.clear();
    } else {
      drawToggle.cancelPreview();
    }
    setState(() => _stage = _PromptStage.idle);
  }

  void _resetPortraitOrientation() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  void _setLandscapeOrientation() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeRight,
      DeviceOrientation.landscapeLeft,
    ]);
  }

  bool _isBadgeGridEmpty(List<List<int>> grid) {
    return grid.every((row) => row.every((cell) => cell == 0));
  }

  Future<void> _saveBadge(FileHelper fileHelper) async {
    List<List<int>> badgeGrid = drawToggle
        .getDrawViewGrid()
        .map((e) => e.map((e) => e ? 1 : 0).toList())
        .toList();

    if (_isBadgeGridEmpty(badgeGrid)) {
      ToastUtils().showToast(l10n.pleaseSelectClipart);
      return;
    }

    List<String> hexString = Converters.convertBitmapToLEDHex(badgeGrid, false);

    if (widget.isSavedCard!) {
      await fileHelper.updateBadgeText(widget.filename!, hexString);
    } else if (widget.isSavedClipart!) {
      await fileHelper.updateClipart(widget.filename!, badgeGrid);
    } else {
      if (!mounted) return;
      String? customName = await showSaveClipartNameDialog(context);

      if (customName == null || customName.isEmpty) {
        return;
      }

      await fileHelper.saveImageWithName(
          drawToggle.getDrawViewGrid(), customName);
    }

    await fileHelper.generateClipartCache();
    ToastUtils().showToast(l10n.clipartSavedSuccessfully);
  }

  Future<void> _importImage() async {
    final imageBytes = await ImageToBadgeConverter.pickImageBytes();
    if (imageBytes == null) return;

    if (!mounted) return;
    final croppedBytes = await showImageCropScreen(
      context,
      imageBytes,
      aspectRatio: 44 / 11,
    );
    if (croppedBytes == null) return;

    final convertedGrid =
        ImageToBadgeConverter.convertBytesToGrid(croppedBytes);

    if (convertedGrid != null) {
      setState(() {
        drawToggle.updateDrawViewGrid(convertedGrid);
      });
      ToastUtils().showToast(l10n.imageImportedSuccessfully);
    }
  }

  @override
  Widget build(BuildContext context) {
    FileHelper fileHelper = FileHelper();
    final l10n = GetIt.instance.get<LocalizationService>().l10n;

    final clipartPrompt = _showPrompt;
    final canvas = PopScope(
      canPop: !_previewing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _previewing) _finishPreview();
      },
      child: IgnorePointer(
        ignoring: _previewing,
        child: BMBadge(provider: drawToggle),
      ),
    );
    return CommonScaffold(
      index: 1,
      resizeToAvoidBottomInset: false,
      title: l10n.appTitle,
      titleWidget: clipartPrompt
          ? ClipartPromptBar(
              controller: _prompt,
              pixelTools: _pixelTools,
              onModeChanged: (value) => setState(() => _pixelTools = value),
              onSubmit: _previewing ? null : _submitPrompt,
            )
          : null,
      body: LayoutBuilder(
        builder: (context, constraints) {
          double width = constraints.maxWidth;

          double buttonTextSize = (width * 0.012).clamp(9.0, 14.0);
          double iconSize = (width * 0.025).clamp(18.0, 26.0);

          return Column(
            key: const Key(drawBadgeScreen),
            children: [
              if (!clipartPrompt) const SizedBox(height: 8),
              isDesktop
                  ? Expanded(
                      flex: 8,
                      child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          child: Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 8.0),
                            child: SizedBox(
                              width: double.infinity,
                              child: AspectRatio(
                                aspectRatio: 44 / 13,
                                child: canvas,
                              ),
                            ),
                          )))
                  : Expanded(
                      flex: 6,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8.0),
                        child: canvas,
                      ),
                    ),
              if (!clipartPrompt) const SizedBox(height: 12),
              if (_previewing)
                ClipartPreviewActions(
                  thinking: _stage == _PromptStage.thinking,
                  partial: _stage == _PromptStage.partial,
                  onCancel: _finishPreview,
                  onKeep: _reviewing ? () => _finishPreview(keep: true) : null,
                )
              else
                Container(
                  constraints: clipartPrompt
                      ? const BoxConstraints(maxWidth: 548)
                      : null,
                  padding:
                      EdgeInsets.symmetric(horizontal: clipartPrompt ? 4 : 20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      Expanded(
                        child: DrawToolButton(
                          icon: Icons.edit,
                          label: l10n.draw,
                          tint: drawToggle.isDrawing
                              ? colorPrimary
                              : colorOnSurface,
                          iconSize: iconSize,
                          fontSize: buttonTextSize,
                          onPressed: () => setState(() {
                            drawToggle.toggleIsDrawing(true);
                          }),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: DrawToolButton(
                          iconAsset: 'assets/icons/eraser.svg',
                          label: l10n.erase,
                          tint: !drawToggle.isDrawing
                              ? colorPrimary
                              : colorOnSurface,
                          iconSize: iconSize,
                          fontSize: buttonTextSize,
                          onPressed: () => setState(() {
                            drawToggle.toggleIsDrawing(false);
                          }),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: DrawToolButton(
                          icon: Icons.refresh,
                          label: l10n.reset,
                          tint: colorOnSurface,
                          iconSize: iconSize,
                          fontSize: buttonTextSize,
                          onPressed: () => setState(() {
                            drawToggle.resetDrawViewGrid();
                          }),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: DrawToolButton(
                          icon: Icons.save,
                          label: l10n.save,
                          tint: colorOnSurface,
                          iconSize: iconSize,
                          fontSize: buttonTextSize,
                          onPressed: () => _saveBadge(fileHelper),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: DrawToolButton(
                          icon: Icons.image,
                          label: l10n.import,
                          tint: colorOnSurface,
                          iconSize: iconSize,
                          fontSize: buttonTextSize,
                          onPressed: _importImage,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: DrawToolButton(
                          icon: Icons.category,
                          label: l10n.shapes,
                          tint:
                              _showShapeOptions ? colorPrimary : colorOnSurface,
                          iconSize: iconSize,
                          fontSize: buttonTextSize,
                          onPressed: () => setState(() {
                            _showShapeOptions = !_showShapeOptions;
                            if (!_showShapeOptions) {
                              drawToggle.setShape(DrawShape.freehand);
                            }
                          }),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: AnimatedBuilder(
                          animation: drawToggle,
                          builder: (context, _) {
                            final bool canUndo = drawToggle.canUndo;
                            return DrawToolButton(
                              icon: Icons.undo,
                              label: l10n.undo,
                              tint: canUndo ? colorOnSurface : colorDisabled,
                              iconSize: iconSize,
                              fontSize: buttonTextSize,
                              onPressed:
                                  canUndo ? () => drawToggle.undo() : null,
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: AnimatedBuilder(
                          animation: drawToggle,
                          builder: (context, _) {
                            final bool canRedo = drawToggle.canRedo;
                            return DrawToolButton(
                              icon: Icons.redo,
                              label: l10n.redo,
                              tint: canRedo ? colorOnSurface : colorDisabled,
                              iconSize: iconSize,
                              fontSize: buttonTextSize,
                              onPressed: canRedo ? drawToggle.redo : null,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              if (!clipartPrompt) const SizedBox(height: 12),
              if (_showShapeOptions && !_previewing)
                DrawShapeOptionsBar(
                  selectedShape: drawToggle.selectedShape,
                  onSelect: (shape) => setState(() {
                    drawToggle.setShape(shape);
                  }),
                  iconSize: iconSize,
                  fontSize: buttonTextSize,
                ),
              if (!clipartPrompt) const SizedBox(height: 8),
            ],
          );
        },
      ),
    );
  }
}
