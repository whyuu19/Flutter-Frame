import 'dart:ui' as ui;

import 'package:flutter/material.dart';

enum PresetThumbnailStyle { effect, filter, font }

/// Locally painted preset previews; no stock image or font binaries required.
class EditorPresetThumbnail extends StatelessWidget {
  const EditorPresetThumbnail({
    super.key,
    required this.style,
    required this.presetId,
    this.fontFamily,
  });

  final PresetThumbnailStyle style;
  final String presetId;
  final String? fontFamily;

  @override
  Widget build(BuildContext context) {
    if (style == PresetThumbnailStyle.font) {
      return Container(
        height: 54,
        width: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF252633),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          'Aa 01',
          maxLines: 1,
          style: TextStyle(
            color: Colors.white,
            fontFamily: fontFamily ?? 'sans-serif',
            fontSize: 26,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    Widget scene = const CustomPaint(
      painter: _PresetScenePainter(),
      child: SizedBox.expand(),
    );
    switch (presetId) {
      case 'blur':
        scene = ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 3.2, sigmaY: 3.2),
          child: scene,
        );
        break;
      case 'fade':
      case 'opacity':
        scene = Opacity(opacity: .48, child: scene);
        break;
      case 'brightness':
        scene = ColorFiltered(
          colorFilter: const ColorFilter.matrix(<double>[
            1, 0, 0, 0, 38,
            0, 1, 0, 0, 38,
            0, 0, 1, 0, 38,
            0, 0, 0, 1, 0,
          ]),
          child: scene,
        );
        break;
      case 'mono':
        scene = ColorFiltered(
          colorFilter: const ColorFilter.matrix(<double>[
            .213, .715, .072, 0, 0,
            .213, .715, .072, 0, 0,
            .213, .715, .072, 0, 0,
            0, 0, 0, 1, 0,
          ]),
          child: scene,
        );
        break;
      case 'warm':
        scene = ColorFiltered(
          colorFilter: const ColorFilter.matrix(<double>[
            1, 0, 0, 0, 22,
            0, 1, 0, 0, 7,
            0, 0, 1, 0, -16,
            0, 0, 0, 1, 0,
          ]),
          child: scene,
        );
        break;
      case 'cool':
        scene = ColorFiltered(
          colorFilter: const ColorFilter.matrix(<double>[
            1, 0, 0, 0, -16,
            0, 1, 0, 0, 5,
            0, 0, 1, 0, 22,
            0, 0, 0, 1, 0,
          ]),
          child: scene,
        );
        break;
      case 'contrast':
        scene = ColorFiltered(
          colorFilter: const ColorFilter.matrix(<double>[
            1.25, 0, 0, 0, -31.875,
            0, 1.25, 0, 0, -31.875,
            0, 0, 1.25, 0, -31.875,
            0, 0, 0, 1, 0,
          ]),
          child: scene,
        );
        break;
      default:
        break;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: SizedBox(height: 54, width: double.infinity, child: scene),
    );
  }
}

class _PresetScenePainter extends CustomPainter {
  const _PresetScenePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF7BC8F6), Color(0xFFB7D9D1)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(bounds),
    );
    canvas.drawCircle(
      Offset(size.width * .76, size.height * .28),
      size.height * .15,
      Paint()..color = const Color(0xFFFFD166),
    );
    final farHill = Path()
      ..moveTo(0, size.height * .78)
      ..lineTo(size.width * .30, size.height * .27)
      ..lineTo(size.width * .54, size.height * .78)
      ..close();
    canvas.drawPath(farHill, Paint()..color = const Color(0xFF648AA5));
    final nearHill = Path()
      ..moveTo(size.width * .23, size.height)
      ..lineTo(size.width * .60, size.height * .40)
      ..lineTo(size.width, size.height * .88)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(nearHill, Paint()..color = const Color(0xFF426F69));
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * .84, size.width, size.height * .16),
      Paint()..color = const Color(0xFF264E4A),
    );
    final shine = Paint()
      ..color = Colors.white.withValues(alpha: .62)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(size.width * .08, size.height * .90),
      Offset(size.width * .36, size.height * .90),
      shine,
    );
    canvas.drawLine(
      Offset(size.width * .67, size.height * .94),
      Offset(size.width * .90, size.height * .94),
      shine,
    );
  }

  @override
  bool shouldRepaint(covariant _PresetScenePainter oldDelegate) => false;
}
