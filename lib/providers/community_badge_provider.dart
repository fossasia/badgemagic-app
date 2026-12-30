import 'package:badgemagic/models/community_badge.dart';
import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/community_badge_converter.dart';
import 'package:badgemagic/others/community_badge_repository.dart';
import 'package:badgemagic/others/file_helper.dart';
import 'package:flutter/foundation.dart';

class CommunityBadgeProvider extends ChangeNotifier {
  final CommunityBadgeRepository _repository;
  final FileHelper _fileHelper;
  final Map<String, Future<BadgeFrames>> _frames = {};
  final Set<String> _saving = {};
  final Map<String, String> _bitmaps = {};
  Set<String> _savedBitmaps = {};
  Future<void> _lastFileAccess = Future.value();
  List<CommunityBadge> _badges = [];
  int _refreshCount = 0;
  bool _isLoading = false;
  bool _isDisposed = false;

  CommunityBadgeProvider({
    CommunityBadgeRepository? repository,
    FileHelper? fileHelper,
  })  : _repository = repository ?? CommunityBadgeRepository(),
        _fileHelper = fileHelper ?? FileHelper();

  List<CommunityBadge> get badges => _badges;
  bool get isLoading => _isLoading;
  bool isSaving(CommunityBadge badge) => _saving.contains(badge.id);

  /// Compares the pixels, as saved badges can be renamed or deleted.
  bool isSaved(CommunityBadge badge) =>
      _savedBitmaps.contains(_bitmaps[badge.id]);

  Future<void> load() async {
    if (_isLoading) return;
    _isLoading = true;
    notifyListeners();
    try {
      await _inOrder(_loadSavedBitmaps);
      _badges = await _repository.loadIndex();
      // Designs can change online, so a refresh loads them again.
      _frames.clear();
      _refreshCount++;
    } catch (e) {
      logger.e('Could not load the community badges: $e');
    } finally {
      _isLoading = false;
      _notify();
    }
  }

  Future<BadgeFrames> framesOf(CommunityBadge badge) =>
      _frames.putIfAbsent(badge.id, () => _loadFrames(badge));

  Future<BadgeFrames> _loadFrames(CommunityBadge badge) async {
    final refreshCount = _refreshCount;
    final frames = await _repository.loadFrames(badge);
    // A refresh has replaced this download, so the design may be outdated.
    if (refreshCount != _refreshCount) return frames;
    final data = CommunityBadgeConverter.toBadgeData(frames, badge.speed);
    _bitmaps[badge.id] = data.messages.single.text.join();
    _notify();
    return frames;
  }

  Future<void> _loadSavedBitmaps() async {
    try {
      await _fileHelper.getBadgeDataFiles();
    } catch (e) {
      logger.w('Could not read the saved badges: $e');
    }
    _savedBitmaps = {
      for (final badge in _fileHelper.imageCacheProvider.savedBadgeCache)
        if (badge.value['messages'] case [{'text': final List text}])
          text.join(),
    };
  }

  void retry(CommunityBadge badge) {
    _frames.remove(badge.id);
    _notify();
  }

  /// Adds a copy to the saved badges. Existing badges are never replaced.
  Future<bool> save(CommunityBadge badge) async {
    if (!_saving.add(badge.id)) return false;
    _notify();
    try {
      final data = CommunityBadgeConverter.toBadgeData(
          await framesOf(badge), badge.speed);
      return await _inOrder(() async {
        final isImported = await _fileHelper.importBadgeFromJson({
          'name': badge.name,
          'badge': data.toJson(),
        });
        if (isImported) {
          await _loadSavedBitmaps();
          // Saved Badges can already be open if this page was closed.
          _fileHelper.imageCacheProvider.notify();
        }
        return isImported;
      });
    } catch (e) {
      logger.e('Could not save the community badge ${badge.id}: $e');
      return false;
    } finally {
      _saving.remove(badge.id);
      _notify();
      _releaseRepository();
    }
  }

  /// Runs one action at a time, so two designs with the same name don't get
  /// the same file, and an older list of saved badges doesn't replace a newer
  /// one.
  Future<T> _inOrder<T>(Future<T> Function() action) {
    final result = _lastFileAccess.then((_) => action());
    _lastFileAccess = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Lets designs that are being added finish after the page is closed.
  void _releaseRepository() {
    if (_isDisposed && _saving.isEmpty) _repository.dispose();
  }

  void _notify() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _releaseRepository();
    super.dispose();
  }
}
