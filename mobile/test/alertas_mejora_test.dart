import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:oviapp/core/alertas_tiempo_real/preferencias_alertas.dart';
import 'package:oviapp/core/alertas_tiempo_real/servicio_alarma_desaparicion.dart';
import 'package:oviapp/features/auth/sesion.dart';
import 'package:oviapp/features/mas/pantallas/mas.dart';
import 'package:oviapp/features/vigilancia/datos/alerta.dart';
import 'package:oviapp/features/vigilancia/pantallas/vigilancia.dart';
import 'package:oviapp/features/vigilancia/vigilancia_proveedores.dart';
import 'package:oviapp/features/vigilancia/widgets/barra_conteo_en_vivo.dart';
import 'package:oviapp/features/vigilancia/widgets/modal_alarma_desaparicion.dart';

class _MockStorage extends Mock implements FlutterSecureStorage {}

class _ReproductorFalso implements ReproductorAlarma {
  int inicios = 0;
  int detenciones = 0;

  @override
  Future<void> iniciar() async => inicios += 1;

  @override
  Future<void> detener() async => detenciones += 1;

  @override
  void cerrar() {}
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
  });

  group('BarraConteoEnVivo', () {
    testWidgets('muestra conteo normal en linea y oculta chip de pausa', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            estadoVigilanciaEnVivoProvider.overrideWithValue(
              const AsyncValue.data(
                EstadoVigilancia(
                  dispositivos: [
                    DispositivoEdge(
                      id: 'd1',
                      nombre: 'Camara Norte',
                      enLinea: true,
                      ultimoConteo: 14,
                      conteoEsperado: 14,
                    ),
                  ],
                ),
              ),
            ),
            alertasPausadasProvider.overrideWith(
              (_) => AlertasPausadasNotifier(
                AlmacenPreferenciasAlertas(almacen: _MockStorage()),
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: BarraConteoEnVivo())),
        ),
      );

      expect(find.text('14 / 14 ovejas'), findsOneWidget);
      expect(find.text('En línea'), findsOneWidget);
      expect(find.text('Pausadas'), findsNothing);
    });

    testWidgets('muestra deficit y chip Pausadas cuando el modo emergencia esta activo',
        (tester) async {
      final storage = _MockStorage();
      when(() => storage.read(key: any(named: 'key'))).thenAnswer((_) async => 'true');
      when(() => storage.write(key: any(named: 'key'), value: any(named: 'value')))
          .thenAnswer((_) async {});

      final notifier = AlertasPausadasNotifier(
        AlmacenPreferenciasAlertas(almacen: storage),
      );
      await notifier.establecer(true);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            estadoVigilanciaEnVivoProvider.overrideWithValue(
              const AsyncValue.data(
                EstadoVigilancia(
                  dispositivos: [
                    DispositivoEdge(
                      id: 'd1',
                      nombre: 'Camara Norte',
                      enLinea: true,
                      ultimoConteo: 12,
                      conteoEsperado: 14,
                    ),
                  ],
                ),
              ),
            ),
            alertasPausadasProvider.overrideWith((_) => notifier),
          ],
          child: const MaterialApp(home: Scaffold(body: BarraConteoEnVivo())),
        ),
      );

      expect(find.text('12 / 14 ovejas'), findsOneWidget);
      expect(find.text('Faltan 2'), findsOneWidget);
      expect(find.text('Pausadas'), findsOneWidget);
    });
  });

  group('Servicio de alarma y pausa de emergencia', () {
    test('no activa la alarma cuando las alertas estan pausadas y detiene al aceptar',
        () async {
      final reproductor = _ReproductorFalso();
      var pausadas = true;

      final alarma = AlarmaDesaparicionNotifier(
        reproductor: reproductor,
        estaPausada: () => pausadas,
      );

      final muestra = AlarmaDesaparicionActiva(
        alertaId: 'a1',
        idDispositivo: 'd1',
        nombreDispositivo: 'Camara 1',
        conteoDetectado: 10,
        conteoEsperado: 12,
        descripcion: 'Faltan 2 ovejas',
        fechaDeteccion: DateTime(2026, 11, 28, 12, 0),
      );

      await alarma.activar(muestra);
      expect(alarma.state, isNull);
      expect(reproductor.inicios, 0);

      pausadas = false;
      await alarma.activar(muestra);
      expect(alarma.state?.alertaId, 'a1');
      expect(reproductor.inicios, 1);

      await alarma.detener();
      expect(alarma.state, isNull);
      expect(reproductor.detenciones, 1);
    });
  });

  group('ModalAlarmaDesaparicion', () {
    testWidgets('muestra conteo destacado y ejecuta Aceptar y Ver camara en vivo',
        (tester) async {
      var acepto = false;
      var vioCamara = false;

      await tester.pumpWidget(
        MaterialApp(
          home: ModalAlarmaDesaparicion(
            alarma: AlarmaDesaparicionActiva(
              alertaId: 'a1',
              idDispositivo: 'd1',
              nombreDispositivo: 'Camara Corral',
              conteoDetectado: 9,
              conteoEsperado: 12,
              descripcion: 'Faltan 3 ovejas',
              fechaDeteccion: DateTime(2026, 11, 28, 15, 30),
            ),
            alAceptar: () => acepto = true,
            alVerCamara: () => vioCamara = true,
          ),
        ),
      );

      expect(find.text('¡POSIBLE DESAPARICIÓN!'), findsOneWidget);
      expect(find.text('9 / 12'), findsOneWidget);
      expect(find.text('Faltan 3 ovejas por más de 1 minuto'), findsOneWidget);

      await tester.tap(find.text('Aceptar (silenciar alarma)'));
      expect(acepto, isTrue);

      await tester.tap(find.text('Ver cámara en vivo'));
      expect(vioCamara, isTrue);
    });
  });

  group('PantallaVigilancia y PantallaMas', () {
    testWidgets('PantallaVigilancia muestra panel comparativo Detectadas vs Activas',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            estadoVigilanciaEnVivoProvider.overrideWithValue(
              const AsyncValue.data(
                EstadoVigilancia(
                  dispositivos: [
                    DispositivoEdge(
                      id: 'd1',
                      nombre: 'Camara Corral',
                      enLinea: true,
                      ultimoConteo: 11,
                      conteoEsperado: 13,
                    ),
                  ],
                ),
              ),
            ),
            alertasPendientesProvider.overrideWith((_) async => const []),
            alertasPausadasProvider.overrideWith(
              (_) => AlertasPausadasNotifier(
                AlmacenPreferenciasAlertas(almacen: _MockStorage()),
              ),
            ),
            esProductorProvider.overrideWithValue(true),
          ],
          child: const MaterialApp(home: PantallaVigilancia()),
        ),
      );

      await tester.pump();
      expect(find.text('11'), findsOneWidget);
      expect(find.text('13'), findsOneWidget);
      expect(find.text('Ovejas detectadas'), findsOneWidget);
      expect(find.text('Activas en rebaño'), findsOneWidget);
      expect(find.text('Faltan 2 ovejas en el encuadre'), findsOneWidget);
    });

    testWidgets('PantallaMas expone el interruptor de pausa de emergencia',
        (tester) async {
      final storage = _MockStorage();
      when(() => storage.read(key: any(named: 'key'))).thenAnswer((_) async => null);
      when(() => storage.write(key: any(named: 'key'), value: any(named: 'value')))
          .thenAnswer((_) async {});

      final notifier = AlertasPausadasNotifier(
        AlmacenPreferenciasAlertas(almacen: storage),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            usuarioActualProvider.overrideWithValue(null),
            esProductorProvider.overrideWithValue(false),
            alertasPausadasProvider.overrideWith((_) => notifier),
          ],
          child: const MaterialApp(home: PantallaMas()),
        ),
      );

      expect(find.text('Pausar alertas en este teléfono'), findsOneWidget);
      expect(find.text('Activas'), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(notifier.state, isTrue);
      expect(find.text('Pausadas'), findsOneWidget);
    });
  });
}
