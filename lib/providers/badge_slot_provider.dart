import 'package:material_ui/material_ui.dart';

class BadgeSlotProvider with ChangeNotifier {
  final Set<String> _selectedBadges = {};
  static const int maxSelectedBadges = 8;

  Set<String> get selectedBadges => _selectedBadges;

  bool isSelected(String badgeKey) => _selectedBadges.contains(badgeKey);

  bool get canSelectMore => _selectedBadges.length < maxSelectedBadges;

  void toggleSelection(String badgeKey) {
    if (_selectedBadges.contains(badgeKey)) {
      _selectedBadges.remove(badgeKey);
      notifyListeners();
    } else if (_selectedBadges.length < maxSelectedBadges) {
      _selectedBadges.add(badgeKey);
      notifyListeners();
    }
  }

  /// Keeps a renamed badge selected, in the same position.
  void renameSelection(String oldKey, String newKey) {
    if (!_selectedBadges.contains(oldKey)) return;
    final renamed = [
      for (final key in _selectedBadges) key == oldKey ? newKey : key
    ];
    _selectedBadges
      ..clear()
      ..addAll(renamed);
    notifyListeners();
  }

  void clearSelections() {
    _selectedBadges.clear();
    notifyListeners();
  }
}
