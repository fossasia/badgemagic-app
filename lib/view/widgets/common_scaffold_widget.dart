import 'package:badgemagic/constants.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/view/widgets/navigation_drawer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';

class CommonScaffold extends StatelessWidget {
  final String title;
  final Widget? titleWidget;
  final Widget body;
  final Key? scaffoldKey;
  final int index;
  final List<Widget>? actions;
  final Widget? bottomNavigationBar;
  final bool resizeToAvoidBottomInset;

  const CommonScaffold({
    super.key,
    required this.body,
    required this.title,
    this.titleWidget,
    this.scaffoldKey,
    this.actions,
    required this.index,
    this.bottomNavigationBar,
    this.resizeToAvoidBottomInset = true,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    return Scaffold(
      key: scaffoldKey,
      backgroundColor: colorSurface,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      appBar: AppBar(
        leading: Builder(builder: (context) {
          return IconButton(
            onPressed: () {
              Scaffold.of(context).openDrawer();
            },
            icon: const Icon(
              Icons.menu,
              color: colorOnPrimary,
            ),
          );
        }),
        backgroundColor: colorPrimary,
        title: titleWidget ??
            Text(
              title,
              style: const TextStyle(color: colorOnPrimary),
            ),
        actions: [
          Consumer<AnimationBadgeProvider>(
            builder: (context, animProvider, _) {
              if (!animProvider.isNgConnected) return const SizedBox.shrink();
              return Padding(
                padding: EdgeInsets.only(right: 12.w),
                child: Center(
                  child: Container(
                    padding: EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(12.r),
                      border: Border.all(color: Colors.greenAccent, width: 1.5),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8.w,
                          height: 8.w,
                          decoration: const BoxDecoration(
                            color: Colors.greenAccent,
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: 6.w),
                        Text(
                          l10n.connected,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10.sp,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          if (actions != null) ...actions!,
        ],
      ),
      drawer: BMDrawer(
        selectedIndex: index,
      ),
      body: SafeArea(
        top: false,
        child: body,
      ),
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}
