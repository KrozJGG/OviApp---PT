import { z } from 'zod';
import { esquemaPaginacion } from '../../shared/paginacion';
import {
  AREA_MINIMA_ROI,
  LADO_MINIMO_BBOX_ROI,
  areaPoligono,
  dimensionesBbox,
  esPoligonoAutoIntersectado,
} from './alertas.geometria';

/**
 * Esquemas del Modulo 6 - Vigilancia y conteo de ovejas (IF2-SAL / IF5-ENT).
 *
 * El modelo de vision por computadora vive en el dispositivo edge: aqui se
 * valida el latido con el conteo actual que emite y la configuracion de Region
 * de Interes (ROI) definida por el Productor. Ni el predio ni el dispositivo
 * llegan por el cuerpo, salen siempre del contexto autenticado (RNF_08).
 */

const conteo = z
  .number('Debe ser un numero entero.')
  .int('Debe ser un numero entero.')
  .min(0, 'No puede ser negativo.');

/** Marca de tiempo emitida por el dispositivo. Se acepta con 'Z' o con desfase. */
const marcaDeTiempo = z.iso.datetime({
  offset: true,
  message: 'La marca de tiempo debe venir en formato ISO 8601.',
});

/** POST /edge/heartbeat - latido de presencia y conteo actual del dispositivo. */
export const esquemaHeartbeat = z.object({
  conteoActual: conteo.optional(),
  timestamp: marcaDeTiempo,
});

export type DatosHeartbeat = z.infer<typeof esquemaHeartbeat>;

const coordenadaNormalizada = z
  .number('Debe ser un numero.')
  .finite('Debe ser un numero finito.')
  .min(0, 'La coordenada debe estar entre 0 y 1.')
  .max(1, 'La coordenada debe estar entre 0 y 1.');

const esquemaPuntoNormalizado = z.object({
  x: coordenadaNormalizada,
  y: coordenadaNormalizada,
});

/** PUT /vigilancia/dispositivos/:id/roi - delimitacion de zona de deteccion. */
export const esquemaRegionInteres = z
  .object({
    tipo: z.enum(['RECTANGULO', 'POLIGONO'], 'El tipo de zona debe ser RECTANGULO o POLIGONO.'),
    puntos: z
      .array(esquemaPuntoNormalizado)
      .min(3, 'Debe tener al menos 3 puntos.')
      .max(20, 'No puede superar los 20 puntos.'),
  })
  .superRefine((val, ctx) => {
    if (val.tipo === 'RECTANGULO' && val.puntos.length !== 4) {
      ctx.addIssue({
        code: 'custom',
        path: ['puntos'],
        message: 'Un rectangulo debe tener exactamente 4 vertices.',
      });
      return;
    }

    if (esPoligonoAutoIntersectado(val.puntos)) {
      ctx.addIssue({
        code: 'custom',
        path: ['puntos'],
        message: 'Las lineas de la zona no pueden cruzarse.',
      });
      return;
    }

    const { ancho, alto } = dimensionesBbox(val.puntos);
    const area = areaPoligono(val.puntos);
    if (ancho < LADO_MINIMO_BBOX_ROI || alto < LADO_MINIMO_BBOX_ROI || area < AREA_MINIMA_ROI) {
      ctx.addIssue({
        code: 'custom',
        path: ['puntos'],
        message: 'El area seleccionada es demasiado pequena.',
      });
    }
  });

export type DatosRegionInteres = z.infer<typeof esquemaRegionInteres>;

const regexHoraHHmm = /^([01]\d|2[0-3]):[0-5]\d$/;

/** PUT /vigilancia/dispositivos/:id/horario - horario diario de deteccion del dispositivo. */
export const esquemaHorarioDeteccion = z
  .object({
    activo: z.boolean('Debe indicar si el horario de deteccion esta activo.'),
    horaInicio: z
      .string('La hora de inicio es obligatoria.')
      .regex(regexHoraHHmm, 'La hora de inicio debe tener formato HH:mm (24 horas).'),
    horaFin: z
      .string('La hora de fin es obligatoria.')
      .regex(regexHoraHHmm, 'La hora de fin debe tener formato HH:mm (24 horas).'),
  })
  .superRefine((val, ctx) => {
    if (val.activo && val.horaInicio === val.horaFin) {
      ctx.addIssue({
        code: 'custom',
        path: ['horaFin'],
        message: 'La hora de fin debe ser distinta a la hora de inicio.',
      });
    }
  });

export type DatosHorarioDeteccion = z.infer<typeof esquemaHorarioDeteccion>;

export const MODOS_PAUSA_DETECCION = ['INDEFINIDA', 'HASTA_FIN_TURNO'] as const;

/** PATCH /vigilancia/dispositivos/:id/pausa - pausa manual rapida o reanudacion del Productor. */
export const esquemaPausaDeteccion = z.object({
  pausada: z.boolean('Debe indicar si desea pausar o reanudar la deteccion.'),
  modo: z
    .enum(MODOS_PAUSA_DETECCION, 'El modo de pausa debe ser INDEFINIDA o HASTA_FIN_TURNO.')
    .optional(),
});

export type DatosPausaDeteccion = z.infer<typeof esquemaPausaDeteccion>;

export const ESTADOS_ALERTA = ['PENDIENTE', 'RESUELTA', 'DESCARTADA'] as const;
export const ESTADOS_CIERRE_ALERTA = ['RESUELTA', 'DESCARTADA'] as const;

/** GET /alertas - historial paginado con filtros opcionales por estado y rango de fechas. */
export const esquemaListadoAlertas = esquemaPaginacion.extend({
  estado: z.enum(ESTADOS_ALERTA, 'El estado de la alerta no es valido.').optional(),
  desde: z.iso.date('La fecha inicial del rango no es valida.').optional(),
  hasta: z.iso.date('La fecha final del rango no es valida.').optional(),
});

export type FiltrosListadoAlertas = z.infer<typeof esquemaListadoAlertas>;

/** PATCH /alertas/:id/estado - marca una alerta pendiente como RESUELTA o DESCARTADA. */
export const esquemaCambiarEstadoAlerta = z.object({
  estado: z.enum(
    ESTADOS_CIERRE_ALERTA,
    'El estado debe ser RESUELTA o DESCARTADA.',
  ),
});

export type DatosCambiarEstadoAlerta = z.infer<typeof esquemaCambiarEstadoAlerta>;
