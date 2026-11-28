import { z } from 'zod';

/**
 * Modulo de Gestion del Ciclo Reproductivo Ovino.
 *
 * Validaciones de entrada con mensajes legibles para el productor en terreno.
 */

export const TIPOS_ENCASTE = ['MONTA_NATURAL', 'INSEMINACION'] as const;
export const ESTADOS_CICLO = ['PROGRAMADO', 'ACTIVO', 'FINALIZADO', 'CANCELADO', 'VIGENTES'] as const;
export const VIGORES_CRIA = ['EXCELENTE', 'BUENO', 'DEBIL'] as const;
const SEXOS = ['MACHO', 'HEMBRA'] as const;

const textoOpcional = (max: number, etiqueta: string) =>
  z
    .string()
    .trim()
    .max(max, `${etiqueta} no puede superar los ${max} caracteres.`)
    .nullable()
    .optional();

const fechaHoraIso = (mensaje: string) =>
  z.iso.datetime({
    offset: true,
    error: mensaje,
  });

export const esquemaCrearEncaste = z
  .object({
    idMadre: z.uuid('La hembra seleccionada no es válida.'),
    idPadre: z.uuid('El carnero seleccionado no es válido.').nullable().optional(),
    tipoEncaste: z.enum(TIPOS_ENCASTE, 'Selecciona un tipo de encaste válido.'),
    fechaEncaste: fechaHoraIso('La fecha y hora del encaste no son válidas.'),
    observaciones: textoOpcional(1000, 'Las observaciones'),
  })
  .superRefine((datos, ctx) => {
    if (datos.tipoEncaste === 'MONTA_NATURAL' && !datos.idPadre) {
      ctx.addIssue({
        code: 'custom',
        path: ['idPadre'],
        message: 'Selecciona un carnero padre para la monta natural.',
      });
    }
  });

export type DatosCrearEncaste = z.infer<typeof esquemaCrearEncaste>;

export const esquemaConfirmarEncaste = z.object({
  fechaEncaste: fechaHoraIso('La fecha y hora de confirmación no son válidas.').optional(),
  observaciones: textoOpcional(1000, 'Las observaciones'),
});

export type DatosConfirmarEncaste = z.infer<typeof esquemaConfirmarEncaste>;

const esquemaCriaParto = z.object({
  numeroOreja: z
    .string()
    .trim()
    .min(1, 'El número de oreja de la cría es obligatorio.')
    .max(30, 'El número de oreja no puede superar los 30 caracteres.'),
  sexo: z.enum(SEXOS, 'El sexo de la cría debe ser MACHO o HEMBRA.'),
  pesoNacerKg: z
    .number()
    .positive('El peso al nacer debe ser mayor que cero.')
    .max(30, 'El peso al nacer no puede superar los 30 kg.')
    .nullable()
    .optional(),
  vigor: z.enum(VIGORES_CRIA, 'Selecciona un nivel de vigor válido.'),
  raza: textoOpcional(80, 'La raza'),
  color: textoOpcional(40, 'El color'),
});

export const esquemaRegistrarParto = z.object({
  fechaParto: fechaHoraIso('La fecha y hora del parto no son válidas.'),
  diasGestacion: z
    .number()
    .int('Los días de gestación deben ser un número entero.')
    .min(100, 'Los días de gestación deben ser al menos 100.')
    .max(180, 'Los días de gestación no pueden superar 180.')
    .optional(),
  observaciones: textoOpcional(1000, 'Las observaciones del parto'),
  crias: z
    .array(esquemaCriaParto)
    .min(1, 'Registra al menos una cría nacida.')
    .max(4, 'Se admiten hasta 4 crías por parto.'),
});

export type DatosRegistrarParto = z.infer<typeof esquemaRegistrarParto>;

export const esquemaCancelarCiclo = z.object({
  motivo: z
    .string()
    .trim()
    .min(3, 'Indica el motivo de cancelación (al menos 3 caracteres).')
    .max(500, 'El motivo no puede superar los 500 caracteres.'),
});

export type DatosCancelarCiclo = z.infer<typeof esquemaCancelarCiclo>;

export const esquemaListadoCiclos = z.object({
  estado: z.enum(ESTADOS_CICLO, 'Estado de ciclo no válido.').optional(),
});

export type FiltrosListadoCiclos = z.infer<typeof esquemaListadoCiclos>;
