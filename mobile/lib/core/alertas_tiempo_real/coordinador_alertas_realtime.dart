import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../../features/auth/sesion.dart';
import '../../features/vigilancia/vigilancia_proveedores.dart';
import '../config/conf_global.dart';
import '../proveedores.dart';
import 'notificaciones_locales.dart';
import 'preferencias_alertas.dart';
import 'servicio_alarma_desaparicion.dart';
import 'tarea_segundo_plano.dart';

/// Coordina la conexión Socket.IO de alertas y conteo en tiempo real:
/// - Android: arranca/detiene el Foreground Service (`flutter_foreground_task`).
/// - iOS / Web / Desktop: mantiene cliente Socket.IO en primer plano.
///
/// Diferencia los 3 niveles de alerta (inicial, posible oclusión y desaparición
/// persistente con alarma + modal bloqueante) y respeta la pausa de emergencia.
class CoordinadorAlertasRealtime {
  CoordinadorAlertasRealtime(this._ref) {
    _subToken = _ref
        .read(clienteApiProvider)
        .tokenRenovado
        .listen(_sincronizarToken);
  }

  final Ref _ref;
  StreamSubscription<String>? _subToken;
  io.Socket? _socketPrimerPlano;
  bool _callbackRegistrado = false;
  bool _androidInicializado = false;
  String? _idUsuarioActivo;

  bool get _esAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _alertasPausadas => _ref.read(alertasPausadasProvider);

  Future<void> sincronizarConSesion(
    String? idUsuario,
    String? accessToken,
  ) async {
    if (idUsuario == null || accessToken == null || accessToken.isEmpty) {
      await detener();
      return;
    }

    if (_idUsuarioActivo == idUsuario) {
      _sincronizarToken(accessToken);
      return;
    }

    _idUsuarioActivo = idUsuario;

    final notificaciones = _ref.read(notificacionesLocalesProvider);
    await notificaciones.inicializar();
    await notificaciones.solicitarPermisos();

    if (_esAndroid) {
      await _iniciarServicioAndroid(accessToken);
    } else {
      _iniciarSocketPrimerPlano(accessToken);
    }
  }

  Future<void> detener() async {
    _idUsuarioActivo = null;
    await _ref.read(alarmaDesaparicionProvider.notifier).detener();
    _ref.read(conteoWsPorDispositivoProvider.notifier).state = const {};

    if (_esAndroid) {
      if (_callbackRegistrado) {
        FlutterForegroundTask.removeTaskDataCallback(_alRecibirDatosDeTarea);
        _callbackRegistrado = false;
      }
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
      await FlutterForegroundTask.clearAllData();
    } else {
      _socketPrimerPlano?.dispose();
      _socketPrimerPlano = null;
    }

    await _ref.read(notificacionesLocalesProvider).cancelarTodas();
  }

  Future<void> sincronizarPausa(bool pausadas) async {
    if (!_esAndroid || _idUsuarioActivo == null) return;
    await FlutterForegroundTask.saveData(
      key: ClavesTareaAlertas.alertasPausadas,
      value: pausadas,
    );
    if (await FlutterForegroundTask.isRunningService) {
      FlutterForegroundTask.sendDataToTask({
        'tipo': 'actualizar_pausa',
        'pausadas': pausadas,
      });
    }
  }

  Future<void> _iniciarServicioAndroid(String accessToken) async {
    if (!_androidInicializado) {
      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'oviapp_monitoreo_activo',
          channelName: 'Monitoreo activo de OviApp',
          channelDescription:
              'Mantiene activa la recepción de alertas y conteo del rebaño en red local.',
          onlyAlertOnce: true,
          channelImportance: NotificationChannelImportance.LOW,
          priority: NotificationPriority.LOW,
        ),
        iosNotificationOptions: const IOSNotificationOptions(
          showNotification: false,
          playSound: false,
        ),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.repeat(30000),
          autoRunOnBoot: false,
          autoRunOnMyPackageReplaced: false,
          allowWakeLock: true,
          allowWifiLock: true,
        ),
      );
      _androidInicializado = true;
    }

    if (!_callbackRegistrado) {
      FlutterForegroundTask.addTaskDataCallback(_alRecibirDatosDeTarea);
      _callbackRegistrado = true;
    }

    await FlutterForegroundTask.saveData(
      key: ClavesTareaAlertas.urlSocket,
      value: ConfGlobal.urlBaseSocket,
    );
    await FlutterForegroundTask.saveData(
      key: ClavesTareaAlertas.urlApi,
      value: ConfGlobal.urlBaseApi,
    );
    await FlutterForegroundTask.saveData(
      key: ClavesTareaAlertas.accessToken,
      value: accessToken,
    );
    await FlutterForegroundTask.saveData(
      key: ClavesTareaAlertas.alertasPausadas,
      value: _alertasPausadas,
    );

    if (await FlutterForegroundTask.isRunningService) {
      FlutterForegroundTask.sendDataToTask({
        'tipo': 'actualizar_token',
        'accessToken': accessToken,
      });
      FlutterForegroundTask.sendDataToTask({
        'tipo': 'actualizar_pausa',
        'pausadas': _alertasPausadas,
      });
      return;
    }

    await FlutterForegroundTask.startService(
      serviceId: 9101,
      notificationTitle: 'OviApp: Monitoreo activo',
      notificationText:
          'Conectado a la red del predio para alertas en tiempo real',
      serviceTypes: [ForegroundServiceTypes.dataSync],
      callback: iniciarTareaAlertas,
    );
  }

  void _iniciarSocketPrimerPlano(String accessToken) {
    _socketPrimerPlano?.dispose();

    final socket = io.io(
      ConfGlobal.urlBaseSocket,
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .setAuth({'token': accessToken})
          .enableReconnection()
          .setReconnectionAttempts(999999)
          .setReconnectionDelay(2000)
          .setReconnectionDelayMax(15000)
          .disableAutoConnect()
          .build(),
    );

    socket.on('vigilancia:conteo', (payload) {
      _manejarConteoEnVivo(payload);
    });
    socket.on('alerta:nueva', (payload) {
      _manejarEventoAlerta('alerta:nueva', payload, mostrarNotifLocal: !kIsWeb);
    });
    socket.on('alerta:recordatorio', (payload) {
      _manejarEventoAlerta(
        'alerta:recordatorio',
        payload,
        mostrarNotifLocal: !kIsWeb,
      );
    });
    socket.on('alerta:actualizada', (payload) {
      _manejarEventoAlerta(
        'alerta:actualizada',
        payload,
        mostrarNotifLocal: !kIsWeb,
      );
    });

    _socketPrimerPlano = socket;
    socket.connect();
  }

  void _manejarConteoEnVivo(dynamic payload) {
    final mapa = payload is Map ? Map<String, dynamic>.from(payload) : null;
    if (mapa == null) return;
    final conteo = ConteoTiempoReal.desdeJson(mapa);
    if (conteo.idDispositivo.isEmpty) return;

    final previo = _ref.read(conteoWsPorDispositivoProvider)[conteo.idDispositivo];
    final cambioEstadoMonitoreo =
        previo != null &&
        (previo.estadoMonitoreo != conteo.estadoMonitoreo ||
            previo.deteccionActiva != conteo.deteccionActiva);

    final actual = Map<String, ConteoTiempoReal>.of(
      _ref.read(conteoWsPorDispositivoProvider),
    );
    actual[conteo.idDispositivo] = conteo;
    _ref.read(conteoWsPorDispositivoProvider.notifier).state = actual;

    if (!conteo.deteccionActiva) {
      unawaited(_ref.read(alarmaDesaparicionProvider.notifier).detener());
    }
    if (cambioEstadoMonitoreo) {
      _ref.invalidate(estadoVigilanciaProvider);
    }
  }

  void _manejarEventoAlerta(
    String evento,
    dynamic payload, {
    required bool mostrarNotifLocal,
  }) {
    final mapa = payload is Map ? Map<String, dynamic>.from(payload) : null;
    if (mapa != null) {
      final notificaciones = _ref.read(notificacionesLocalesProvider);
      final id = (mapa['id'] as String?) ?? 'alerta-conteo';
      final pausadas = _alertasPausadas;

      if (evento == 'alerta:nueva') {
        if (!pausadas && mostrarNotifLocal) {
          final detectadas = (mapa['conteoDetectado'] as num?)?.toInt();
          final esperadas = (mapa['conteoEsperado'] as num?)?.toInt();
          final cuerpo = (detectadas != null && esperadas != null)
              ? '$detectadas de $esperadas ovejas detectadas'
              : ((mapa['descripcion'] as String?) ??
                    'Faltan ovejas en el rebaño');

          notificaciones.mostrarAlertaConteo(
            alertaId: id,
            titulo: 'Alerta: Faltan ovejas',
            cuerpo: cuerpo,
          );
        }
      } else if (evento == 'alerta:recordatorio') {
        if (!pausadas) {
          final idDispositivo = (mapa['idDispositivoEdge'] as String?) ?? '';
          final nombreDisp = mapa['dispositivo'] is Map
              ? ((mapa['dispositivo'] as Map)['nombre'] as String?) ?? 'Cámara'
              : 'Cámara';
          final detectadas =
              (mapa['conteoActualDetectado'] as num?)?.toInt() ??
              (mapa['conteoDetectado'] as num?)?.toInt() ??
              0;
          final esperadas =
              (mapa['conteoActualEsperado'] as num?)?.toInt() ??
              (mapa['conteoEsperado'] as num?)?.toInt() ??
              0;
          final fecha =
              DateTime.tryParse(
                (mapa['recordatorioEn'] as String?) ??
                    (mapa['fechaDeteccion'] as String?) ??
                    '',
              ) ??
              DateTime.now();

          unawaited(
            _ref
                .read(alarmaDesaparicionProvider.notifier)
                .activar(
                  AlarmaDesaparicionActiva(
                    alertaId: id,
                    idDispositivo: idDispositivo,
                    nombreDispositivo: nombreDisp,
                    conteoDetectado: detectadas,
                    conteoEsperado: esperadas,
                    descripcion:
                        (mapa['descripcion'] as String?) ??
                        'Faltan ovejas en el monitoreo.',
                    fechaDeteccion: fecha,
                  ),
                ),
          );
        }
      } else if (evento == 'alerta:actualizada') {
        final estado = mapa['estado'] as String?;
        final normalizadaEn = mapa['normalizadaEn'];

        if (estado != 'PENDIENTE' || normalizadaEn != null) {
          unawaited(
            _ref
                .read(alarmaDesaparicionProvider.notifier)
                .detener(soloSiAlertaId: id),
          );
          if (mostrarNotifLocal) {
            notificaciones.cancelarAlerta(id);
          }
        }

        if (estado == 'PENDIENTE' &&
            normalizadaEn != null &&
            !pausadas &&
            mostrarNotifLocal) {
          final nombreDisp = mapa['dispositivo'] is Map
              ? ((mapa['dispositivo'] as Map)['nombre'] as String?) ?? 'Cámara'
              : 'Cámara';
          notificaciones.mostrarAlertaOclusion(
            alertaId: id,
            titulo: 'Posible oclusión: conteo normalizado',
            cuerpo: '$nombreDisp volvió al conteo esperado.',
          );
        }
      }
    }

    _invalidarProveedoresVigilancia();
  }

  void _alRecibirDatosDeTarea(Object data) {
    if (data is! Map) return;
    final evento = data['evento'];

    if (evento == 'token_renovado') {
      final token = data['accessToken'];
      if (token is String && token.isNotEmpty) {
        _ref.read(clienteApiProvider).usarToken(token);
      }
      return;
    }

    if (evento == 'vigilancia:conteo') {
      _manejarConteoEnVivo(data['payload']);
      return;
    }

    if (evento == 'alerta:nueva' ||
        evento == 'alerta:recordatorio' ||
        evento == 'alerta:actualizada') {
      // En Android el TaskHandler ya disparó la notificación local del sistema;
      // aquí solo activamos el modal/sonido en primer plano y refrescamos Riverpod.
      _manejarEventoAlerta(
        evento as String,
        data['payload'],
        mostrarNotifLocal: false,
      );
    }
  }

  void _sincronizarToken(String accessToken) {
    if (_idUsuarioActivo == null) return;

    if (_esAndroid) {
      FlutterForegroundTask.saveData(
        key: ClavesTareaAlertas.accessToken,
        value: accessToken,
      );
      FlutterForegroundTask.sendDataToTask({
        'tipo': 'actualizar_token',
        'accessToken': accessToken,
      });
    } else {
      final socket = _socketPrimerPlano;
      if (socket != null) {
        socket.auth = {'token': accessToken};
        if (!socket.connected) socket.connect();
      }
    }
  }

  void _invalidarProveedoresVigilancia() {
    _ref.invalidate(alertasPendientesProvider);
    _ref.invalidate(historialAlertasProvider);
    _ref.invalidate(estadoVigilanciaProvider);
  }

  void cerrar() {
    _subToken?.cancel();
    _socketPrimerPlano?.dispose();
    if (_esAndroid && _callbackRegistrado) {
      FlutterForegroundTask.removeTaskDataCallback(_alRecibirDatosDeTarea);
      _callbackRegistrado = false;
    }
  }
}

final coordinadorAlertasProvider = Provider<CoordinadorAlertasRealtime>((ref) {
  final coordinador = CoordinadorAlertasRealtime(ref);

  ref.listen(sesionProvider, (_, siguiente) {
    final sesion = siguiente.valueOrNull;
    unawaited(
      coordinador.sincronizarConSesion(sesion?.idUsuario, sesion?.accessToken),
    );
  }, fireImmediately: true);

  ref.listen<bool>(alertasPausadasProvider, (_, pausadas) {
    if (pausadas) {
      unawaited(ref.read(alarmaDesaparicionProvider.notifier).detener());
    }
    unawaited(coordinador.sincronizarPausa(pausadas));
  }, fireImmediately: true);

  ref.onDispose(coordinador.cerrar);
  return coordinador;
});
