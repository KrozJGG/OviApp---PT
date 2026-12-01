import 'package:flutter_test/flutter_test.dart';
import 'package:oviapp/features/vigilancia/datos/alerta.dart';
import 'package:oviapp/features/vigilancia/datos/horario_deteccion.dart';
import 'package:oviapp/features/vigilancia/vigilancia_proveedores.dart';

void main() {
  group('HorarioDeteccion y EstadoMonitoreo', () {
    test('parsea rango diurno y nocturno correctamente', () {
      final diurno = HorarioDeteccion.desdeJsonNula({
        'activo': true,
        'horaInicio': '08:00',
        'horaFin': '19:00',
      });
      expect(diurno, isNotNull);
      expect(diurno!.cruzaMedianoche, isFalse);
      expect(diurno.esValido, isTrue);
      expect(diurno.resumen, '08:00 – 19:00');

      final nocturno = HorarioDeteccion.desdeJsonNula({
        'activo': true,
        'horaInicio': '20:00',
        'horaFin': '07:00',
      });
      expect(nocturno, isNotNull);
      expect(nocturno!.cruzaMedianoche, isTrue);
      expect(nocturno.esValido, isTrue);
      expect(nocturno.resumen, '20:00 – 07:00');
    });

    test('invalida rango activo con horaInicio igual a horaFin', () {
      const invalido = HorarioDeteccion(
        activo: true,
        horaInicio: '08:00',
        horaFin: '08:00',
      );
      expect(invalido.esValido, isFalse);

      const desactivado = HorarioDeteccion(
        activo: false,
        horaInicio: '08:00',
        horaFin: '08:00',
      );
      expect(desactivado.esValido, isTrue);
      expect(desactivado.resumen, 'Continuo (24/7)');
    });

    test('DispositivoEdge parsea estado FUERA_DE_HORARIO y PAUSADO_MANUAL', () {
      final fuera = DispositivoEdge.desdeJson({
        'id': 'disp-1',
        'nombre': 'Cámara Pradera',
        'enLinea': true,
        'ultimoHeartbeat': '2026-12-01T23:00:00.000Z',
        'ultimoConteo': 10,
        'conteoEsperado': 10,
        'estadoMonitoreo': 'FUERA_DE_HORARIO',
        'deteccionActiva': false,
        'horarioDeteccion': {
          'activo': true,
          'horaInicio': '08:00',
          'horaFin': '19:00',
        },
        'deteccionPausada': false,
        'pausadaHasta': null,
      });

      expect(fuera.enLinea, isTrue);
      expect(fuera.estaEnReposo, isTrue);
      expect(fuera.esFueraDeHorario, isTrue);
      expect(fuera.esPausadoManual, isFalse);
      expect(fuera.resumenHorario, '08:00 – 19:00');

      final pausado = DispositivoEdge.desdeJson({
        'id': 'disp-1',
        'nombre': 'Cámara Pradera',
        'enLinea': true,
        'estadoMonitoreo': 'PAUSADO_MANUAL',
        'deteccionActiva': false,
        'deteccionPausada': false,
        'pausadaHasta': '2026-12-01T22:00:00.000Z',
      });

      expect(pausado.esPausadoManual, isTrue);
      expect(pausado.deteccionActiva, isFalse);
      expect(pausado.pausadaHasta, isNotNull);
    });

    test('ConteoTiempoReal parsea estadoMonitoreo y deteccionActiva desde Socket.IO', () {
      final ws = ConteoTiempoReal.desdeJson({
        'idDispositivo': 'disp-1',
        'conteoDetectado': null,
        'conteoEsperado': 15,
        'enLinea': true,
        'ultimoHeartbeat': '2026-12-01T22:30:00.000Z',
        'estadoMonitoreo': 'PAUSADO_MANUAL',
        'deteccionActiva': false,
        'pausadaHasta': '2026-12-01T23:00:00.000Z',
      });

      expect(ws.estadoMonitoreo, EstadoMonitoreo.pausadoManual);
      expect(ws.deteccionActiva, isFalse);
      expect(ws.conteoDetectado, isNull);
      expect(ws.pausadaHasta, isNotNull);
    });
  });
}
