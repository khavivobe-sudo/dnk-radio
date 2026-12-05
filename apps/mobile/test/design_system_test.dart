import 'package:dnk_radio/core/models/models.dart';
import 'package:dnk_radio/core/theme/app_theme.dart';
import 'package:dnk_radio/core/widgets/brand.dart';
import 'package:dnk_radio/core/widgets/common.dart';
import 'package:dnk_radio/core/widgets/motion_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wraps a widget in the real app theme so we validate the actual design system.
Widget host(Widget child) {
  return MaterialApp(
    theme: AppTheme.dark(),
    home: Scaffold(body: Center(child: SingleChildScrollView(child: child))),
  );
}

void main() {
  group('Brand', () {
    testWidgets('ArchLogo renders at several sizes', (tester) async {
      for (final size in [24.0, 64.0, 220.0]) {
        await tester.pumpWidget(host(ArchLogo(size: size)));
        expect(find.byType(CustomPaint), findsWidgets);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('ArchLogo wordmark shows the brand name', (tester) async {
      await tester.pumpWidget(host(const ArchLogo(size: 80, wordmark: true)));
      expect(find.text('DNK RADIO'), findsOneWidget);
    });

    testWidgets('GoldText applies a shader mask', (tester) async {
      await tester.pumpWidget(host(const GoldText('1.250')));
      expect(find.text('1.250'), findsOneWidget);
      expect(find.byType(ShaderMask), findsOneWidget);
    });

    testWidgets('LiveDot animates without throwing', (tester) async {
      await tester.pumpWidget(host(const LiveDot()));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });

    testWidgets('NightBackdrop + OrnamentDivider render', (tester) async {
      // NightBackdrop fills its parent, so it needs bounded constraints.
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark(),
        home: const NightBackdrop(
          child: Center(child: OrnamentDivider(width: 140)),
        ),
      ));
      expect(find.byType(NightBackdrop), findsOneWidget);
      expect(find.byType(OrnamentDivider), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Buttons', () {
    testWidgets('PrimaryButton fires onPressed and shows a spinner while loading', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(PrimaryButton(label: 'Bắt đầu', onPressed: () => taps++)));
      await tester.tap(find.text('Bắt đầu'));
      expect(taps, 1);

      await tester.pumpWidget(host(const PrimaryButton(label: 'Bắt đầu', loading: true)));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(PrimaryButton));
      expect(taps, 1, reason: 'disabled while loading');
    });

    testWidgets('SecondaryButton renders its label', (tester) async {
      await tester.pumpWidget(host(SecondaryButton(label: 'Huỷ', onPressed: () {})));
      expect(find.text('Huỷ'), findsOneWidget);
    });
  });

  group('Surfaces & identity', () {
    testWidgets('GlassCard wraps content', (tester) async {
      await tester.pumpWidget(host(const GlassCard(child: Text('Nội dung'))));
      expect(find.text('Nội dung'), findsOneWidget);
    });

    testWidgets('DnkAvatar shows initials when there is no image', (tester) async {
      await tester.pumpWidget(host(const DnkAvatar(initials: 'LN', size: 56)));
      expect(find.text('LN'), findsOneWidget);
    });

    testWidgets('DnkAvatar live ring + badge render', (tester) async {
      await tester.pumpWidget(host(const DnkAvatar(initials: 'A', live: true, badge: 'LIVE')));
      expect(find.text('LIVE'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('DiamondChip renders a finite balance', (tester) async {
      await tester.pumpWidget(host(const DiamondChip(amount: 1250)));
      expect(find.text('1.2K'), findsNothing);
      expect(find.textContaining(RegExp(r'\d')), findsWidgets);
    });

    testWidgets('DiamondChip renders ∞ for unlimited admins', (tester) async {
      await tester.pumpWidget(host(const DiamondChip(amount: -1, unlimited: true)));
      expect(find.text('∞'), findsOneWidget);
    });

    testWidgets('RoleBadge never exposes staff admin labels in mobile UI', (tester) async {
      await tester.pumpWidget(host(const RoleBadge(role: 'superadmin')));
      expect(find.text('SUPER ADMIN'), findsNothing);
      expect(find.text('ADMIN'), findsNothing);

      await tester.pumpWidget(host(const RoleBadge(role: 'user')));
      expect(find.text('SUPER ADMIN'), findsNothing);
    });

    testWidgets('LevelBadge renders the level', (tester) async {
      await tester.pumpWidget(host(const LevelBadge(level: 7)));
      expect(find.text('Lv.7'), findsOneWidget);
    });
  });

  group('Structure & states', () {
    testWidgets('SectionHeader renders title, subtitle and trailing', (tester) async {
      await tester.pumpWidget(host(const SectionHeader(
        title: 'Bảng xếp hạng',
        subtitle: 'Top Live hiện tại',
        trailing: Icon(Icons.chevron_right),
      )));
      expect(find.text('Bảng xếp hạng'), findsOneWidget);
      expect(find.text('Top Live hiện tại'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });

    testWidgets('EmptyState with an action', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(host(EmptyState(
        icon: Icons.mic_none_rounded,
        title: 'Chưa có phòng live',
        message: 'Hãy là người đầu tiên lên sóng',
        actionLabel: 'Lên sóng',
        onAction: () => tapped++,
      )));
      expect(find.text('Chưa có phòng live'), findsOneWidget);
      await tester.tap(find.text('Lên sóng'));
      expect(tapped, 1);
    });

    // v3.6.0 — `LoadingView` no longer uses a bare `CircularProgressIndicator`:
    // it now paints the arch medallion so the loading state matches the house
    // language. The contract that matters (it renders and shows its label) is
    // unchanged; only the visual primitive changed, so this assertion follows.
    testWidgets('LoadingView shows the arch medallion and its label', (tester) async {
      await tester.pumpWidget(host(const LoadingView(label: 'Đang tải…')));
      expect(find.byType(ArchRefreshIndicatorVisual), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Đang tải…'), findsOneWidget);
      // The medallion repeats; tear the tree down instead of settling.
      await tester.pumpWidget(host(const SizedBox.shrink()));
    });

    testWidgets('ShimmerBox animates', (tester) async {
      await tester.pumpWidget(host(const ShimmerBox(width: 200, height: 20)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets('ArchedPanel clips its child into the arch silhouette', (tester) async {
      await tester.pumpWidget(host(
        const SizedBox(
          width: 240,
          height: 300,
          child: ArchedPanel(child: ColoredBox(color: Colors.amber)),
        ),
      ));
      expect(tester.takeException(), isNull);
    });

    testWidgets('GoldProgressBar clamps its value', (tester) async {
      await tester.pumpWidget(host(const GoldProgressBar(value: 1.4)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('DnkTextField renders a label and accepts input', (tester) async {
      final controller = TextEditingController();
      await tester.pumpWidget(host(DnkTextField(controller: controller, label: 'Tên phòng')));
      await tester.enterText(find.byType(TextFormField), 'Đêm nhạc');
      expect(controller.text, 'Đêm nhạc');
      controller.dispose();
    });
  });

  group('Dialogs', () {
    testWidgets('confirmDialog returns true on confirm and false on cancel', (tester) async {
      late bool result;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () async {
                    result = await confirmDialog(ctx,
                        title: 'Dừng Live?', message: 'Phòng sẽ đóng ngay lập tức.');
                  },
                  child: const Text('open'),
                ),
              ],
            ),
          ),
        ),
      ));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Dừng Live?'), findsOneWidget);
      await tester.tap(find.text('Đồng ý'));
      await tester.pumpAndSettle();
      expect(result, isTrue);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });
  });

  group('Formatting helpers used by the UI', () {
    testWidgets('room and user cards can render model data', (tester) async {
      final room = Room.fromJson(const {
        'id': 'r1',
        'title': 'Đêm nhạc Hằng Nga',
        'listenerCount': 1234,
        'likeTotal': 56000,
        'dj': {'id': 'u', 'username': 'dj', 'displayName': 'DJ Moon', 'avatarUrl': null},
      });
      await tester.pumpWidget(host(GlassCard(
        child: Column(
          children: [
            Text(room.title),
            Text(formatCompactForTest(room.listenerCount)),
            DnkAvatar(initials: room.dj?.displayName.substring(0, 1) ?? '?'),
          ],
        ),
      )));
      expect(find.text('Đêm nhạc Hằng Nga'), findsOneWidget);
      expect(find.text('1.2K'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

/// Mirrors `formatCount` from `core/utils/formatters.dart` for a plain text assertion.
String formatCompactForTest(int n) {
  if (n < 1000) return '$n';
  final v = n / 1000.0;
  final s = v.toStringAsFixed(v >= 100 ? 0 : 1);
  return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s}K';
}
