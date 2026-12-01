/// Estado operativo del monitoreo IA calculado por el backend.
enum EstadoMonitoreo {
  activo,
  pausadoManual,
  fueraDeHorario;

  static EstadoMonitoreo desdeString(String? raw) => switch (raw) {
        'PAUSADO_MANUAL' => EstadoMonitoreo.pausadoManual,
        'FUERA_DE_HORARIO' => EstadoMonitoreo.fueraDeHorario,
        _ => EstadoMonitoreo.activo,
      };

  String get aCodigo => switch (this) {
        EstadoMonitoreo.activo => 'ACTIVO',
        EstadoMonitoreo.pausadoManual => 'PAUSADO_MANUAL',
        EstadoMonitoreo.fueraDeHorario => 'FUERA_DE_HORARIO',
      };
}

/// Configuración de horario diario de detección por dispositivo edge.
///
/// Soporta rangos diurnos (`08:00` – `19:00`) y nocturnos que cruzan la
/// medianoche (`20:00` – `07:00`).
class HorarioDeteccion {
  const HorarioDeteccion({
    required this.activo,
    required this.horaInicio,
    required this.horaFin,
  });

  final bool activo;
  final String horaInicio;
  final String horaFin;

  /// Valor sugerido inicial al abrir el configurador por primera vez.
  static const defecto = HorarioDeteccion(
    activo: false,
    horaInicio: '08:00',
    horaFin: '19:00',
  );

  bool get cruzaMedianoche =>
      _aMinutos(horaInicio) > _aMinutos(horaFin);

  bool get esValido => !activo || horaInicio != horaFin;

  String get resumen => activo ? '$horaInicio – $horaFin' : 'Continuo (24/7)';

  Map<String, dynamic> aJson() => {
        'activo': activo,
        'horaInicio': horaInicio,
        'horaFin': horaFin,
      };

  static HorarioDeteccion? desdeJsonNula(dynamic raw) {
    if (raw is! Map) return null;
    final activo = raw['activo'];
    final inicio = raw['horaInicio'];
    final fin = raw['horaFin'];
    if (activo is! bool || inicio is! String || fin is! String) return null;
    if (!_regexHora.hasMatch(inicio) || !_regexHora.hasMatch(fin)) return null;
    return HorarioDeteccion(
      activo: activo,
      horaInicio: inicio,
      horaFin: fin,
    );
  }

  static final _regexHora = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

  static int _aMinutos(String hhmm) {
    final partes = hhmm.split(':');
    return int.parse(partes[0]) * 60 + int.parse(partes[1]);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HorarioDeteccion &&
          activo == other.activo &&
          horaInicio == other.horaInicio &&
          horaFin == other.horaFin;

  @override
  int get hashCode => Object.hash(activo, horaInicio, horaFin);
}

/// Formatea un DateTime en hora local `HH:mm`.
String formatearHoraHHmm(DateTime fecha) {
  final local = fecha.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}
