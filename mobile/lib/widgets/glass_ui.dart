import 'dart:ui';
import 'package:flutter/material.dart';

class BefasimColors {
  static const Color bg = Color(0xFF060A0D);
  static const Color surface = Color(0x8C132024);
  static const Color surfaceStrong = Color(0xB316262B);
  static const Color border = Color(0x285EEAD4);
  static const Color borderSubtle = Color(0x18FFFFFF);
  static const Color mint = Color(0xFF34D399);
  static const Color emerald = Color(0xFF10B981);
  static const Color teal = Color(0xFF2DD4BF);
  static const Color coral = Color(0xFFF43F5E);
  static const Color amber = Color(0xFFF59E0B);
}

/// 5 numaralı tasarımdaki derin obsidyen + yumuşak zümrüt/camgöbeği aurora arka planı.
class AuroraBackground extends StatelessWidget {
  final Widget child;
  const AuroraBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(color: BefasimColors.bg),
          ),
        ),
        // Sağ üst zümrüt aurora ışığı
        Positioned(
          top: -90,
          right: -70,
          child: Container(
            width: 300,
            height: 300,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  BefasimColors.emerald.withOpacity(0.28),
                  BefasimColors.teal.withOpacity(0.08),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.45, 1.0],
              ),
            ),
          ),
        ),
        // Sol orta camgöbeği/yeşil ışık
        Positioned(
          top: 260,
          left: -110,
          child: Container(
            width: 280,
            height: 280,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  BefasimColors.teal.withOpacity(0.18),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        // Alt orta zümrüt yansıma (yüzen menü arkasında)
        Positioned(
          bottom: -80,
          right: -40,
          child: Container(
            width: 280,
            height: 280,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  BefasimColors.emerald.withOpacity(0.20),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Buzlu cam bento kartı.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool glow;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.glow = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: glow
                  ? [
                      const Color(0x991A3333),
                      const Color(0x800D1A1E),
                    ]
                  : [
                      BefasimColors.surfaceStrong,
                      BefasimColors.surface,
                    ],
            ),
            border: Border.all(
              color: glow ? BefasimColors.border : BefasimColors.borderSubtle,
              width: 1,
            ),
            boxShadow: glow
                ? [
                    BoxShadow(
                      color: BefasimColors.emerald.withOpacity(0.14),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: child,
        ),
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: content,
      ),
    );
  }
}

/// Hero kart içindeki parlak cam hap butonlar.
class GlassPillButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool primary;

  const GlassPillButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(28),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: primary
                  ? LinearGradient(
                      colors: [
                        BefasimColors.emerald.withOpacity(0.32),
                        BefasimColors.teal.withOpacity(0.20),
                      ],
                    )
                  : null,
              color: primary ? null : Colors.white.withOpacity(0.06),
              border: Border.all(
                color: primary ? BefasimColors.mint.withOpacity(0.65) : Colors.white.withOpacity(0.16),
                width: 1,
              ),
              boxShadow: primary
                  ? [
                      BoxShadow(
                        color: BefasimColors.emerald.withOpacity(0.22),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 17, color: primary ? BefasimColors.mint : Colors.white70),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: primary ? Colors.white : Colors.white.withOpacity(0.9),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Binlik noktalı tamsayı biçimlendirici (örn: 124.583)
String fmtDotInt(int? v) {
  if (v == null) return '—';
  final s = v.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final posFromEnd = s.length - i;
    buf.write(s[i]);
    if (posFromEnd > 1 && posFromEnd % 3 == 1) {
      buf.write('.');
    }
  }
  return v < 0 ? '-${buf.toString()}' : buf.toString();
}
