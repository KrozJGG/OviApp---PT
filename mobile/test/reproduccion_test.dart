import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oviapp/core/formato.dart';
import 'package:oviapp/features/rebano/datos/animal.dart';
import 'package:oviapp/features/reproduccion/datos/ciclo_reproductivo.dart';
import 'package:oviapp/features/reproduccion/widgets/anillo_gestacion.dart';
import 'package:oviapp/features/reproduccion/widgets/barra_rango_gestacion.dart';

void main() {
  group('Modelos de Ciclo Reproductivo', () {
    test('calcula la fecha referencial de parto a +150 dias', () {
      final encaste = DateTime(2026, 1, 1, 8, 30);
      final estimada = calcularFechaPartoReferencial(encaste);
      expect(estimada, DateTime(2026, 5, 31));
    });

    test('deserializa ResumenReproduccion y CicloReproductivo correctamente', () {
      final resumen = ResumenReproduccion.desdeJson({
        'predioNombre': 'Campo Norte',
        'gestacionesActivas': 3,
        'encastesProgramados': 1,
        'partosProximos7Dias': 2,
        'hembrasActivas': 18,
        'alertasParto': [
          {
            'id': 'ciclo-1',
            'estado': 'ACTIVO',
            'tipoEncaste': 'MONTA_NATURAL',
            'fechaEncaste': '2026-07-01T12:00:00.000Z',
            'fechaPartoEstimada': '2026-11-28T00:00:00.000Z',
            'diasTranscurridos': 146,
            'diasRestantes': 4,
            'diasParaEncaste': 0,
            'progresoPct': 97.3,
            'etapaGestacional': 'Pre-parto inminente',
            'madre': {
              'id': 'm-1',
              'numeroOreja': '082',
              'sexo': 'HEMBRA',
              'raza': 'Corriedale',
              'pesoKg': 58.5,
              'estado': 'ACTIVO',
              'partosPrevios': 2,
            },
            'padre': {
              'id': 'p-1',
              'numeroOreja': '012',
              'sexo': 'MACHO',
              'raza': 'Suffolk',
              'estado': 'ACTIVO',
            },
            'crias': [],
          },
        ],
      });

      expect(resumen.predioNombre, 'Campo Norte');
      expect(resumen.gestacionesActivas, 3);
      expect(resumen.encastesProgramados, 1);
      expect(resumen.alertasParto, hasLength(1));
      expect(resumen.alertasParto.first.esPreParto, isTrue);
      expect(resumen.alertasParto.first.madre.numeroOreja, '082');
      expect(resumen.alertasParto.first.padre?.numeroOreja, '012');
    });

    test('deserializa ciclosReproductivosActivos dentro de FichaAnimal', () {
      final ficha = FichaAnimal.desdeJson({
        'id': 'm-1',
        'numeroOreja': '082',
        'sexo': 'HEMBRA',
        'estado': 'ACTIVO',
        'ultimasEntradas': [],
        'ciclosReproductivosActivos': [
          {
            'id': 'ciclo-1',
            'estado': 'ACTIVO',
            'rolAnimal': 'MADRE',
            'tipoEncaste': 'MONTA_NATURAL',
            'fechaEncaste': '2026-07-01T12:00:00.000Z',
            'fechaPartoEstimada': '2026-11-28T00:00:00.000Z',
            'diasTranscurridos': 112,
            'pareja': {'id': 'p-1', 'numeroOreja': '012'},
          },
        ],
      });

      expect(ficha.ciclosReproductivosActivos, hasLength(1));
      expect(ficha.ciclosReproductivosActivos.first.parejaOreja, '012');
      expect(Etiquetas.tipoEvento('PARTO'), 'Parto');
      expect(Etiquetas.tipoEncaste('MONTA_NATURAL'), 'Monta natural');
    });
  });

  group('Widgets de Ciclo Reproductivo', () {
    testWidgets('AnilloGestacion muestra porcentaje y etapa', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AnilloGestacion(
              progresoPct: 75,
              diasTranscurridos: 112,
              etapaGestacional: 'Etapa fetal tardía',
            ),
          ),
        ),
      );

      expect(find.text('75%'), findsOneWidget);
      expect(find.text('Etapa fetal tardía'), findsOneWidget);
    });

    testWidgets('BarraRangoGestacion muestra etiquetas de rango', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: BarraRangoGestacion(dias: 149),
            ),
          ),
        ),
      );

      expect(find.text('Rango normal: 145 – 153 d'), findsOneWidget);
      expect(find.text('Referencia: 150 d'), findsOneWidget);
    });
  });
}
