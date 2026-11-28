import 'package:dio/dio.dart';

import '../../../core/red/api.dart';
import 'ciclo_reproductivo.dart';

/// Repositorio HTTP del módulo de Ciclo Reproductivo (`/api/v1/reproduccion`).
class ReproduccionRepositorio {
  ReproduccionRepositorio(this._dio);

  final Dio _dio;

  Future<ResumenReproduccion> obtenerResumen() async {
    final json = await _dio.traerMapa('/reproduccion/resumen');
    return ResumenReproduccion.desdeJson(json);
  }

  Future<List<CicloReproductivo>> listarCiclos({String estado = 'VIGENTES'}) async {
    final json = await _dio.traerMapa(
      '/reproduccion/ciclos',
      consulta: {'estado': estado},
    );
    final datos = json['datos'] as List<dynamic>? ?? const [];
    return datos
        .whereType<Map<String, dynamic>>()
        .map(CicloReproductivo.desdeJson)
        .toList(growable: false);
  }

  Future<CicloReproductivo> obtenerCiclo(String id) async {
    final json = await _dio.traerMapa('/reproduccion/ciclos/$id');
    return CicloReproductivo.desdeJson(json);
  }

  Future<CicloReproductivo> registrarEncaste({
    required String idMadre,
    String? idPadre,
    required String tipoEncaste,
    required DateTime fechaEncaste,
    String? observaciones,
  }) async {
    final json = await _dio.enviar(
      '/reproduccion/encastes',
      cuerpo: {
        'idMadre': idMadre,
        if (idPadre != null && idPadre.isNotEmpty) 'idPadre': idPadre,
        'tipoEncaste': tipoEncaste,
        'fechaEncaste': aIsoConOffset(fechaEncaste),
        if (observaciones != null && observaciones.trim().isNotEmpty)
          'observaciones': observaciones.trim(),
      },
    );
    return CicloReproductivo.desdeJson(json);
  }

  Future<CicloReproductivo> confirmarEncaste(
    String idCiclo, {
    DateTime? fechaEncaste,
    String? observaciones,
  }) async {
    final json = await _dio.parchar(
      '/reproduccion/ciclos/$idCiclo/confirmar-encaste',
      cuerpo: {
        if (fechaEncaste != null) 'fechaEncaste': aIsoConOffset(fechaEncaste),
        if (observaciones != null && observaciones.trim().isNotEmpty)
          'observaciones': observaciones.trim(),
      },
    );
    return CicloReproductivo.desdeJson(json);
  }

  Future<CicloReproductivo> registrarParto(
    String idCiclo, {
    required DateTime fechaParto,
    int? diasGestacion,
    String? observaciones,
    required List<DatosCriaParto> crias,
  }) async {
    final json = await _dio.enviar(
      '/reproduccion/ciclos/$idCiclo/parto',
      cuerpo: {
        'fechaParto': aIsoConOffset(fechaParto),
        'diasGestacion': ?diasGestacion,
        if (observaciones != null && observaciones.trim().isNotEmpty)
          'observaciones': observaciones.trim(),
        'crias': crias.map((c) => c.aJson()).toList(growable: false),
      },
    );
    return CicloReproductivo.desdeJson(json);
  }

  Future<CicloReproductivo> cancelarCiclo(
    String idCiclo, {
    required String motivo,
  }) async {
    final json = await _dio.parchar(
      '/reproduccion/ciclos/$idCiclo/cancelar',
      cuerpo: {'motivo': motivo.trim()},
    );
    return CicloReproductivo.desdeJson(json);
  }
}
