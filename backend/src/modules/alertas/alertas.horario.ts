import {
  ZONA_HORARIA,
  fechaLocalISO,
  instanteLocal,
  minutosLocalesDelDia,
  sumarDias,
} from '../../shared/fechas';

/**
 * Reglas puras del horario diario de deteccion y pausa manual por dispositivo edge.
 *
 * El backend es la unica autoridad temporal: evalua la hora local del predio
 * (`America/Santiago`, respetando cambios de horario verano/invierno) y expone
 * el estado resultante tanto a la app como al motor `ia-engine`.
 */

export type EstadoMonitoreo = 'ACTIVO' | 'PAUSADO_MANUAL' | 'FUERA_DE_HORARIO';

export interface HorarioDeteccion {
  activo: boolean;
  /** Formato 24h "HH:mm" (00:00..23:59). */
  horaInicio: string;
  /** Formato 24h "HH:mm" (00:00..23:59). Puede ser menor que horaInicio (rango nocturno). */
  horaFin: string;
}

export interface ConfigMonitoreoDispositivo {
  horarioDeteccion: HorarioDeteccion | null;
  deteccionPausada: boolean;
  pausadaHasta: Date | null;
}

export interface ResultadoEstadoMonitoreo {
  estadoMonitoreo: EstadoMonitoreo;
  deteccionActiva: boolean;
  pausadaHastaVigente: Date | null;
}

const REGEX_HORA = /^([01]\d|2[0-3]):[0-5]\d$/;

/** Convierte una cadena "HH:mm" valida a minutos desde medianoche (0..1439). */
export function parsearHoraMinutos(hhmm: string): number {
  const [hStr, mStr] = hhmm.split(':');
  return Number(hStr) * 60 + Number(mStr);
}

/** Parsea defensivamente el JSONB `horario_deteccion` proveniente de PostgreSQL. */
export function parsearHorarioDeteccion(raw: unknown): HorarioDeteccion | null {
  if (!raw || typeof raw !== 'object') return null;
  const obj = raw as Record<string, unknown>;
  if (
    typeof obj.activo !== 'boolean' ||
    typeof obj.horaInicio !== 'string' ||
    typeof obj.horaFin !== 'string'
  ) {
    return null;
  }
  if (!REGEX_HORA.test(obj.horaInicio) || !REGEX_HORA.test(obj.horaFin)) {
    return null;
  }
  return {
    activo: obj.activo,
    horaInicio: obj.horaInicio,
    horaFin: obj.horaFin,
  };
}

/**
 * Indica si `ahora` cae dentro de la ventana diaria `[horaInicio, horaFin)`.
 *
 * - Si `horario.activo === false`, retorna `true` (monitoreo 24/7).
 * - Rango diurno (`inicio < fin`, ej. 08:00 a 19:00): activo en `[inicio, fin)`.
 * - Rango nocturno (`inicio > fin`, ej. 20:00 a 07:00): activo en `[inicio, 24:00) U [00:00, fin)`.
 */
export function estaDentroDeHorario(
  horario: HorarioDeteccion,
  ahora: Date = new Date(),
  zona = ZONA_HORARIA,
): boolean {
  if (!horario.activo) return true;

  const inicio = parsearHoraMinutos(horario.horaInicio);
  const fin = parsearHoraMinutos(horario.horaFin);
  if (inicio === fin) return true;

  const actual = minutosLocalesDelDia(ahora, zona);
  if (inicio < fin) {
    return actual >= inicio && actual < fin;
  }
  // Rango que cruza medianoche (ej. 20:00 -> 07:00)
  return actual >= inicio || actual < fin;
}

/**
 * Calcula el instante en que termina la ventana de deteccion actualmente en curso.
 * Retorna `null` si el horario esta inactivo o si `ahora` esta fuera de la ventana.
 */
export function calcularFinVentanaActual(
  horario: HorarioDeteccion | null,
  ahora: Date = new Date(),
  zona = ZONA_HORARIA,
): Date | null {
  if (!horario || !horario.activo) return null;
  if (!estaDentroDeHorario(horario, ahora, zona)) return null;

  const inicio = parsearHoraMinutos(horario.horaInicio);
  const fin = parsearHoraMinutos(horario.horaFin);
  if (inicio === fin) return null;

  const hoy = fechaLocalISO(ahora, zona);
  if (inicio < fin) {
    return instanteLocal(hoy, horario.horaFin, zona);
  }

  // Rango nocturno (inicio > fin): si ya pasamos `inicio` hoy, termina manana a `horaFin`.
  const actual = minutosLocalesDelDia(ahora, zona);
  const fechaFin = actual >= inicio ? sumarDias(hoy, 1) : hoy;
  return instanteLocal(fechaFin, horario.horaFin, zona);
}

/**
 * Determina el estado efectivo de monitoreo de un dispositivo en `ahora`.
 *
 * Precedencia:
 * 1. Pausa manual indefinida (`deteccionPausada === true`) -> PAUSADO_MANUAL.
 * 2. Pausa manual temporal vigente (`pausadaHasta > ahora`) -> PAUSADO_MANUAL.
 * 3. Horario activo y fuera de ventana -> FUERA_DE_HORARIO.
 * 4. Caso contrario -> ACTIVO.
 */
export function evaluarEstadoMonitoreo(
  config: ConfigMonitoreoDispositivo,
  ahora: Date = new Date(),
  zona = ZONA_HORARIA,
): ResultadoEstadoMonitoreo {
  if (config.deteccionPausada) {
    return {
      estadoMonitoreo: 'PAUSADO_MANUAL',
      deteccionActiva: false,
      pausadaHastaVigente: null,
    };
  }

  if (config.pausadaHasta !== null && config.pausadaHasta.getTime() > ahora.getTime()) {
    return {
      estadoMonitoreo: 'PAUSADO_MANUAL',
      deteccionActiva: false,
      pausadaHastaVigente: config.pausadaHasta,
    };
  }

  if (config.horarioDeteccion?.activo && !estaDentroDeHorario(config.horarioDeteccion, ahora, zona)) {
    return {
      estadoMonitoreo: 'FUERA_DE_HORARIO',
      deteccionActiva: false,
      pausadaHastaVigente: null,
    };
  }

  return {
    estadoMonitoreo: 'ACTIVO',
    deteccionActiva: true,
    pausadaHastaVigente: null,
  };
}
