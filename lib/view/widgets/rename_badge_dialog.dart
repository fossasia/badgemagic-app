import 'package:badgemagic/providers/saved_badge_provider.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/constants.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/theme/app_radius.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get_it/get_it.dart';

class RenameBadgeDialog extends StatefulWidget {
  final String currentFilename;
  final MapEntry<String, Map<String, dynamic>> badgeData;
  final Future<void> Function(MapEntry<String, Map<String, dynamic>>)
      refreshBadgesCallback;

  const RenameBadgeDialog({
    super.key,
    required this.currentFilename,
    required this.badgeData,
    required this.refreshBadgesCallback,
  });

  @override
  State<RenameBadgeDialog> createState() => _RenameBadgeDialogState();
}

class _RenameBadgeDialogState extends State<RenameBadgeDialog> {
  late final TextEditingController _nameController;
  String? _errorText;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    final currentName = widget.currentFilename.endsWith('.json')
        ? widget.currentFilename.substring(0, widget.currentFilename.length - 5)
        : widget.currentFilename;
    _nameController = TextEditingController(text: currentName);
    _nameController.selection =
        TextSelection(baseOffset: 0, extentOffset: currentName.length);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _onRename() async {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    final newName = _nameController.text.trim();

    if (!SavedBadgeProvider.isValidBadgeName(newName)) {
      setState(() => _errorText =
          newName.isEmpty ? l10n.badgeNameEmpty : l10n.pleaseEnterNewBadgeName);
      return;
    }

    final currentName = widget.currentFilename.endsWith('.json')
        ? widget.currentFilename.substring(0, widget.currentFilename.length - 5)
        : widget.currentFilename;
    if (newName == currentName) {
      Navigator.of(context).pop();
      return;
    }

    setState(() {
      _errorText = null;
      _isLoading = true;
    });

    final success =
        await FileHelper().renameBadge(widget.currentFilename, newName);
    if (!mounted) return;
    if (success) {
      final updatedEntry = MapEntry('$newName.json', widget.badgeData.value);
      await widget.refreshBadgesCallback(updatedEntry);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            GetIt.instance
                .get<LocalizationService>()
                .l10n
                .badgeRenamedSuccessfully,
          ),
        ),
      );
      Navigator.of(context).pop();
    } else {
      var error = l10n.couldNotRenameBadge;
      try {
        final duplicate = await SavedBadgeProvider.matchingBadgeName(newName,
            excluding: widget.currentFilename);
        if (duplicate != null) error = l10n.badgeAlreadyExists;
      } catch (_) {
        // Keep the rename error if the directory itself is unavailable.
      }
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorText = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.small.r),
      ),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
        width: 300.w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.renameBadge,
              style: TextStyle(
                fontSize: 20.sp,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 12.h),
            Text(
              l10n.newName,
              style: TextStyle(
                fontWeight: FontWeight.w400,
                color: colorPrimary,
                fontSize: 13.sp,
              ),
            ),
            SizedBox(height: 6.h),
            TextField(
              controller: _nameController,
              autofocus: true,
              maxLength: 200,
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
              decoration: InputDecoration(
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: colorPrimary),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: colorPrimary, width: 2),
                ),
              ),
            ),
            if (_errorText != null) ...[
              SizedBox(height: 4.h),
              Text(
                _errorText!,
                style: TextStyle(
                  color: Colors.red,
                  fontSize: 12.sp,
                ),
              ),
            ],
            SizedBox(height: 12.h),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed:
                      _isLoading ? null : () => Navigator.of(context).pop(),
                  child: Text(
                    l10n.cancel,
                    style: TextStyle(color: colorPrimary),
                  ),
                ),
                TextButton(
                  onPressed: _isLoading ? null : _onRename,
                  child: _isLoading
                      ? SizedBox(
                          width: 16.w,
                          height: 16.h,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colorPrimary,
                          ),
                        )
                      : Text(
                          l10n.rename,
                          style: TextStyle(color: colorPrimary),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
