// Widget tests for DM bubble grouping + 360dp overflow safety.
import 'package:dnk_radio/features/chat/dm_models.dart';
import 'package:dnk_radio/features/chat/dm_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DmMessage _msg(String id, {String text = 'Xin chào', bool pending = false}) =>
    DmMessage(
      id: id,
      conversationId: 'c1',
      senderId: 'u1',
      text: text,
      createdAt: DateTime(2026, 1, 1, 10),
      pending: pending,
    );

Widget _host(Widget child) => MaterialApp(
  home: MediaQuery(
    data: const MediaQueryData(size: Size(360, 740)),
    child: Scaffold(
      body: Padding(padding: const EdgeInsets.all(12), child: child),
    ),
  ),
);

void main() {
  testWidgets('DmBubbleGrouping defaults to a standalone bubble', (t) async {
    late DmBubbleGrouping g;
    await t.pumpWidget(
      _host(
        Builder(
          builder: (context) {
            g = DmBubbleGrouping.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(g.first, isTrue);
    expect(g.last, isTrue);
  });

  testWidgets('grouped text bubbles render without overflow at 360dp', (
    t,
  ) async {
    final long = 'Tin nhắn rất dài ' * 20;
    await t.pumpWidget(
      _host(
        SingleChildScrollView(
          child: Column(
            children: [
              DmBubbleGrouping(
                first: true,
                last: false,
                child: DmTextBubble(message: _msg('a', text: long), mine: true),
              ),
              DmBubbleGrouping(
                first: false,
                last: true,
                child: DmTextBubble(message: _msg('b'), mine: false),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(DmTextBubble), findsNWidgets(2));
    expect(t.takeException(), isNull);
  });
}
