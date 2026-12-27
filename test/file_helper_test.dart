import 'dart:io';

import 'package:badgemagic/others/file_helper.dart';
import 'package:badgemagic/providers/inline_image_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late InlineImageProvider provider;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('file_helper_test');
    PathProviderPlatform.instance = _FakePathProvider(directory.path);
    provider = InlineImageProvider();
    GetIt.instance.registerSingleton<InlineImageProvider>(provider);
  });

  tearDown(() async {
    await GetIt.instance.reset();
    directory.deleteSync(recursive: true);
  });

  test('updateClipart refreshes the picture in the icon list', () async {
    const edited = [
      [1, 0],
      [0, 1],
    ];
    final fileHelper = FileHelper();
    await fileHelper.saveImage([
      [true, true],
      [true, true],
    ]);
    await fileHelper.saveImage([
      [true, false],
      [true, true],
    ]);
    final keys = provider.imageCache.keys.toList();
    final otherPicture = provider.imageCache[keys[1]];
    var notifications = 0;
    provider.addListener(() => notifications++);

    await fileHelper.updateClipart((keys[0] as List)[0] as String, edited);

    // Text on the home screen refers to a picture by the number in its key.
    expect(provider.imageCache.keys, keys);
    expect(provider.imageCache[keys[0]],
        await fileHelper.imageUtils.convert2DListToUint8List(edited));
    expect(provider.imageCache[keys[1]], same(otherPicture));
    expect(notifications, 1);
  });
}
