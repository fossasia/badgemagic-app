import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/models/messages.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/others/toast_utils.dart';
import 'package:badgemagic/constants.dart';
import 'package:badgemagic/l10n/app_localizations.dart';
import 'package:badgemagic/theme/app_radius.dart';
import 'package:badgemagic/view/qr_scan_screen.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:badgemagic/providers/badge_message_provider.dart';
import 'package:badgemagic/providers/badge_slot_provider.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/providers/saved_badge_provider.dart';
import 'package:badgemagic/view/widgets/common_scaffold_widget.dart';
import 'package:badgemagic/view/widgets/saved_badge_listview.dart';
import 'package:badgemagic/view/widgets/animated_badge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';

class SaveBadgeScreen extends StatefulWidget {
  const SaveBadgeScreen({super.key});

  @override
  State<SaveBadgeScreen> createState() => _SaveBadgeScreenState();
}

class _SaveBadgeScreenState extends State<SaveBadgeScreen> {
  List<MapEntry<String, Map<String, dynamic>>> badgeData = [];
  InlineImageProvider imageProvider = GetIt.instance<InlineImageProvider>();
  ToastUtils toastUtils = ToastUtils();
  FileHelper fileHelper = FileHelper();
  SavedBadgeProvider savedBadgeProvider = SavedBadgeProvider();
  AnimationBadgeProvider animationBadgeProvider = AnimationBadgeProvider();

  @override
  void initState() {
    _setOrientation();
    super.initState();
  }

  void _setOrientation() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  void _showImportOptions(BuildContext context, AppLocalizations l10n) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.insert_drive_file),
                title: Text(l10n.importFromFile),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _importFromFile(l10n);
                },
              ),
              ListTile(
                leading: const Icon(Icons.qr_code_scanner),
                title: Text(l10n.scanQrCode),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _importFromQr(l10n);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _importFromFile(AppLocalizations l10n) async {
    final value = await fileHelper.importBadgeData(context);
    if (value) {
      toastUtils.showToast(l10n.badgeImportedSuccessfully);
      await fileHelper.getBadgeDataFiles();
      if (mounted) setState(() {});
    }
  }

  Future<void> _importFromQr(AppLocalizations l10n) async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => const QrScanScreen()),
    );
    if (result == null) return;
    final success = await fileHelper.importBadgeFromJson(result);
    if (success) {
      toastUtils.showToast(l10n.badgeImportedSuccessfully);
      await fileHelper.getBadgeDataFiles();
      if (mounted) setState(() {});
    } else {
      toastUtils.showToast(l10n.couldNotImportBadgeFromQr);
    }
  }

  @override
  void dispose() {
    animationBadgeProvider.stopAnimation();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = GetIt.instance.get<LocalizationService>().l10n;
    BadgeMessageProvider badgeMessageProvider = BadgeMessageProvider();
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SavedBadgeProvider>.value(
          value: savedBadgeProvider,
        ),
        ChangeNotifierProvider<AnimationBadgeProvider>(
          create: (context) => animationBadgeProvider,
        ),
        ChangeNotifierProvider<BadgeSlotProvider>(
          create: (context) => BadgeSlotProvider(),
        ),
      ],
      child: CommonScaffold(
        title: l10n.savedBadges,
        index: 2,
        actions: [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 8.h, horizontal: 8.w),
            child: TextButton(
              onPressed: () => _showImportOptions(context, l10n),
              style: TextButton.styleFrom(
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 6.h),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.small.r),
                  side: const BorderSide(color: drawerHeaderTitle),
                ),
              ),
              child: Text(
                l10n.import,
                style: const TextStyle(color: drawerHeaderTitle),
              ),
            ),
          ),
          Consumer<BadgeSlotProvider>(
            builder: (context, selectionProvider, _) {
              if (selectionProvider.selectedBadges.isEmpty) {
                return SizedBox.shrink();
              }
              return IconButton(
                icon: const Icon(Icons.delete, color: drawerHeaderTitle),
                tooltip: l10n.deleteSelected,
                onPressed: () async {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(l10n.deleteSelectedBadges),
                      content: Text(l10n.deleteBadgesConfirmation),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: Text(l10n.cancel),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: Text(
                            l10n.delete,
                            style: const TextStyle(color: colorError),
                          ),
                        ),
                      ],
                    ),
                  );
                  if (!mounted) return;
                  if (confirm == true) {
                    final provider = Provider.of<InlineImageProvider>(context,
                        listen: false);
                    final selectedBadges =
                        selectionProvider.selectedBadges.toList();
                    for (final badgeKey in selectedBadges) {
                      await FileHelper().deleteFile(badgeKey);
                      provider.savedBadgeCache
                          .removeWhere((entry) => entry.key == badgeKey);
                    }
                    selectionProvider.clearSelections();
                    savedBadgeProvider.updateSelectionPreview(
                        selectionProvider.selectedBadges,
                        provider.savedBadgeCache,
                        animationBadgeProvider);
                    setState(() {});
                    ToastUtils().showToast(l10n.badgesDeletedSuccessfully);
                  }
                },
              );
            },
          ),
        ],
        body: Consumer<InlineImageProvider>(
          builder: (context, provider, child) {
            if (provider.savedBadgeCache.isEmpty) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(left: 50.0.w),
                      child: SvgPicture.asset(
                        'assets/icons/empty_badge.svg',
                        height: 200.h,
                      ),
                    ),
                    SizedBox(
                      height: 20.h,
                    ),
                    Text(
                      l10n.noSavedBadges,
                      style: TextStyle(
                        color: colorOnSurface,
                        fontSize: 20.sp,
                      ),
                    ),
                    Text(
                      l10n.noSavedBadgesMessage,
                      style: TextStyle(
                        color: colorOnSurface,
                        fontSize: 14.sp,
                      ),
                    ),
                  ],
                ),
              );
            } else {
              return Stack(
                alignment: Alignment.center,
                children: [
                  Column(
                    children: [
                      AnimationBadge(),
                      Expanded(
                        child: Selector<BadgeSlotProvider, bool>(
                            selector: (context, selectionProvider) =>
                                selectionProvider.selectedBadges.isNotEmpty,
                            builder: (context, isTransferEnabled, _) {
                              return BadgeListView(
                                isTransferEnabled: isTransferEnabled,
                                badges: provider.savedBadgeCache,
                                refreshBadgesCallback: (value) {
                                  provider.savedBadgeCache.remove(value);
                                  setState(() {});
                                  return Future.value();
                                },
                              );
                            }),
                      ),
                    ],
                  ),
                  Consumer<BadgeSlotProvider>(
                    builder: (context, selectionProvider, _) {
                      return Positioned(
                        bottom: 10.h,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: selectionProvider.selectedBadges.isNotEmpty
                              ? 1.0
                              : 0.0,
                          child: Container(
                            width: 300.w,
                            padding: EdgeInsets.symmetric(horizontal: 16.w),
                            child: TextButton(
                              onPressed: selectionProvider
                                      .selectedBadges.isNotEmpty
                                  ? () async {
                                      final selectedBadges =
                                          selectionProvider.selectedBadges;
                                      List<Message> badgeDataList = [];

                                      final selectedEntries = selectedBadges
                                          .map((badgeKey) => provider
                                              .savedBadgeCache
                                              .firstWhere((element) =>
                                                  element.key == badgeKey)
                                              .value)
                                          .toList();

                                      bool isReadyMade(
                                          Map<String, dynamic> badgeData) {
                                        final rawMessages =
                                            badgeData['messages'] as List;
                                        return rawMessages.length > 1 ||
                                            (rawMessages.isNotEmpty &&
                                                rawMessages[0]
                                                        ['animationIndex'] !=
                                                    null);
                                      }

                                      if (selectedEntries.length == 1) {
                                        final rawMessages = selectedEntries
                                            .first['messages'] as List;
                                        for (final msg in rawMessages.take(8)) {
                                          badgeDataList.add(Message.fromJson(
                                              msg as Map<String, dynamic>));
                                        }
                                      } else if (selectedEntries
                                          .any(isReadyMade)) {
                                        toastUtils.showToast(
                                            l10n.readyMadeSingleTransferOnly);
                                        return;
                                      } else {
                                        for (final badgeData
                                            in selectedEntries) {
                                          final message = Message.fromJson(
                                              badgeData['messages'][0]);
                                          badgeDataList.add(message);
                                        }
                                      }
                                      while (badgeDataList.length < 8) {
                                        badgeDataList.add(Message(text: []));
                                      }
                                      savedBadgeProvider.updateSelectionPreview(
                                          selectedBadges,
                                          provider.savedBadgeCache,
                                          animationBadgeProvider);
                                      final data =
                                          Data(messages: badgeDataList);
                                      badgeMessageProvider.checkAndTransfer(
                                          null,
                                          null,
                                          null,
                                          null,
                                          null,
                                          null,
                                          data.toJson(),
                                          true,
                                          context);
                                    }
                                  : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: colorPrimary,
                                shape: RoundedRectangleBorder(
                                  borderRadius:
                                      BorderRadius.circular(AppRadius.small.r),
                                ),
                                padding: EdgeInsets.symmetric(vertical: 12.h),
                              ),
                              child: Text(
                                l10n.transferButton,
                                style: const TextStyle(
                                  color: colorOnPrimary,
                                  fontSize: 16.0,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              );
            }
          },
        ),
        key: const Key(savedBadgeScreen),
      ),
    );
  }
}
