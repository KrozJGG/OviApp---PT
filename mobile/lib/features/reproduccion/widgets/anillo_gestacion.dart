import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/tema/ovi_colores.dart';

/// Anillo circular de progreso gestacional adaptado a la paleta OviColores.
class AnilloGestacion extends StatelessWidget {
  const AnilloGestacion({
    super.key,
    required this.progresoPct,
    required this.diasTranscurridos,
    required this.etapaGestacional,
    this.esPreParto = false,
  });

  final double progresoPct;
  final int diasTranscurridos;
  final String etapaGestacional;
  final bool esPreParto;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final fraccion = (progresoPct / 100).clamp(0.0, 1.0);
    final colorProgreso = diasTranscurridos > 153
        ? OviColores.peligro
        : (esPreParto ? OviColores.advertencia : OviColores.primary);

    return SizedBox(
      width: 196,
      height: 196,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: const Size(196, 196),
            painter: _PintorAnillo(
              fraccion: fraccion,
              colorFondo: OviColores.superficieSecundaria,
              colorProgreso: colorProgreso,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: colorProgreso.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    esPreParto ? Icons.notifications_active_rounded : Icons.pets_rounded,
                    color: colorProgreso,
                    size: 22,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${progresoPct.toStringAsFixed(0)}%',
                  style: texto.headlineSmall?.copyWith(
                    color: colorProgreso,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  etapaGestacional,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: texto.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PintorAnillo extends CustomPainter {
  const _PintorAnillo({
    required this.fraccion,
    required this.colorFondo,
    required this.colorProgreso,
  });

  final double fraccion;
  final Color colorFondo;
  final Color colorProgreso;

  @override
  void paint(Canvas canvas, Size size) {
    const grosor = 14.0;
    final centro = Offset(size.width / 2, size.height / 2);
    final radio = (math.min(size.width, size.height) - grosor) / 2;

    final pincelFondo = Paint()
      ..color = colorFondo
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosor
      ..strokeCap = StrokeCap.round;

    final pincelProgreso = Paint()
      ..color = colorProgreso
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosor
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(centro, radio, pincelFondo);

    if (fraccion > 0) {
      final rect = Rect.fromCircle(center: centro, radius: radio);
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * fraccion,
        false,
        pincelProgreso,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PintorAnillo oldDelegate) =>
      oldDelegate.fraccion != fraccion ||
      oldDelegate.colorProgreso != colorProgreso ||
      oldDelegate.colorFondo != colorFondo;
}
