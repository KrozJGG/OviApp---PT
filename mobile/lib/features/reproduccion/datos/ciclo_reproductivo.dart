import '../../../core/red/json.dart';

/// Animal involucrado en un ciclo reproductivo (madre, padre o cría).
class AnimalReproduccion {
  const AnimalReproduccion({
    required this.id,
    required this.numeroOreja,
    required this.sexo,
    required this.estado,
    this.raza,
    this.color,
    this.pesoKg,
    this.fechaNacimiento,
    this.partosPrevios = 0,
  });

  final String id;
  final String numeroOreja;
  final String sexo;
  final String estado;
  final String? raza;
  final String? color;
  final double? pesoKg;
  final DateTime? fechaNacimiento;
  final int partosPrevios;

  /// Edad legible calculada desde [fechaNacimiento] si está disponible.
  String? get edadTexto {
    final nac = fechaNacimiento;
    if (nac == null) return null;
    final hoy = DateTime.now();
    var meses = (hoy.year - nac.year) * 12 + (hoy.month - nac.month);
    if (hoy.day < nac.day) meses -= 1;
    if (meses < 0) meses = 0;
    if (meses < 12) return '$meses ${meses == 1 ? 'mes' : 'meses'}';
    final anios = meses ~/ 12;
    return '$anios ${anios == 1 ? 'año' : 'años'}';
  }

  factory AnimalReproduccion.desdeJson(Map<String, dynamic> j) => AnimalReproduccion(
        id: (j['id'] as String?) ?? '',
        numeroOreja: (j['numeroOreja'] as String?) ?? '',
        sexo: (j['sexo'] as String?) ?? 'HEMBRA',
        estado: (j['estado'] as String?) ?? 'ACTIVO',
        raza: j['raza'] as String?,
        color: j['color'] as String?,
        pesoKg: decimalNulo(j['pesoKg']),
        fechaNacimiento: fechaSoloNulaDe(j['fechaNacimiento']),
        partosPrevios: enteroNulo(j['partosPrevios']) ?? 0,
      );
}

/// Última entrada de bitácora de la madre (mostrada en Ciclos Activos).
class UltimaNotaAnimal {
  const UltimaNotaAnimal({
    required this.id,
    required this.tipo,
    required this.titulo,
    required this.fecha,
    this.descripcion,
  });

  final String id;
  final String tipo;
  final String titulo;
  final DateTime fecha;
  final String? descripcion;

  factory UltimaNotaAnimal.desdeJson(Map<String, dynamic> j) => UltimaNotaAnimal(
        id: (j['id'] as String?) ?? '',
        tipo: (j['tipo'] as String?) ?? 'NOTA',
        titulo: (j['titulo'] as String?) ?? '',
        fecha: fechaDe(j['fecha']),
        descripcion: j['descripcion'] as String?,
      );
}

/// Cría nacida y dada de alta en un parto.
class CriaParto {
  const CriaParto({
    required this.id,
    required this.orden,
    required this.vigor,
    required this.animal,
    this.pesoNacerKg,
  });

  final String id;
  final int orden;
  final String vigor;
  final double? pesoNacerKg;
  final AnimalReproduccion animal;

  factory CriaParto.desdeJson(Map<String, dynamic> j) => CriaParto(
        id: (j['id'] as String?) ?? '',
        orden: enteroNulo(j['orden']) ?? 1,
        vigor: (j['vigor'] as String?) ?? 'BUENO',
        pesoNacerKg: decimalNulo(j['pesoNacerKg']),
        animal: AnimalReproduccion.desdeJson(
          (j['animal'] as Map<String, dynamic>?) ?? const {},
        ),
      );
}

/// Ciclo reproductivo completo (PROGRAMADO, ACTIVO, FINALIZADO o CANCELADO).
class CicloReproductivo {
  const CicloReproductivo({
    required this.id,
    required this.estado,
    required this.tipoEncaste,
    required this.fechaEncaste,
    required this.fechaPartoEstimada,
    required this.diasTranscurridos,
    required this.diasRestantes,
    required this.diasParaEncaste,
    required this.progresoPct,
    required this.etapaGestacional,
    required this.madre,
    this.padre,
    this.observaciones,
    this.idEventoEncaste,
    this.idEventoParto,
    this.encasteConfirmadoEn,
    this.fechaParto,
    this.diasGestacion,
    this.observacionesParto,
    this.motivoCancelacion,
    this.canceladoEn,
    this.ultimaNotaMadre,
    this.crias = const [],
  });

  final String id;
  final String estado;
  final String tipoEncaste;
  final DateTime fechaEncaste;
  final DateTime fechaPartoEstimada;
  final int diasTranscurridos;
  final int diasRestantes;
  final int diasParaEncaste;
  final double progresoPct;
  final String etapaGestacional;
  final AnimalReproduccion madre;
  final AnimalReproduccion? padre;
  final String? observaciones;
  final String? idEventoEncaste;
  final String? idEventoParto;
  final DateTime? encasteConfirmadoEn;
  final DateTime? fechaParto;
  final int? diasGestacion;
  final String? observacionesParto;
  final String? motivoCancelacion;
  final DateTime? canceladoEn;
  final UltimaNotaAnimal? ultimaNotaMadre;
  final List<CriaParto> crias;

  bool get estaActivo => estado == 'ACTIVO';
  bool get estaProgramado => estado == 'PROGRAMADO';
  bool get esPreParto => estaActivo && diasTranscurridos >= 143;
  bool get estaEnAlerta => estaActivo && diasTranscurridos >= 140;

  factory CicloReproductivo.desdeJson(Map<String, dynamic> j) => CicloReproductivo(
        id: (j['id'] as String?) ?? '',
        estado: (j['estado'] as String?) ?? 'ACTIVO',
        tipoEncaste: (j['tipoEncaste'] as String?) ?? 'MONTA_NATURAL',
        fechaEncaste: fechaDe(j['fechaEncaste']),
        fechaPartoEstimada: fechaSoloDe(j['fechaPartoEstimada']),
        diasTranscurridos: enteroNulo(j['diasTranscurridos']) ?? 0,
        diasRestantes: enteroNulo(j['diasRestantes']) ?? 150,
        diasParaEncaste: enteroNulo(j['diasParaEncaste']) ?? 0,
        progresoPct: decimalNulo(j['progresoPct']) ?? 0,
        etapaGestacional: (j['etapaGestacional'] as String?) ?? '',
        madre: AnimalReproduccion.desdeJson(
          (j['madre'] as Map<String, dynamic>?) ?? const {},
        ),
        padre: j['padre'] is Map<String, dynamic>
            ? AnimalReproduccion.desdeJson(j['padre'] as Map<String, dynamic>)
            : null,
        observaciones: j['observaciones'] as String?,
        idEventoEncaste: j['idEventoEncaste'] as String?,
        idEventoParto: j['idEventoParto'] as String?,
        encasteConfirmadoEn: fechaNulaDe(j['encasteConfirmadoEn']),
        fechaParto: fechaNulaDe(j['fechaParto']),
        diasGestacion: enteroNulo(j['diasGestacion']),
        observacionesParto: j['observacionesParto'] as String?,
        motivoCancelacion: j['motivoCancelacion'] as String?,
        canceladoEn: fechaNulaDe(j['canceladoEn']),
        ultimaNotaMadre: j['ultimaNotaMadre'] is Map<String, dynamic>
            ? UltimaNotaAnimal.desdeJson(j['ultimaNotaMadre'] as Map<String, dynamic>)
            : null,
        crias: (j['crias'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CriaParto.desdeJson)
            .toList(growable: false),
      );
}

/// Resumen del dashboard principal de Ciclo Reproductivo.
class ResumenReproduccion {
  const ResumenReproduccion({
    required this.predioNombre,
    required this.gestacionesActivas,
    required this.encastesProgramados,
    required this.partosProximos7Dias,
    required this.hembrasActivas,
    required this.alertasParto,
  });

  final String predioNombre;
  final int gestacionesActivas;
  final int encastesProgramados;
  final int partosProximos7Dias;
  final int hembrasActivas;
  final List<CicloReproductivo> alertasParto;

  factory ResumenReproduccion.desdeJson(Map<String, dynamic> j) => ResumenReproduccion(
        predioNombre: (j['predioNombre'] as String?) ?? 'Predio',
        gestacionesActivas: enteroNulo(j['gestacionesActivas']) ?? 0,
        encastesProgramados: enteroNulo(j['encastesProgramados']) ?? 0,
        partosProximos7Dias: enteroNulo(j['partosProximos7Dias']) ?? 0,
        hembrasActivas: enteroNulo(j['hembrasActivas']) ?? 0,
        alertasParto: (j['alertasParto'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CicloReproductivo.desdeJson)
            .toList(growable: false),
      );
}

/// Payload para dar de alta una cría durante el registro de parto.
class DatosCriaParto {
  const DatosCriaParto({
    required this.numeroOreja,
    required this.sexo,
    required this.vigor,
    this.pesoNacerKg,
    this.raza,
    this.color,
  });

  final String numeroOreja;
  final String sexo;
  final String vigor;
  final double? pesoNacerKg;
  final String? raza;
  final String? color;

  Map<String, dynamic> aJson() => {
        'numeroOreja': numeroOreja.trim(),
        'sexo': sexo,
        'vigor': vigor,
        if (pesoNacerKg != null) 'pesoNacerKg': pesoNacerKg,
        if (raza != null && raza!.trim().isNotEmpty) 'raza': raza!.trim(),
        if (color != null && color!.trim().isNotEmpty) 'color': color!.trim(),
      };
}

/// Fecha estimada referencial (+150 días calendario desde la fecha de encaste).
/// Usa aritmética de calendario y no `Duration(days: 150)` para no desplazarse
/// 1 hora en cambios de horario de Chile (DST).
DateTime calcularFechaPartoReferencial(DateTime fechaEncaste) {
  return DateTime(fechaEncaste.year, fechaEncaste.month, fechaEncaste.day + 150);
}

/// Formatea un [DateTime] local como ISO-8601 con offset explícito (`±HH:MM`),
/// requerido por los esquemas `z.iso.datetime({ offset: true })` del backend.
String aIsoConOffset(DateTime fecha) {
  final local = fecha.toLocal();
  final offset = local.timeZoneOffset;
  final signo = offset.isNegative ? '-' : '+';
  final abs = offset.abs();
  final hh = abs.inHours.toString().padLeft(2, '0');
  final mm = (abs.inMinutes % 60).toString().padLeft(2, '0');

  String d2(int n) => n.toString().padLeft(2, '0');
  final d4 = local.year.toString().padLeft(4, '0');

  return '$d4-${d2(local.month)}-${d2(local.day)}'
      'T${d2(local.hour)}:${d2(local.minute)}:${d2(local.second)}$signo$hh:$mm';
}
