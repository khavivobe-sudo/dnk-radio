import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import 'gift_safe_zone.dart';

/// YYEVA dynamic personalization overlay for `dnk_universe` (8.0s @ 24 FPS):
///  * `mask_image` (sender avatar): centered at (46%, 39%), 144×144 px on 750×1334
///    reference portrait canvas, active during frames 60..108 (2.5s..4.5s).
///  * `mask_text` (sender → receiver ribbon): inside y = 740..792 px band,
///    maxWidth = 580 px (<= 88% safe span), active during frames 108..156 (4.5s..6.5s).
///
/// Shared identically by:
///  * Full mode (`GiftVideoEffect` + `shaders/vap_alpha.frag`)
///  * Reduced/"Mượt" mode (`PaintedGiftPlayer` + `DnkUniverseVectorScene`)
/// so replacing `.mp4` assets later works with zero Dart code edits.
class DnkUniverseMaskOverlay extends StatelessWidget {
  const DnkUniverseMaskOverlay({
    super.key,
    required this.event,
    required this.elapsedSec,
  });

  final GiftEvent event;
  final double elapsedSec;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final maskImageEnv = DnkUniverseMaskSpec.envelope(
      elapsedSec,
      DnkUniverseMaskSpec.maskImageStartSec,
      DnkUniverseMaskSpec.maskImageEndSec,
    );
    final maskTextEnv = DnkUniverseMaskSpec.envelope(
      elapsedSec,
      DnkUniverseMaskSpec.maskTextStartSec,
      DnkUniverseMaskSpec.maskTextEndSec,
    );

    if (maskImageEnv <= 0.005 && maskTextEnv <= 0.005) {
      return const SizedBox.shrink();
    }

    final avatarCenter = DnkUniverseMaskSpec.maskImageCenterFor(screen);
    final avatarDiameter =
        DnkUniverseMaskSpec.maskImageDiameterFor(screen).clamp(72.0, 180.0);
    final textBand = DnkUniverseMaskSpec.maskTextBandFor(screen);

    final senderName = event.sender.displayName.trim().isEmpty
        ? 'Người nghe DNK'
        : event.sender.displayName.trim();
    final receiverName = event.receiver.displayName.trim().isEmpty
        ? 'Cả phòng'
        : event.receiver.displayName.trim();

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (maskImageEnv > 0.005)
            Positioned(
              left: avatarCenter.dx - avatarDiameter / 2,
              top: avatarCenter.dy - avatarDiameter / 2,
              width: avatarDiameter,
              height: avatarDiameter,
              child: Opacity(
                opacity: maskImageEnv,
                child: Transform.scale(
                  scale: 0.84 + 0.16 * Curves.easeOutBack.transform(maskImageEnv),
                  child: _MaskAvatarOrb(
                    key: const ValueKey<String>('dnk-universe-mask-image'),
                    name: senderName,
                    avatarUrl: event.sender.avatarUrl,
                    diameter: avatarDiameter,
                  ),
                ),
              ),
            ),
          if (maskTextEnv > 0.005)
            Positioned(
              left: textBand.left,
              top: textBand.top,
              width: textBand.width,
              height: textBand.height,
              child: Opacity(
                opacity: maskTextEnv,
                child: Center(
                  child: _MaskTextRibbon(
                    key: const ValueKey<String>('dnk-universe-mask-text'),
                    senderName: senderName,
                    receiverName: receiverName,
                    maxWidth: textBand.width,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MaskAvatarOrb extends StatelessWidget {
  const _MaskAvatarOrb({
    super.key,
    required this.name,
    required this.diameter,
    this.avatarUrl,
  });

  final String name;
  final String? avatarUrl;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    final trimmedUrl = avatarUrl?.trim() ?? '';
    final hasNetAvatar =
        trimmedUrl.startsWith('http://') || trimmedUrl.startsWith('https://');
    final initials =
        name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();

    return Container(
      width: diameter,
      height: diameter,
      padding: const EdgeInsets.all(4.0),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const SweepGradient(
          colors: <Color>[
            Color(0xFF00F0FF),
            Color(0xFF8A2BE2),
            Color(0xFFF5C451),
            Color(0xFF00F0FF),
          ],
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF00F0FF).withValues(alpha: 0.45),
            blurRadius: 18,
            spreadRadius: 2,
          ),
          BoxShadow(
            color: const Color(0xFFF5C451).withValues(alpha: 0.35),
            blurRadius: 26,
          ),
        ],
      ),
      child: ClipOval(
        child: Container(
          width: diameter - 8,
          height: diameter - 8,
          color: const Color(0xFF070B1E),
          alignment: Alignment.center,
          child: hasNetAvatar
              ? Image.network(
                  trimmedUrl,
                  width: diameter - 8,
                  height: diameter - 8,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Text(
                    initials,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: diameter * 0.34,
                      fontWeight: FontWeight.w900,
                      color: const Color(0xFFFFF8DC),
                    ),
                  ),
                )
              : Text(
                  initials,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: diameter * 0.34,
                    fontWeight: FontWeight.w900,
                    color: const Color(0xFFFFF8DC),
                  ),
                ),
        ),
      ),
    );
  }
}

class _MaskTextRibbon extends StatelessWidget {
  const _MaskTextRibbon({
    super.key,
    required this.senderName,
    required this.receiverName,
    required this.maxWidth,
  });

  final String senderName;
  final String receiverName;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: const LinearGradient(
            colors: <Color>[
              Color(0xDD070B1E),
              Color(0xDD1A1144),
              Color(0xDD070B1E),
            ],
          ),
          border: Border.all(
            color: const Color(0xFFF5C451).withValues(alpha: 0.85),
            width: 1.25,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: const Color(0xFF00F0FF).withValues(alpha: 0.30),
              blurRadius: 14,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.auto_awesome_rounded,
              color: Color(0xFF00F0FF),
              size: 16,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                senderName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFFF5C451),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '→',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF00F0FF),
                ),
              ),
            ),
            Flexible(
              child: Text(
                receiverName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFF8F4FF),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
