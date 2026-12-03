import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_setup/ui/pairing/pairing_screen.dart';
import 'package:hue_setup/ui/theme.dart';

void main() {
  testWidgets('pairing screen shows manual IP field and link-button step', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: PairingScreen(
          onPaired: (_) {},
          discover: () async => ['192.168.1.20'],
          keyFileHint: null,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(
      find.text('192.168.1.20'),
      findsWidgets,
    ); // list entry and prefilled field
    expect(find.widgetWithText(TextField, 'Bridge IP address'), findsOneWidget);
    expect(find.textContaining('link button'), findsWidgets);
  });

  testWidgets('offers an existing key file when one is found', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: PairingScreen(
          onPaired: (_) {},
          discover: () async => [],
          keyFileHint: '/home/x/.config/hue-agentic/bridge.json',
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('bridge.json'), findsOneWidget);
    expect(find.text('Use this key'), findsOneWidget);
  });
}
