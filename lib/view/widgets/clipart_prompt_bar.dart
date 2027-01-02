import 'package:badgemagic/constants.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/clipart_model_download.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:badgemagic/theme/app_radius.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class ClipartPromptBar extends StatelessWidget {
  const ClipartPromptBar(
      {super.key,
      required this.controller,
      required this.pixelTools,
      required this.onModeChanged,
      this.onSubmit});

  final TextEditingController controller;
  final bool pixelTools;
  final ValueChanged<bool> onModeChanged;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final model = getIt<ClipartModelDownload>();
    final l10n = getIt<LocalizationService>().l10n;
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final status = model.status;
        final downloading = status == ModelStatus.downloading;
        final verifying = status == ModelStatus.verifying;
        final ready = status == ModelStatus.ready;
        final busy =
            status == ModelStatus.checking || status == ModelStatus.cancelling;
        final checked = downloading ||
            verifying ||
            ready ||
            status == ModelStatus.removalFailed;
        final label =
            checked ? l10n.removeClipartModel : l10n.activateClipartModel;
        final title = switch (status) {
          ModelStatus.failed => l10n.clipartModelFailed,
          ModelStatus.removalFailed => l10n.clipartModelRemovalFailed,
          ModelStatus.downloading =>
            '${l10n.drawClipart} · ${(model.progress * 100).floor()}%',
          ModelStatus.verifying => l10n.verifyingClipartModel,
          _ => l10n.drawClipart,
        };

        final control = MergeSemantics(
          child: InkWell(
            onTap: busy ? null : () => model.setEnabled(!checked),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: checked,
                  activeColor: colorOnPrimary,
                  checkColor: colorPrimary,
                  side: const BorderSide(color: colorOnPrimary, width: 2),
                  onChanged: busy ? null : (v) => model.setEnabled(v!),
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: const TextStyle(
                              fontSize: 14, color: colorOnPrimary),
                        ),
                      ),
                      if (downloading || verifying) ...[
                        const SizedBox(height: 5),
                        ExcludeSemantics(
                          child: LinearProgressIndicator(
                            value: verifying ? null : model.progress,
                            color: colorOnPrimary,
                            backgroundColor: colorPrimaryDark,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
        return LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              if (!ready)
                Expanded(
                  child: Text(title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: colorOnPrimary)),
                )
              else
                Expanded(
                  child: TextField(
                    controller: controller,
                    readOnly: onSubmit == null,
                    maxLines: 1,
                    inputFormatters: [LengthLimitingTextInputFormatter(240)],
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSubmit?.call(),
                    style: const TextStyle(fontSize: 15, color: colorOnSurface),
                    cursorColor: colorPrimary,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: colorSurface,
                      prefixIcon: PopupMenuButton<bool>(
                        enabled: onSubmit != null,
                        tooltip: l10n.clipartMode,
                        initialValue: pixelTools,
                        onSelected: onModeChanged,
                        icon: Icon(pixelTools
                            ? Icons.edit_outlined
                            : Icons.image_outlined),
                        itemBuilder: (_) => [
                          CheckedPopupMenuItem(
                              value: false,
                              checked: !pixelTools,
                              child: Text(l10n.drawClipart)),
                          CheckedPopupMenuItem(
                              value: true,
                              checked: pixelTools,
                              child: Text(l10n.clipartPixels)),
                        ],
                      ),
                      hintText: pixelTools
                          ? l10n.clipartPixels
                          : l10n.clipartPromptHint,
                      hintStyle: const TextStyle(color: colorNeutralDark),
                      suffixIcon: onSubmit != null
                          ? ValueListenableBuilder(
                              valueListenable: controller,
                              builder: (_, value, __) => IconButton(
                                tooltip: l10n.send,
                                icon: const Icon(Icons.send_rounded),
                                color: colorPrimary,
                                onPressed:
                                    value.text.trim().isEmpty ? null : onSubmit,
                              ),
                            )
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppRadius.medium),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              if (model.canRemoveIncomplete)
                IconButton(
                  tooltip: l10n.removeClipartModel,
                  onPressed: () => model.setEnabled(false),
                  icon: const Icon(Icons.delete_outline, color: colorOnPrimary),
                ),
              SizedBox(
                width: checked
                    ? (constraints.maxWidth / 2).clamp(0.0, 208.0)
                    : (constraints.maxWidth * .6).clamp(0.0, 306.0),
                child: control,
              ),
            ],
          ),
        );
      },
    );
  }
}

class ClipartPreviewActions extends StatelessWidget {
  const ClipartPreviewActions(
      {super.key,
      required this.onCancel,
      required this.thinking,
      this.partial = false,
      this.onKeep});

  final bool thinking;
  final bool partial;
  final VoidCallback onCancel;
  final VoidCallback? onKeep;

  @override
  Widget build(BuildContext context) {
    final l10n = getIt<LocalizationService>().l10n;
    final painting = onKeep == null;
    final previewLabel = partial ? l10n.clipartPartialPreview : l10n.preview;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (painting)
          const SizedBox.square(
            dimension: 18,
            child:
                CircularProgressIndicator(strokeWidth: 2, color: colorPrimary),
          )
        else
          const Icon(Icons.visibility_outlined, size: 20),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
              thinking
                  ? l10n.clipartThinking
                  : painting
                      ? l10n.clipartPainting
                      : previewLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: 16),
        TextButton.icon(
          icon: Icon(painting ? Icons.stop_rounded : Icons.close),
          label: Text(painting ? l10n.clipartStop : l10n.cancel),
          style: TextButton.styleFrom(foregroundColor: colorPrimary),
          onPressed: onCancel,
        ),
        if (!painting)
          FilledButton.icon(
            icon: const Icon(Icons.check),
            label: Text(l10n.clipartKeep),
            style: FilledButton.styleFrom(backgroundColor: colorPrimary),
            onPressed: onKeep,
          ),
      ],
    );
  }
}
