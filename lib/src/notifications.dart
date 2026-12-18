import 'dart:async';
import 'dart:ui' as ui;

// Keep compatibility with Flutter 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum ToastoryTone { neutral, success, error, warning, info, loading }

enum ToastoryPresentation { stack, replace }

typedef ToastoryAction = FutureOr<ToastoryUpdate?> Function();

class ToastoryButton {
  const ToastoryButton(this.label, this.onPressed);
  final String label;
  final ToastoryAction onPressed;
}

class ToastoryUpdate {
  const ToastoryUpdate({
    this.title,
    this.description,
    this.tone,
    this.progress,
    this.clearProgress = false,
    this.action,
    this.clearActions = false,
    this.duration,
  });
  final String? title;
  final String? description;
  final ToastoryTone? tone;
  final double? progress;
  final bool clearProgress;
  final ToastoryButton? action;
  final bool clearActions;
  final Duration? duration;
}

class ToastoryNotification {
  ToastoryNotification._(this.id, this.title, this.tone, this.duration);
  final String id;
  String title;
  ToastoryTone tone;
  String? description;
  String? meta;
  double? progress;
  ImageProvider<Object>? avatar;
  ToastoryButton? action;
  ToastoryButton? secondary;
  bool dismissible = true;
  int count = 1;
  Duration duration;
  Duration _remaining = Duration.zero;
  DateTime? _expires;
  Timer? _timer;
  final _pauses = <Object>{};
}

/// Owns one notification queue. Dispose it with the widget or service that owns it.
class ToastoryController extends ChangeNotifier {
  ToastoryController({
    this.presentation = ToastoryPresentation.stack,
    this.maxVisible = 3,
    this.duration = const Duration(seconds: 4),
    this.alignment = AlignmentDirectional.topCenter,
    this.haptics = false,
  }) : assert(maxVisible > 0);

  final ToastoryPresentation presentation;
  final int maxVisible;
  final Duration duration;
  final AlignmentGeometry alignment;
  final bool haptics;
  final _records = <String, ToastoryNotification>{};
  int _sequence = 0;
  bool _disposed = false;

  List<ToastoryNotification> get visible => List.unmodifiable(
    _records.values.take(
      presentation == ToastoryPresentation.replace ? 1 : maxVisible,
    ),
  );

  String show(
    String title, {
    String? id,
    String? description,
    String? meta,
    ToastoryTone tone = ToastoryTone.neutral,
    double? progress,
    Duration? duration,
    ToastoryButton? action,
    ToastoryButton? secondary,
    ImageProvider<Object>? avatar,
    bool dismissible = true,
    bool deduplicate = true,
  }) {
    if (_disposed) throw StateError('ToastoryController was disposed');
    final active = _records.values.where(
      (item) =>
          item.title == title &&
          item.description == description &&
          item.tone == tone,
    );
    final previous = id == null && deduplicate && active.isNotEmpty
        ? active.last
        : id == null
        ? null
        : _records[id];
    final key = previous?.id ?? id ?? 'toast-${++_sequence}';
    final lifetime =
        duration ?? _lifetime(tone, action != null || secondary != null);
    final item = ToastoryNotification._(key, title, tone, lifetime)
      ..description = description
      ..meta = meta
      ..progress = progress
      ..avatar = avatar
      ..action = action
      ..secondary = secondary
      ..dismissible = dismissible
      ..count = (previous == null || id != null) ? 1 : previous.count + 1
      .._remaining = lifetime;
    if (presentation == ToastoryPresentation.replace) {
      for (final record in _records.values) {
        record._timer?.cancel();
      }
      _records.clear();
    } else {
      previous?._timer?.cancel();
    }
    _records[key] = item;
    if (haptics && tone != ToastoryTone.loading)
      unawaited(HapticFeedback.selectionClick());
    _changed();
    return key;
  }

  Duration _lifetime(ToastoryTone tone, bool hasAction) =>
      tone == ToastoryTone.loading ||
          (presentation == ToastoryPresentation.replace &&
              (tone == ToastoryTone.error || hasAction))
      ? Duration.zero
      : duration;

  bool update(String id, ToastoryUpdate patch, {bool restart = true}) {
    final item = _records[id];
    if (item == null) return false;
    item.title = patch.title ?? item.title;
    item.description = patch.description ?? item.description;
    if (patch.clearActions) {
      item.action = null;
      item.secondary = null;
    }
    item.action = patch.action ?? item.action;
    if (patch.clearProgress)
      item.progress = null;
    else
      item.progress = patch.progress ?? item.progress;
    final previousTone = item.tone;
    item.tone = patch.tone ?? item.tone;
    item.duration =
        patch.duration ??
        (item.tone == previousTone
            ? item.duration
            : _lifetime(
                item.tone,
                item.action != null || item.secondary != null,
              ));
    if (restart) {
      item._timer?.cancel();
      item._timer = null;
      item._remaining = item.duration;
    }
    _changed();
    return true;
  }

  Future<T> track<T>(
    Future<T> Function() task, {
    required String loading,
    required String Function(T) success,
    required String Function(Object) error,
    String? id,
  }) async {
    final key = show(
      loading,
      id: id,
      tone: ToastoryTone.loading,
      deduplicate: false,
    );
    final owner = _records[key];
    try {
      final result = await task();
      if (identical(_records[key], owner)) {
        update(
          key,
          ToastoryUpdate(
            title: success(result),
            tone: ToastoryTone.success,
            clearProgress: true,
          ),
        );
      }
      return result;
    } catch (failure) {
      if (identical(_records[key], owner)) {
        update(
          key,
          ToastoryUpdate(
            title: error(failure),
            tone: ToastoryTone.error,
            clearProgress: true,
          ),
        );
      }
      rethrow;
    }
  }

  Future<void> activate(
    ToastoryNotification item,
    ToastoryButton button,
  ) async {
    if (!identical(_records[item.id], item)) return;
    final result = await button.onPressed();
    if (!identical(_records[item.id], item)) return;
    if (result == null)
      dismiss(item.id);
    else
      update(item.id, result);
  }

  void dismiss([String? id]) {
    if (id == null) {
      for (final item in _records.values) {
        item._timer?.cancel();
      }
      _records.clear();
    } else {
      _records.remove(id)?._timer?.cancel();
    }
    _changed();
  }

  void pause(String id, Object reason) {
    final item = _records[id];
    if (item == null || !item._pauses.add(reason)) return;
    final expiry = item._expires;
    if (expiry != null) {
      item._remaining = expiry.difference(DateTime.now());
      item._expires = null;
    }
    item._timer?.cancel();
    item._timer = null;
  }

  void resume(String id, Object reason) {
    final item = _records[id];
    if (item == null || !item._pauses.remove(reason)) return;
    _changed();
  }

  void _changed() {
    if (_disposed) return;
    for (final item in visible) {
      if (item.duration == Duration.zero ||
          item._timer != null ||
          item._pauses.isNotEmpty)
        continue;
      final remaining = item._remaining.isNegative
          ? Duration.zero
          : item._remaining;
      item._expires = DateTime.now().add(remaining);
      item._timer = Timer(remaining, () => dismiss(item.id));
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    dismiss();
    super.dispose();
  }
}

/// Put this widget in MaterialApp.builder to display notifications above routes.
class ToastoryHost extends StatefulWidget {
  const ToastoryHost({
    super.key,
    required this.controller,
    required this.child,
  });
  final ToastoryController controller;
  final Widget child;

  @override
  State<ToastoryHost> createState() => _ToastoryHostState();
}

class _ToastoryHostState extends State<ToastoryHost>
    with WidgetsBindingObserver {
  static const _background = 'app-background';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    for (final item in widget.controller.visible) {
      if (state == AppLifecycleState.resumed) {
        widget.controller.resume(item.id, _background);
      } else {
        widget.controller.pause(item.id, _background);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: SafeArea(
            minimum: const EdgeInsets.all(12),
            child: Align(
              alignment: controller.alignment,
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: controller.visible.map((item) {
                    final replacing =
                        controller.presentation == ToastoryPresentation.replace;
                    return _NotificationCard(
                      key: replacing
                          ? const ValueKey('replace')
                          : ValueKey(item.id),
                      item: item,
                      controller: controller,
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    super.key,
    required this.item,
    required this.controller,
  });
  final ToastoryNotification item;
  final ToastoryController controller;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final accent = item.tone == ToastoryTone.error
        ? colors.error
        : colors.primary;
    final symbol = switch (item.tone) {
      ToastoryTone.success => Icons.check_circle_outline,
      ToastoryTone.error => Icons.error_outline,
      ToastoryTone.warning => Icons.warning_amber_rounded,
      ToastoryTone.loading => Icons.sync,
      _ => Icons.info_outline,
    };
    final panel = Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MouseRegion(
        onEnter: (_) => controller.pause(item.id, 'hover'),
        onExit: (_) => controller.resume(item.id, 'hover'),
        child: Focus(
          onFocusChange: (focused) {
            if (focused)
              controller.pause(item.id, 'focus');
            else
              controller.resume(item.id, 'focus');
          },
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () {
                if (item.dismissible) controller.dismiss(item.id);
              },
            },
            child: Semantics(
              liveRegion: true,
              child: AnimatedSize(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Material(
                        color: colors.surfaceContainerHigh.withValues(
                          alpha: 0.94,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  if (item.avatar != null)
                                    CircleAvatar(backgroundImage: item.avatar)
                                  else
                                    Icon(symbol, color: accent),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.titleSmall,
                                        ),
                                        if (item.description case final text?)
                                          Text(text),
                                      ],
                                    ),
                                  ),
                                  if (item.count > 1) Text('×${item.count}'),
                                  if (item.meta case final meta?) Text(meta),
                                  if (item.dismissible)
                                    IconButton(
                                      onPressed: () =>
                                          controller.dismiss(item.id),
                                      icon: const Icon(
                                        Icons.close,
                                        semanticLabel: 'Dismiss notification',
                                      ),
                                    ),
                                ],
                              ),
                              if (item.progress case final progress?)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: LinearProgressIndicator(
                                    value: progress.clamp(0.0, 1.0),
                                    semanticsLabel: 'Notification progress',
                                  ),
                                ),
                              if (item.action != null || item.secondary != null)
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: Wrap(
                                    children: [
                                      for (final button in [
                                        item.secondary,
                                        item.action,
                                      ])
                                        if (button != null)
                                          TextButton(
                                            onPressed: () async {
                                              try {
                                                await controller.activate(
                                                  item,
                                                  button,
                                                );
                                              } catch (error, stack) {
                                                FlutterError.reportError(
                                                  FlutterErrorDetails(
                                                    exception: error,
                                                    stack: stack,
                                                  ),
                                                );
                                              }
                                            },
                                            child: Text(button.label),
                                          ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return item.dismissible &&
            controller.presentation == ToastoryPresentation.stack
        ? Dismissible(
            key: ValueKey(item.id),
            direction: DismissDirection.horizontal,
            onDismissed: (_) => controller.dismiss(item.id),
            child: panel,
          )
        : panel;
  }
}
