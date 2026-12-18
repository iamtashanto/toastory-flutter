import 'dart:async';

// Keep compatibility with Flutter 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toastory_flutter/toastory_flutter.dart';

void main() {
  test('queue and deduplication retain stable IDs', () {
    final controller = ToastoryController(maxVisible: 1);
    addTearDown(controller.dispose);
    final one = controller.show('One');
    expect(controller.show('One'), one);
    expect(controller.visible.single.count, 2);
    controller.show('Two');
    expect(controller.visible.single.title, 'One');
    controller.dismiss(one);
    expect(controller.visible.single.title, 'Two');
  });

  test(
    'a late future cannot overwrite a replacement using the same ID',
    () async {
      final controller = ToastoryController(
        presentation: ToastoryPresentation.replace,
      );
      addTearDown(controller.dispose);
      final old = Completer<int>();
      final task = controller.track(
        () => old.future,
        loading: 'Uploading',
        success: (_) => 'Old result',
        error: (_) => 'Failed',
        id: 'job',
      );
      controller.show('Current', id: 'job', duration: Duration.zero);
      old.complete(1);
      expect(await task, 1);
      expect(controller.visible.single.title, 'Current');
    },
  );

  testWidgets('action morphs one notification and removes its progress', (
    tester,
  ) async {
    final controller = ToastoryController(
      presentation: ToastoryPresentation.replace,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            ToastoryHost(controller: controller, child: child!),
        home: const Scaffold(body: Text('Content')),
      ),
    );
    controller.show(
      'Removed',
      progress: 0.5,
      action: ToastoryButton(
        'Undo',
        () => const ToastoryUpdate(
          title: 'Restored',
          clearProgress: true,
          clearActions: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Restored'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('confirm and loading handle use the actual navigator', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (value) {
            context = value;
            return const Scaffold(body: Text('Content'));
          },
        ),
      ),
    );
    final confirmation = ToastoryFeedback.confirm(
      context,
      title: 'Delete?',
      message: 'Delete the draft.',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect((await confirmation).confirmed, isTrue);

    final loading = ToastoryFeedback.loading(
      context,
      message: 'Working',
      progress: 0.1,
    );
    await tester.pumpAndSettle();
    loading.update(message: 'Finishing', progress: 0.9);
    await tester.pumpAndSettle();
    expect(find.text('Finishing'), findsOneWidget);
    loading.close();
    await tester.pumpAndSettle();
    await loading.closed;
    expect(find.text('Finishing'), findsNothing);
  });
}
