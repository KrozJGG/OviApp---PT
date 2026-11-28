import 'package:flutter/material.dart';

import '../../../core/tema/ovi_colores.dart';

/// Barra zootécnica de referencia para duración de gestación ovina
/// (rango normal 145–153 d, promedio teórico 150 d).
class BarraRangoGestacion extends StatelessWidget {
  const BarraRangoGestacion({super.key, required this.dias});

  final int dias;

  static const int _minEscala = 138;
  static const int _maxEscala = 160;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final posicion = ((dias - _minEscala) / (_maxEscala - _minEscala)).clamp(0.02, 0.98);
    final colorPin = (dias >= 145 && dias <= 153)
        ? OviColores.exito
        : (dias < 145 ? OviColores.advertencia : OviColores.peligro);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Rango normal: 145 – 153 d', style: texto.bodySmall),
            Text(
              'Referencia: 150 d',
              style: texto.bodySmall?.copyWith(
                color: OviColores.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (_, constraints) {
            final ancho = constraints.maxWidth;
            final inicioNormal = ((145 - _minEscala) / (_maxEscala - _minEscala)) * ancho;
            final finNormal = ((153 - _minEscala) / (_maxEscala - _minEscala)) * ancho;
            final xPin = (posicion * ancho - 5).clamp(0.0, ancho - 10);

            return SizedBox(
              height: 14,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 10,
                    decoration: BoxDecoration(
                      color: OviColores.neutroFondo,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  Positioned(
                    left: inicioNormal,
                    width: (finNormal - inicioNormal).clamp(4.0, ancho),
                    child: Container(
                      height: 10,
                      decoration: BoxDecoration(
                        color: OviColores.superficieSecundaria,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Positioned(
                    left: xPin,
                    child: Container(
                      width: 10,
                      height: 14,
                      decoration: BoxDecoration(
                        color: colorPin,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('140 d', style: texto.bodySmall?.copyWith(fontSize: 11)),
            Text('147 d', style: texto.bodySmall?.copyWith(fontSize: 11)),
            Text('150 d (Media)', style: texto.bodySmall?.copyWith(fontSize: 11)),
            Text('155 d', style: texto.bodySmall?.copyWith(fontSize: 11)),
          ],
        ),
      ],
    );
  }
}
