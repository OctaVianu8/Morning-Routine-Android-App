import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/widgets/app_icon.dart';

void main() {
  testWidgets('a reused row shows the icon of its new app', (tester) async {
    // The same 1x1 picture; a byte after the end tells the two apart.
    final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
    final icons = {
      'a': Uint8List.fromList([...png, 1]),
      'b': Uint8List.fromList([...png, 2]),
    };
    const channel = MethodChannel('morning_glory/habits');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'appIcon'
            ? icons[call.arguments is Map
                ? (call.arguments as Map).values.first
                : call.arguments]
            : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<void> show(String a, String b) async {
      await tester.pumpWidget(
          MaterialApp(home: Column(children: [AppIcon(a), AppIcon(b)])));
      await tester.pump();
      await tester.pump();
    }

    List<int> shown() => [
          for (final i in tester.widgetList<Image>(find.byType(Image)))
            (i.image as MemoryImage).bytes.last,
        ];

    await show('a', 'b');
    expect(shown(), [1, 2]);
    await show('b', 'a');
    expect(shown(), [2, 1]);
  });
}
