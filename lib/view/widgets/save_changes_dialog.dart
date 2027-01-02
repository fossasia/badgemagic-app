import 'package:badgemagic/constants.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/theme/app_radius.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';

/// User choice when saving edits to an existing saved badge.
enum SaveChangesAction { save, saveAs }

/// Dialog prompting whether edits replace the original badge or save a copy.
class SaveChangesDialog extends StatelessWidget {
  const SaveChangesDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.medium.r),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 320.w),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20.w, 18.h, 20.w, 10.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.saveChanges,
                style: TextStyle(
                  fontSize: 20.sp,
                  fontWeight: FontWeight.bold,
                  color: colorOnSurface,
                ),
              ),
              SizedBox(height: 14.h),
              _SaveOptionTile(
                key: const Key('save_changes_overwrite_option'),
                icon: Icons.save_outlined,
                title: l10n.save,
                subtitle: l10n.saveReplacesOriginal,
                onTap: () => Navigator.of(context).pop(SaveChangesAction.save),
              ),
              SizedBox(height: 10.h),
              _SaveOptionTile(
                key: const Key('save_changes_save_as_option'),
                icon: Icons.save_as_outlined,
                title: l10n.saveAs,
                subtitle: l10n.saveAsKeepsOriginal,
                onTap: () =>
                    Navigator.of(context).pop(SaveChangesAction.saveAs),
              ),
              SizedBox(height: 6.h),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    l10n.cancel,
                    style: const TextStyle(color: colorError),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SaveOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SaveOptionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.small.r);
    return Material(
      color: colorSurface,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
          decoration: BoxDecoration(
            border: Border.all(color: colorBorder),
            borderRadius: radius,
          ),
          child: Row(
            children: [
              Icon(icon, color: colorOnSurface, size: 22),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w600,
                        color: colorOnSurface,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12.sp,
                        color: colorNeutralDark,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
