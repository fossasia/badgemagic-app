import 'package:badgemagic/utils/preserve_text_editing_value.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('restores draft and selection after editing a saved badge', () async {
    final controller = TextEditingController.fromValue(
      const TextEditingValue(
        text: 'Unsaved draft',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    addTearDown(controller.dispose);
    final draft = controller.value;

    await preserveTextEditingValue(controller, () async {
      controller.text = 'Saved badge';
    });

    expect(controller.value, draft);
  });

  test('restores draft if opening the editor fails', () async {
    final controller = TextEditingController(text: 'Draft');
    addTearDown(controller.dispose);
    final draft = controller.value;

    await expectLater(
      preserveTextEditingValue<void>(controller, () async {
        controller.text = 'Saved badge';
        throw StateError('Navigation failed');
      }),
      throwsStateError,
    );
    expect(controller.value, draft);
  });
}
