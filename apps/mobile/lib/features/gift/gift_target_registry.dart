/// Where avatars live on screen, so gifts can fly from/to them.
library;

import 'package:flutter/widgets.dart';

class GiftTargetRegistry {
  GiftTargetRegistry._();
  static final GiftTargetRegistry instance = GiftTargetRegistry._();

  final Map<String, GlobalKey> _keys = <String, GlobalKey>{};

  GlobalKey keyFor(String userId) =>
      _keys.putIfAbsent(userId, () => GlobalKey(debugLabel: 'gift-target:$userId'));

  /// Global centre of the registered avatar, or null if not on screen.
  Offset? centerOf(String userId) {
    final ctx = _keys[userId]?.currentContext;
    if (ctx == null) return null;
    final ro = ctx.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    return ro.localToGlobal(ro.size.center(Offset.zero));
  }

  void clear() => _keys.clear();
}

/// Wrap a seat/host avatar so its centre can be resolved.
class GiftTargetAnchor extends StatelessWidget {
  const GiftTargetAnchor({super.key, required this.userId, required this.child});

  final String? userId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final id = userId;
    if (id == null || id.isEmpty) return child;
    return KeyedSubtree(
      key: GiftTargetRegistry.instance.keyFor(id),
      child: child,
    );
  }
}
