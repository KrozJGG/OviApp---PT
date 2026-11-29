import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final notificacionesLocalesProvider = Provider<NotificacionesLocales>((ref) {
  final servicio = NotificacionesLocales();
  ref.onDispose(servicio.cerrar);
  return servicio;
});

/// Información extraída al tocar (o lanzar la app desde) una notificación.
class AccionNotificacion {
  const AccionNotificacion({
    required this.ruta,
    this.tipoEvento,
    this.alertaId,
    this.idDispositivo,
    this.nombreDispositivo,
  });

  final String ruta;
  final String? tipoEvento;
  final String? alertaId;
  final String? idDispositivo;
  final String? nombreDispositivo;

  bool get esDesaparicion => tipoEvento == 'desaparicion';
}

/// Servicio de notificaciones locales en 3 niveles para vigilancia:
/// 1. Déficit inicial (3 heartbeats): notificación estándar con vibración.
/// 2. Normalización / posible oclusión: notificación informativa estándar.
/// 3. Desaparición persistente (> 1 min): canal de alarma de máxima prioridad
///    con fullScreenIntent y sonido insistente (`FLAG_INSISTENT`).
class NotificacionesLocales {
  NotificacionesLocales({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String canalAlertasId = 'oviapp_alertas_criticas';
  static const String canalAlertasNombre = 'Alertas de vigilancia';
  static const String canalAlertasDescripcion =
      'Notificaciones cuando se detecta falta de ovejas o posible oclusión.';

  static const String canalAlarmaId = 'oviapp_alarma_desaparicion';
  static const String canalAlarmaNombre = 'Alarma de desaparición';
  static const String canalAlarmaDescripcion =
      'Alarma sonora continua ante posible desaparición persistente del rebaño.';

  /// `Notification.FLAG_INSISTENT` (0x00000004) en Android: repite el sonido
  /// hasta que el usuario interactúa con la notificación o se cancela.
  static const int _flagInsistent = 4;

  final FlutterLocalNotificationsPlugin _plugin;
  final _alTocarAccion = StreamController<AccionNotificacion>.broadcast();
  bool _inicializado = false;

  Stream<AccionNotificacion> get alTocarAccion => _alTocarAccion.stream;
  Stream<String> get alTocarRuta => _alTocarAccion.stream.map((a) => a.ruta);

  bool get _soportado =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Convierte un UUID de alerta en un ID entero positivo estable de 31 bits.
  static int idDeAlerta(String alertaId) => alertaId.hashCode & 0x7fffffff;

  Future<void> inicializar() async {
    if (_inicializado || !_soportado) return;

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const configuracion = InitializationSettings(android: android, iOS: darwin);

    await _plugin.initialize(
      configuracion,
      onDidReceiveNotificationResponse: _manejarRespuesta,
    );

    if (defaultTargetPlatform == TargetPlatform.android) {
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          canalAlertasId,
          canalAlertasNombre,
          description: canalAlertasDescripcion,
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
        ),
      );
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          canalAlarmaId,
          canalAlarmaNombre,
          description: canalAlarmaDescripcion,
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
          audioAttributesUsage: AudioAttributesUsage.alarm,
        ),
      );
    }

    _inicializado = true;
  }

  /// Solicita permisos de notificación y full-screen intent en Android 13+/14+.
  Future<void> solicitarPermisos() async {
    if (!_soportado) return;
    await inicializar();

    if (defaultTargetPlatform == TargetPlatform.android) {
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      try {
        await androidPlugin?.requestNotificationsPermission();
      } catch (_) {}
      try {
        await androidPlugin?.requestFullScreenIntentPermission();
      } catch (_) {}
    }
  }

  Future<AccionNotificacion?> accionDeLanzamientoInicial() async {
    if (!_soportado) return null;
    await inicializar();

    final detalles = await _plugin.getNotificationAppLaunchDetails();
    if (detalles == null || !detalles.didNotificationLaunchApp) return null;
    return _extraerAccion(detalles.notificationResponse?.payload);
  }

  Future<String?> rutaDeLanzamientoInicial() async =>
      (await accionDeLanzamientoInicial())?.ruta;

  /// Nivel 1 (3 heartbeats con déficit): notificación estándar con vibración.
  Future<void> mostrarAlertaConteo({
    required String alertaId,
    required String titulo,
    required String cuerpo,
  }) async {
    if (!_soportado) return;
    await inicializar();

    const detallesAndroid = AndroidNotificationDetails(
      canalAlertasId,
      canalAlertasNombre,
      channelDescription: canalAlertasDescripcion,
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      category: AndroidNotificationCategory.status,
      visibility: NotificationVisibility.public,
      ticker: 'Alerta de vigilancia OviApp',
    );
    const detallesDarwin = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    final payload = jsonEncode({
      'ruta': '/vigilancia',
      'alertaId': alertaId,
      'tipoEvento': 'conteo',
    });

    await _plugin.show(
      idDeAlerta(alertaId),
      titulo,
      cuerpo,
      const NotificationDetails(android: detallesAndroid, iOS: detallesDarwin),
      payload: payload,
    );
  }

  /// Nivel 2 (conteo normalizado): notificación de posible oclusión.
  Future<void> mostrarAlertaOclusion({
    required String alertaId,
    required String titulo,
    required String cuerpo,
  }) async {
    if (!_soportado) return;
    await inicializar();

    await cancelarAlarmaDesaparicion(alertaId);
    await _plugin.cancel(idDeAlerta(alertaId));

    const detallesAndroid = AndroidNotificationDetails(
      canalAlertasId,
      canalAlertasNombre,
      channelDescription: canalAlertasDescripcion,
      importance: Importance.high,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      category: AndroidNotificationCategory.status,
      visibility: NotificationVisibility.public,
      ticker: 'Conteo normalizado · Posible oclusión',
    );
    const detallesDarwin = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final payload = jsonEncode({
      'ruta': '/vigilancia',
      'alertaId': alertaId,
      'tipoEvento': 'oclusion',
    });

    await _plugin.show(
      idDeAlerta('$alertaId-oclusion'),
      titulo,
      cuerpo,
      const NotificationDetails(android: detallesAndroid, iOS: detallesDarwin),
      payload: payload,
    );
  }

  /// Nivel 3 (> 1 min con déficit): alarma insistente + fullScreenIntent en Android.
  Future<void> mostrarAlarmaDesaparicion({
    required String alertaId,
    required String idDispositivo,
    required String nombreDispositivo,
    required String titulo,
    required String cuerpo,
  }) async {
    if (!_soportado) return;
    await inicializar();

    final detallesAndroid = AndroidNotificationDetails(
      canalAlarmaId,
      canalAlarmaNombre,
      channelDescription: canalAlarmaDescripcion,
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
      fullScreenIntent: true,
      ongoing: true,
      autoCancel: true,
      category: AndroidNotificationCategory.alarm,
      audioAttributesUsage: AudioAttributesUsage.alarm,
      visibility: NotificationVisibility.public,
      additionalFlags: Int32List.fromList(<int>[_flagInsistent]),
      ticker: '¡Posible desaparición de ganado!',
    );
    const detallesDarwin = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: InterruptionLevel.critical,
    );

    final payload = jsonEncode({
      'ruta': '/vigilancia',
      'alertaId': alertaId,
      'idDispositivo': idDispositivo,
      'nombreDispositivo': nombreDispositivo,
      'tipoEvento': 'desaparicion',
    });

    await _plugin.show(
      idDeAlerta('$alertaId-desaparicion'),
      titulo,
      cuerpo,
      NotificationDetails(android: detallesAndroid, iOS: detallesDarwin),
      payload: payload,
    );
  }

  Future<void> cancelarAlarmaDesaparicion(String alertaId) async {
    if (!_soportado) return;
    await inicializar();
    await _plugin.cancel(idDeAlerta('$alertaId-desaparicion'));
  }

  Future<void> cancelarAlerta(String alertaId) async {
    if (!_soportado) return;
    await inicializar();
    await _plugin.cancel(idDeAlerta(alertaId));
    await _plugin.cancel(idDeAlerta('$alertaId-desaparicion'));
  }

  Future<void> cancelarTodas() async {
    if (!_soportado) return;
    await inicializar();
    await _plugin.cancelAll();
  }

  void _manejarRespuesta(NotificationResponse respuesta) {
    final accion = _extraerAccion(respuesta.payload);
    if (accion != null && !_alTocarAccion.isClosed) {
      _alTocarAccion.add(accion);
    }
  }

  static AccionNotificacion? _extraerAccion(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final datos = jsonDecode(payload);
      if (datos is Map<String, dynamic>) {
        return AccionNotificacion(
          ruta: (datos['ruta'] as String?) ?? '/vigilancia',
          tipoEvento: datos['tipoEvento'] as String?,
          alertaId: datos['alertaId'] as String?,
          idDispositivo: datos['idDispositivo'] as String?,
          nombreDispositivo: datos['nombreDispositivo'] as String?,
        );
      }
    } catch (_) {
      return const AccionNotificacion(ruta: '/vigilancia');
    }
    return const AccionNotificacion(ruta: '/vigilancia');
  }

  void cerrar() {
    _alTocarAccion.close();
  }
}
