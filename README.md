# Toastory for Flutter

In-app notifications, confirmations, prompts, action sheets and progress overlays for Flutter. Uses Material theme colors and platform accessibility settings.

```sh
flutter pub add toastory_flutter
```

```dart
final feedback = ToastoryController(
  presentation: ToastoryPresentation.replace,
);

MaterialApp(
  builder: (context, child) => ToastoryHost(
    controller: feedback,
    child: child!,
  ),
  home: const HomePage(),
);
```

Use `feedback.show('Changes saved', tone: ToastoryTone.success)` from your app. Call `feedback.update` to change a card, or use `feedback.track` to report a Future's result. Actions can return a `ToastoryUpdate` to change the current notification. Dispose the controller when its owner is removed.

```dart
final result = await ToastoryFeedback.confirm(
  context,
  title: 'Remove draft?',
  message: 'The draft will be deleted.',
);
if (result.confirmed) {
  feedback.show('Draft removed', tone: ToastoryTone.success);
}
```

`ToastoryFeedback` also provides `alert`, `prompt`, `steps`, `actionSheet`, `bottomSheet`, and `loading`. Loading handles support updates and closing. See [example/main.dart](example/main.dart) for an executable example and [Toastory](https://toastory.tashanto.com) for the platform directory.

Run `flutter analyze` and `flutter test` to check the package.
