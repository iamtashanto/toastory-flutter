import 'dart:async';

// Keep compatibility with Flutter 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Result of an actionable dialog. Closing its route yields a dismissed result.
class ToastoryResult<T> {
  const ToastoryResult({this.confirmed = false, this.value});
  final bool confirmed;
  final T? value;
}

class ToastoryFeedback {
  const ToastoryFeedback._();

  static Future<ToastoryResult<bool>> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    bool dismissible = true,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: dismissible,
      builder: (dialogContext) => PopScope(
        canPop: dismissible,
        child: AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(cancelLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      ),
    );
    return ToastoryResult(confirmed: result ?? false, value: result);
  }

  static Future<void> alert(
    BuildContext context, {
    required String title,
    required String message,
    String closeLabel = 'Done',
  }) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(closeLabel),
        ),
      ],
    ),
  );

  static Future<ToastoryResult<String>> prompt(
    BuildContext context, {
    required String title,
    String initialValue = '',
    String fieldLabel = 'Value',
    String confirmLabel = 'Continue',
    String cancelLabel = 'Cancel',
    bool obscureText = false,
    FutureOr<String?> Function(String)? validate,
  }) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _PromptDialog(
        title: title,
        initialValue: initialValue,
        fieldLabel: fieldLabel,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        obscureText: obscureText,
        validate: validate,
      ),
    );
    return ToastoryResult(confirmed: result != null, value: result);
  }

  static Future<ToastoryResult<List<T>>> steps<T>(
    BuildContext context,
    List<Future<ToastoryResult<T>> Function(BuildContext)> steps,
  ) async {
    final values = <T>[];
    for (final step in steps) {
      if (!context.mounted) return ToastoryResult(value: values);
      final result = await step(context);
      if (!result.confirmed) return ToastoryResult(value: values);
      if (result.value case final value?) values.add(value);
    }
    return ToastoryResult(confirmed: true, value: List.unmodifiable(values));
  }

  static Future<T?> bottomSheet<T>(
    BuildContext context, {
    required WidgetBuilder builder,
    bool dismissible = true,
  }) => showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: dismissible,
    isDismissible: dismissible,
    enableDrag: dismissible,
    builder: (context) =>
        PopScope(canPop: dismissible, child: builder(context)),
  );

  static Future<T?> actionSheet<T>(
    BuildContext context, {
    required String title,
    required Map<T, String> actions,
  }) => bottomSheet<T>(
    context,
    builder: (sheetContext) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(
              title,
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
          ),
          for (final action in actions.entries)
            ListTile(
              title: Text(action.value),
              onTap: () => Navigator.pop(sheetContext, action.key),
            ),
        ],
      ),
    ),
  );

  /// Attaches a blocking, controllable loading state to the current Navigator.
  static ToastoryLoading loading(
    BuildContext context, {
    String message = 'Loading',
    double? progress,
  }) {
    final navigator = Navigator.of(context, rootNavigator: true);
    final values = ValueNotifier((message, progress));
    late final DialogRoute<void> route;
    route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: ValueListenableBuilder(
          valueListenable: values,
          builder: (context, value, _) => AlertDialog(
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value.$1),
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: value.$2?.clamp(0.0, 1.0),
                  semanticsLabel: value.$1,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final closed = navigator.push(route).whenComplete(values.dispose);
    return ToastoryLoading._(navigator, route, values, closed);
  }
}

class ToastoryLoading {
  ToastoryLoading._(this._navigator, this._route, this._values, this.closed);
  final NavigatorState _navigator;
  final DialogRoute<void> _route;
  final ValueNotifier<(String, double?)> _values;
  final Future<void> closed;

  void update({String? message, double? progress, bool indeterminate = false}) {
    if (!_route.isActive) return;
    _values.value = (
      message ?? _values.value.$1,
      indeterminate ? null : progress ?? _values.value.$2,
    );
  }

  void close() {
    if (_route.isActive) _navigator.removeRoute(_route);
  }
}

class _PromptDialog extends StatefulWidget {
  const _PromptDialog({
    required this.title,
    required this.initialValue,
    required this.fieldLabel,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.obscureText,
    required this.validate,
  });

  final String title, initialValue, fieldLabel, confirmLabel, cancelLabel;
  final bool obscureText;
  final FutureOr<String?> Function(String)? validate;

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final input = TextEditingController(text: widget.initialValue);
  bool pending = false;
  String? errorText;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (pending) return;
    setState(() {
      pending = true;
      errorText = null;
    });
    final value = input.text;
    String? error;
    try {
      error = await widget.validate?.call(value);
    } catch (_) {
      error = 'Validation failed. Try again.';
    }
    if (!mounted) return;
    if (error == null)
      Navigator.pop(context, value);
    else
      setState(() {
        pending = false;
        errorText = error;
      });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: input,
      enabled: !pending,
      obscureText: widget.obscureText,
      autofocus: true,
      decoration: InputDecoration(
        labelText: widget.fieldLabel,
        errorText: errorText,
      ),
      onSubmitted: (_) => submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(widget.cancelLabel),
      ),
      FilledButton(
        onPressed: pending ? null : submit,
        child: Text(widget.confirmLabel),
      ),
    ],
  );
}
