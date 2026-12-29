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
  final Set<String> _saved = {};
  List<CommunityBadge> _badges = [];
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
  bool isSaved(CommunityBadge badge) => _saved.contains(badge.id);

  Future<void> load() async {
    if (_isLoading) return;
    _isLoading = true;
    notifyListeners();
    try {
      _badges = await _repository.loadIndex();
    } catch (e) {
      logger.e('Could not load the community badges: $e');
    } finally {
      _isLoading = false;
      _notify();
    }
  }

  Future<BadgeFrames> framesOf(CommunityBadge badge) =>
      _frames.putIfAbsent(badge.id, () => _repository.loadFrames(badge));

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
      final isImported = await _fileHelper.importBadgeFromJson({
        'name': badge.name,
        'badge': data.toJson(),
      });
      if (!isImported) return false;
      await _fileHelper.getBadgeDataFiles();
      _saved.add(badge.id);
      return true;
    } catch (e) {
      logger.e('Could not save the community badge ${badge.id}: $e');
      return false;
    } finally {
      _saving.remove(badge.id);
      _notify();
    }
  }

  void _notify() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _repository.dispose();
    super.dispose();
  }
}
