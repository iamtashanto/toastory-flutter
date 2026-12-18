// Keep compatibility with Flutter 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:toastory_flutter/toastory_flutter.dart';

void main() => runApp(const ToastoryExample());

class ToastoryExample extends StatefulWidget {
  const ToastoryExample({super.key});
  @override
  State<ToastoryExample> createState() => _ToastoryExampleState();
}

class _ToastoryExampleState extends State<ToastoryExample> {
  final feedback = ToastoryController(
    presentation: ToastoryPresentation.replace,
  );

  @override
  void dispose() {
    feedback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    builder: (_, child) => ToastoryHost(controller: feedback, child: child!),
    home: Scaffold(
      appBar: AppBar(title: const Text('Toastory feedback')),
      body: Builder(
        builder: (context) => Center(
          child: Wrap(
            spacing: 16,
            children: [
              FilledButton(
                onPressed: () => feedback.show(
                  'Draft removed',
                  tone: ToastoryTone.success,
                  action: ToastoryButton(
                    'Undo',
                    () => const ToastoryUpdate(
                      title: 'Draft restored',
                      tone: ToastoryTone.info,
                      clearActions: true,
                    ),
                  ),
                ),
                child: const Text('Show notification'),
              ),
              OutlinedButton(
                onPressed: () => ToastoryFeedback.confirm(
                  context,
                  title: 'Remove draft?',
                  message: 'The draft can still be restored.',
                ),
                child: const Text('Open confirmation'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
