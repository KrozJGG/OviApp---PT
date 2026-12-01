import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formato.dart';
import '../../core/proveedores.dart';
import '../../core/red/api.dart';
import '../../core/red/cliente_api.dart';
import '../../core/red/json.dart';
import '../../core/red/paginado.dart';
import 'datos/acceso_stream.dart';
import 'datos/alerta.dart';
import 'datos/horario_deteccion.dart';
import 'datos/region_interes.dart';

/// Actualización instantánea de conteo recibida por Socket.IO (`vigilancia:conteo`).
class ConteoTiempoReal {
  const ConteoTiempoReal({
    required this.idDispositivo,
    required this.conteoEsperado,
    required this.enLinea,
    this.conteoDetectado,
    this.ultimoHeartbeat,
    this.estadoMonitoreo = EstadoMonitoreo.activo,
    this.deteccionActiva = true,
    this.pausadaHasta,
    this.recibidoEn,
  });

  final String idDispositivo;
  final int? conteoDetectado;
  final int conteoEsperado;
  final bool enLinea;
  final DateTime? ultimoHeartbeat;
  final EstadoMonitoreo estadoMonitoreo;
  final bool deteccionActiva;
  final DateTime? pausadaHasta;
  final DateTime? recibidoEn;

  factory ConteoTiempoReal.desdeJson(Map<String, dynamic> j) {
    final estado = EstadoMonitoreo.desdeString(j['estadoMonitoreo'] as String?);
    final activa =
        (j['deteccionActiva'] as bool?) ?? (estado == EstadoMonitoreo.activo);
    return ConteoTiempoReal(
      idDispositivo: (j['idDispositivo'] as String?) ?? '',
      conteoDetectado: enteroNulo(j['conteoDetectado']),
      conteoEsperado: enteroNulo(j['conteoEsperado']) ?? 0,
      enLinea: (j['enLinea'] as bool?) ?? true,
      ultimoHeartbeat: fechaNulaDe(j['ultimoHeartbeat']),
      estadoMonitoreo: estado,
      deteccionActiva: activa,
      pausadaHasta: fechaNulaDe(j['pausadaHasta']),
      recibidoEn: DateTime.now(),
    );
  }
}

final conteoWsPorDispositivoProvider =
    StateProvider<Map<String, ConteoTiempoReal>>((ref) => const {});

/// IF2-SAL — estado del dispositivo edge y último conteo detectado.
/// Se refresca cada 15 s como respaldo; entre tanto, Socket.IO actualiza el
/// conteo al instante vía [conteoWsPorDispositivoProvider].
final estadoVigilanciaProvider = FutureProvider.autoDispose<EstadoVigilancia>((ref) async {
  final timer = Timer(const Duration(seconds: 15), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  final json = await ref.watch(dioProvider).traerMapa('/vigilancia/estado');
  return EstadoVigilancia.desdeJson(json);
});

/// Combina el estado base HTTP con los eventos en tiempo real de Socket.IO para
/// actualizar la barra fija y Vigilancia sin parpadeos de carga.
final estadoVigilanciaEnVivoProvider =
    Provider.autoDispose<AsyncValue<EstadoVigilancia>>((ref) {
  final base = ref.watch(estadoVigilanciaProvider);
  final enVivo = ref.watch(conteoWsPorDispositivoProvider);

  return base.whenData((estado) {
    if (enVivo.isEmpty) return estado;
    final dispositivos = estado.dispositivos.map((d) {
      final ws = enVivo[d.id];
      if (ws == null) return d;
      // Solo ignora el evento Socket.IO si su heartbeat es más viejo que el HTTP
      // y mantiene el mismo estado de monitoreo (si cambió el estado por acción
      // del Productor, prevalece la notificación más reciente).
      final hbBase = d.ultimoHeartbeat;
      final hbWs = ws.ultimoHeartbeat;
      final mismoEstado = ws.estadoMonitoreo == d.estadoMonitoreo &&
          ws.deteccionActiva == d.deteccionActiva;
      if (mismoEstado &&
          ws.enLinea &&
          hbBase != null &&
          hbWs != null &&
          hbWs.isBefore(hbBase)) {
        return d;
      }
      return DispositivoEdge(
        id: d.id,
        nombre: d.nombre,
        enLinea: ws.enLinea,
        ultimoHeartbeat: ws.enLinea ? (hbWs ?? d.ultimoHeartbeat) : null,
        ultimoConteo: ws.deteccionActiva
            ? (ws.conteoDetectado ?? d.ultimoConteo)
            : null,
        conteoEsperado: ws.conteoEsperado,
        estadoMonitoreo: ws.estadoMonitoreo,
        deteccionActiva: ws.deteccionActiva,
        horarioDeteccion: d.horarioDeteccion,
        deteccionPausada: ws.estadoMonitoreo == EstadoMonitoreo.pausadoManual &&
            ws.pausadaHasta == null,
        pausadaHasta: ws.pausadaHasta,
        horarioDeteccionUpdatedAt: d.horarioDeteccionUpdatedAt,
        regionInteres: d.regionInteres,
        regionInteresUpdatedAt: d.regionInteresUpdatedAt,
      );
    }).toList(growable: false);

    return EstadoVigilancia(dispositivos: dispositivos);
  });
});

/// Alertas actualmente PENDIENTE del predio. Se actualiza al instante via Socket.IO
/// (invalidado desde `CoordinadorAlertasRealtime`) y tambien en cada apertura.
final alertasPendientesProvider = FutureProvider.autoDispose<List<AlertaVigilancia>>((ref) async {
  final paginado = await ref.watch(dioProvider).traerPaginado<AlertaVigilancia>(
        '/alertas',
        AlertaVigilancia.desdeJson,
        consulta: const {'estado': 'PENDIENTE', 'tamano': 20},
      );
  return paginado.datos;
});

/// Filtros inmutables del Historial de Alertas.
class FiltroHistorialAlertas {
  const FiltroHistorialAlertas({
    this.estado,
    this.desde,
    this.hasta,
    this.pagina = 1,
    this.tamano = 20,
  });

  final String? estado;
  final DateTime? desde;
  final DateTime? hasta;
  final int pagina;
  final int tamano;

  Map<String, dynamic> aConsulta() => {
        if (estado != null) 'estado': estado,
        if (desde != null) 'desde': Fmt.iso(desde!),
        if (hasta != null) 'hasta': Fmt.iso(hasta!),
        'pagina': pagina,
        'tamano': tamano,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FiltroHistorialAlertas &&
          estado == other.estado &&
          desde == other.desde &&
          hasta == other.hasta &&
          pagina == other.pagina &&
          tamano == other.tamano;

  @override
  int get hashCode => Object.hash(estado, desde, hasta, pagina, tamano);
}

final historialAlertasProvider = FutureProvider.autoDispose
    .family<Paginado<AlertaVigilancia>, FiltroHistorialAlertas>((ref, filtro) async {
  return ref.watch(dioProvider).traerPaginado<AlertaVigilancia>(
        '/alertas',
        AlertaVigilancia.desdeJson,
        consulta: filtro.aConsulta(),
      );
});

final vigilanciaRepositorioProvider = Provider<VigilanciaRepositorio>(
  VigilanciaRepositorio.new,
);

class VigilanciaRepositorio {
  const VigilanciaRepositorio(this._ref);

  final Ref _ref;

  /// Pide permiso para ver la cámara en vivo y deja lista la URL del manifiesto.
  Future<AccesoStream> accesoStream(String idDispositivo) async {
    final dio = _ref.read(dioProvider);

    final json = await dio.enviar(
      '/streaming/token',
      cuerpo: {'idDispositivo': idDispositivo},
    );

    final url = Uri.parse('${dio.options.baseUrl}${json['url']}');

    try {
      await dio.get<String>(
        url.toString(),
        options: Options(responseType: ResponseType.plain),
      );
    } catch (e, s) {
      Error.throwWithStackTrace(comoErrorApi(e), s);
    }

    return AccesoStream(
      url: url,
      expiraEnSeg: (json['expiraEnSeg'] as num?)?.toInt() ?? 600,
    );
  }

  /// Guarda o reemplaza la Región de Interés del dispositivo (solo Productor).
  Future<void> guardarRegionInteres(String idDispositivo, RegionInteres roi) async {
    final dio = _ref.read(dioProvider);
    await dio.poner('/vigilancia/dispositivos/$idDispositivo/roi', cuerpo: roi.aJson());
    _ref.invalidate(estadoVigilanciaProvider);
  }

  /// Elimina la Región de Interés para volver al análisis de imagen completa.
  Future<void> eliminarRegionInteres(String idDispositivo) async {
    final dio = _ref.read(dioProvider);
    await dio.borrar('/vigilancia/dispositivos/$idDispositivo/roi');
    _ref.invalidate(estadoVigilanciaProvider);
  }

  /// Guarda el horario diario de detección del dispositivo (solo Productor).
  Future<void> guardarHorarioDeteccion(
    String idDispositivo,
    HorarioDeteccion horario,
  ) async {
    final dio = _ref.read(dioProvider);
    await dio.poner(
      '/vigilancia/dispositivos/$idDispositivo/horario',
      cuerpo: horario.aJson(),
    );
    _ref.invalidate(estadoVigilanciaProvider);
  }

  /// Pausa o reanuda manualmente la detección del dispositivo (solo Productor).
  /// `modo` puede ser `'INDEFINIDA'` o `'HASTA_FIN_TURNO'`.
  Future<void> actualizarPausaDeteccion(
    String idDispositivo, {
    required bool pausada,
    String? modo,
  }) async {
    final dio = _ref.read(dioProvider);
    await dio.parchar(
      '/vigilancia/dispositivos/$idDispositivo/pausa',
      cuerpo: {
        'pausada': pausada,
        if (pausada && modo != null) 'modo': modo,
      },
    );
    _ref.invalidate(estadoVigilanciaProvider);
  }

  /// Marca una alerta PENDIENTE como RESUELTA o DESCARTADA (Productor o Trabajador).
  Future<AlertaVigilancia> cambiarEstadoAlerta(String idAlerta, String estado) async {
    final dio = _ref.read(dioProvider);
    final json = await dio.parchar(
      '/alertas/$idAlerta/estado',
      cuerpo: {'estado': estado},
    );
    _ref.invalidate(alertasPendientesProvider);
    _ref.invalidate(historialAlertasProvider);
    return AlertaVigilancia.desdeJson(json);
  }
}
