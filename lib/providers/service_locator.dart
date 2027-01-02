import 'package:badgemagic/others/clipart_inference_stub.dart'
    if (dart.library.ffi) 'package:badgemagic/others/clipart_inference.dart';
import 'package:badgemagic/others/clipart_prompt.dart';
import 'package:badgemagic/providers/font_provider.dart';
import 'package:badgemagic/providers/badge_scan_provider.dart';
import 'package:badgemagic/providers/clipart_model_download.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:badgemagic/others/localization_service.dart';
import 'package:get_it/get_it.dart';

final GetIt getIt = GetIt.instance;

void setupLocator() {
  final createInference = clipartInferenceFactory;
  if (createInference != null) {
    getIt.registerFactory<ClipartInference>(createInference);
  }
  getIt.registerLazySingleton<ClipartModelDownload>(
      () => ClipartModelDownload()..restore(),
      dispose: (download) => download.dispose());
  getIt.registerLazySingleton<InlineImageProvider>(() => InlineImageProvider());
  getIt.registerLazySingleton<FontProvider>(() => FontProvider());
  getIt.registerLazySingleton<BadgeScanProvider>(() => BadgeScanProvider());
  getIt.registerLazySingleton<LocalizationService>(() => LocalizationService());
}
