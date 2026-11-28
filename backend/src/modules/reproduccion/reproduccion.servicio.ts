import type {
  EstadoAnimal,
  EstadoCicloReproductivo,
  SexoAnimal,
  TipoEncaste,
  VigorCria,
} from '../../generated/prisma/enums';
import type { Prisma } from '../../generated/prisma/client';
import type { ContextoUsuario } from '../../shared/contexto';
import { prisma, type ClienteDb, type TX } from '../../shared/db';
import { ErrorConflicto, ErrorNoEncontrado, ErrorReglaNegocio } from '../../shared/errores';
import { aFechaSolo, diferenciaDias, fechaLocalISO, sumarDias } from '../../shared/fechas';
import {
  marcarEventoEliminado,
  registrarAlta,
  registrarEventoReproductivoEnAnimales,
} from '../bitacora/bitacora.servicio';
import type {
  DatosCancelarCiclo,
  DatosConfirmarEncaste,
  DatosCrearEncaste,
  DatosRegistrarParto,
  FiltrosListadoCiclos,
} from './reproduccion.esquemas';

/**
 * Modulo de Gestion del Ciclo Reproductivo Ovino.
 *
 * Reglas de dominio:
 * - Valor teorico referencial de gestacion: 150 dias (solo para seguimiento y
 *   analisis; NO se crea evento PARTO en calendario hasta que el parto ocurra).
 * - Encaste con fecha hoy o anterior -> Evento(ENCASTE, REALIZADO) + Ciclo ACTIVO.
 * - Encaste con fecha futura -> Evento(ENCASTE, PROGRAMADO) + Ciclo PROGRAMADO
 *   (requiere confirmacion manual cuando ocurra para iniciar el conteo).
 * - Una hembra solo puede tener un ciclo vigente (PROGRAMADO o ACTIVO) a la vez.
 * - Al registrar el parto: cierra el ciclo, crea Evento(PARTO, REALIZADO) en
 *   Calendario, da de alta cada cria como Animal activo y registra trazabilidad
 *   en la bitacora de madre, padre (si existe) y cada cria.
 */

export const DIAS_GESTACION_REFERENCIAL = 150;
export const DIAS_VENTANA_ALERTA = 140;
export const DIAS_PROXIMOS_7 = 143;

// ─── DTOs ────────────────────────────────────────────────────────────────────

export interface AnimalReproduccionDto {
  id: string;
  numeroOreja: string;
  sexo: SexoAnimal;
  raza: string | null;
  color: string | null;
  pesoKg: number | null;
  fechaNacimiento: Date | null;
  estado: EstadoAnimal;
}

export interface MadreReproduccionDto extends AnimalReproduccionDto {
  partosPrevios: number;
}

export interface UltimaNotaAnimalDto {
  id: string;
  tipo: string;
  titulo: string;
  descripcion: string | null;
  fecha: Date;
}

export interface CriaPartoDto {
  id: string;
  orden: number;
  pesoNacerKg: number | null;
  vigor: VigorCria;
  animal: AnimalReproduccionDto;
}

export interface CicloReproductivoDto {
  id: string;
  estado: EstadoCicloReproductivo;
  tipoEncaste: TipoEncaste;
  fechaEncaste: Date;
  fechaPartoEstimada: Date;
  observaciones: string | null;
  idEventoEncaste: string | null;
  idEventoParto: string | null;
  encasteConfirmadoEn: Date | null;
  fechaParto: Date | null;
  diasGestacion: number | null;
  observacionesParto: string | null;
  motivoCancelacion: string | null;
  canceladoEn: Date | null;
  /** Calculados al vuelo respecto a la fecha local del predio. */
  diasTranscurridos: number;
  diasRestantes: number;
  diasParaEncaste: number;
  progresoPct: number;
  etapaGestacional: string;
  madre: MadreReproduccionDto;
  padre: AnimalReproduccionDto | null;
  ultimaNotaMadre: UltimaNotaAnimalDto | null;
  crias: CriaPartoDto[];
  creadoEn: Date;
  actualizadoEn: Date;
}

export interface ResumenReproduccionDto {
  predioNombre: string;
  gestacionesActivas: number;
  encastesProgramados: number;
  partosProximos7Dias: number;
  hembrasActivas: number;
  alertasParto: CicloReproductivoDto[];
}

const selectAnimal = {
  id: true,
  numeroOreja: true,
  sexo: true,
  raza: true,
  color: true,
  pesoKg: true,
  fechaNacimiento: true,
  estado: true,
} as const;

const inclusionCiclo = {
  madre: { select: selectAnimal },
  padre: { select: selectAnimal },
  crias: {
    orderBy: { orden: 'asc' as const },
    include: { animal: { select: selectAnimal } },
  },
} satisfies Prisma.CicloReproductivoInclude;

type CicloConRelaciones = Prisma.CicloReproductivoGetPayload<{
  include: typeof inclusionCiclo;
}>;

// ─── Helpers de calculo y formateo ───────────────────────────────────────────

function normalizarTexto(v: string | null | undefined): string | null {
  if (v === undefined || v === null) return null;
  const limpio = v.trim();
  return limpio.length === 0 ? null : limpio;
}

function aAnimalDto(a: {
  id: string;
  numeroOreja: string;
  sexo: SexoAnimal;
  raza: string | null;
  color: string | null;
  pesoKg: unknown;
  fechaNacimiento: Date | null;
  estado: EstadoAnimal;
}): AnimalReproduccionDto {
  return {
    id: a.id,
    numeroOreja: a.numeroOreja,
    sexo: a.sexo,
    raza: a.raza,
    color: a.color,
    pesoKg: a.pesoKg === null || a.pesoKg === undefined ? null : Number(a.pesoKg),
    fechaNacimiento: a.fechaNacimiento,
    estado: a.estado,
  };
}

function etapaDe(estado: EstadoCicloReproductivo, diasTranscurridos: number): string {
  if (estado === 'PROGRAMADO') return 'Encaste programado';
  if (estado === 'FINALIZADO') return 'Parto registrado';
  if (estado === 'CANCELADO') return 'Ciclo cancelado';
  if (diasTranscurridos < 51) return 'Gestación temprana';
  if (diasTranscurridos < 101) return 'Fase media';
  if (diasTranscurridos < 143) return 'Etapa fetal tardía';
  return 'Pre-parto inminente';
}

function etiquetaTipoEncaste(tipo: TipoEncaste): string {
  return tipo === 'MONTA_NATURAL' ? 'Monta natural' : 'Inseminación';
}

function etiquetaVigor(vigor: VigorCria): string {
  switch (vigor) {
    case 'EXCELENTE':
      return 'Excelente';
    case 'BUENO':
      return 'Bueno';
    case 'DEBIL':
      return 'Débil';
  }
}

function etiquetaProlificidad(n: number): string {
  switch (n) {
    case 1:
      return 'Parto único (1 cría)';
    case 2:
      return 'Parto mellizo (2 crías)';
    case 3:
      return 'Parto trillizo (3 crías)';
    default:
      return `Parto múltiple (${n} crías)`;
  }
}

async function enriquecerCiclos(
  db: ClienteDb,
  ciclos: CicloConRelaciones[],
): Promise<CicloReproductivoDto[]> {
  if (ciclos.length === 0) return [];

  const hoy = fechaLocalISO();
  const idMadres = [...new Set(ciclos.map((c) => c.idMadre))];

  const [conteosPartos, notasRecientes] = await Promise.all([
    db.cicloReproductivo.groupBy({
      by: ['idMadre'],
      where: { idMadre: { in: idMadres }, estado: 'FINALIZADO' },
      _count: { id: true },
    }),
    db.bitacoraEntrada.findMany({
      where: { idAnimal: { in: idMadres } },
      orderBy: [{ fechaEvento: 'desc' }, { createdAt: 'desc' }],
      distinct: ['idAnimal'],
      select: {
        id: true,
        idAnimal: true,
        tipo: true,
        titulo: true,
        descripcion: true,
        fechaEvento: true,
      },
    }),
  ]);

  const partosPorMadre = new Map(conteosPartos.map((r) => [r.idMadre, r._count.id]));
  const notaPorMadre = new Map<string, UltimaNotaAnimalDto>(
    notasRecientes.map((n) => [
      n.idAnimal,
      {
        id: n.id,
        tipo: n.tipo,
        titulo: n.titulo,
        descripcion: n.descripcion,
        fecha: n.fechaEvento,
      },
    ]),
  );

  return ciclos.map((c) => {
    const diaEncaste = fechaLocalISO(c.fechaEncaste);
    const diffDesdeEncaste = diferenciaDias(diaEncaste, hoy);

    let diasTranscurridos = 0;
    let diasRestantes = DIAS_GESTACION_REFERENCIAL;
    let diasParaEncaste = 0;
    let progresoPct = 0;

    if (c.estado === 'PROGRAMADO') {
      diasParaEncaste = Math.max(0, diferenciaDias(hoy, diaEncaste));
    } else if (c.estado === 'ACTIVO') {
      diasTranscurridos = Math.max(0, diffDesdeEncaste);
      diasRestantes = DIAS_GESTACION_REFERENCIAL - diasTranscurridos;
      progresoPct = Math.min(
        100,
        Math.round((diasTranscurridos / DIAS_GESTACION_REFERENCIAL) * 1000) / 10,
      );
    } else if (c.estado === 'FINALIZADO') {
      diasTranscurridos = c.diasGestacion ?? Math.max(0, diffDesdeEncaste);
      diasRestantes = 0;
      progresoPct = 100;
    }

    return {
      id: c.id,
      estado: c.estado,
      tipoEncaste: c.tipoEncaste,
      fechaEncaste: c.fechaEncaste,
      fechaPartoEstimada: c.fechaPartoEstimada,
      observaciones: c.observaciones,
      idEventoEncaste: c.idEventoEncaste,
      idEventoParto: c.idEventoParto,
      encasteConfirmadoEn: c.encasteConfirmadoEn,
      fechaParto: c.fechaParto,
      diasGestacion: c.diasGestacion,
      observacionesParto: c.observacionesParto,
      motivoCancelacion: c.motivoCancelacion,
      canceladoEn: c.canceladoEn,
      diasTranscurridos,
      diasRestantes,
      diasParaEncaste,
      progresoPct,
      etapaGestacional: etapaDe(c.estado, diasTranscurridos),
      madre: {
        ...aAnimalDto(c.madre),
        partosPrevios: partosPorMadre.get(c.idMadre) ?? 0,
      },
      padre: c.padre ? aAnimalDto(c.padre) : null,
      ultimaNotaMadre: notaPorMadre.get(c.idMadre) ?? null,
      crias: c.crias.map((cr) => ({
        id: cr.id,
        orden: cr.orden,
        pesoNacerKg: cr.pesoNacerKg === null ? null : Number(cr.pesoNacerKg),
        vigor: cr.vigor,
        animal: aAnimalDto(cr.animal),
      })),
      creadoEn: c.createdAt,
      actualizadoEn: c.updatedAt,
    };
  });
}

async function leerCiclo(db: ClienteDb, id: string): Promise<CicloReproductivoDto> {
  const ciclo = await db.cicloReproductivo.findUniqueOrThrow({
    where: { id },
    include: inclusionCiclo,
  });
  const [dto] = await enriquecerCiclos(db, [ciclo]);
  return dto!;
}

// ─── Consultas ───────────────────────────────────────────────────────────────

export async function obtenerResumen(ctx: ContextoUsuario): Promise<ResumenReproduccionDto> {
  const [predio, ciclosActivos, encastesProgramados, hembrasActivas] = await Promise.all([
    prisma.predio.findUniqueOrThrow({
      where: { id: ctx.idPredio },
      select: { nombre: true },
    }),
    prisma.cicloReproductivo.findMany({
      where: { idPredio: ctx.idPredio, estado: 'ACTIVO' },
      include: inclusionCiclo,
      orderBy: { fechaEncaste: 'asc' },
    }),
    prisma.cicloReproductivo.count({
      where: { idPredio: ctx.idPredio, estado: 'PROGRAMADO' },
    }),
    prisma.animal.count({
      where: { idPredio: ctx.idPredio, estado: 'ACTIVO', sexo: 'HEMBRA' },
    }),
  ]);

  const activosDto = await enriquecerCiclos(prisma, ciclosActivos);
  const partosProximos7Dias = activosDto.filter(
    (c) => c.diasTranscurridos >= DIAS_PROXIMOS_7,
  ).length;
  const alertasParto = activosDto
    .filter((c) => c.diasTranscurridos >= DIAS_VENTANA_ALERTA)
    .sort((a, b) => b.diasTranscurridos - a.diasTranscurridos);

  return {
    predioNombre: predio.nombre,
    gestacionesActivas: activosDto.length,
    encastesProgramados,
    partosProximos7Dias,
    hembrasActivas,
    alertasParto,
  };
}

export async function listarCiclos(
  ctx: ContextoUsuario,
  filtros: FiltrosListadoCiclos,
): Promise<CicloReproductivoDto[]> {
  const estadoWhere: Prisma.CicloReproductivoWhereInput =
    filtros.estado === 'VIGENTES' || !filtros.estado
      ? { estado: { in: ['ACTIVO', 'PROGRAMADO'] } }
      : { estado: filtros.estado };

  const ciclos = await prisma.cicloReproductivo.findMany({
    where: { idPredio: ctx.idPredio, ...estadoWhere },
    include: inclusionCiclo,
    orderBy: [{ estado: 'asc' }, { fechaEncaste: 'asc' }],
  });

  return enriquecerCiclos(prisma, ciclos);
}

export async function obtenerCiclo(
  ctx: ContextoUsuario,
  id: string,
): Promise<CicloReproductivoDto> {
  const ciclo = await prisma.cicloReproductivo.findFirst({
    where: { id, idPredio: ctx.idPredio },
    include: inclusionCiclo,
  });
  if (!ciclo) {
    throw new ErrorNoEncontrado('No se encontró el ciclo reproductivo solicitado.');
  }
  const [dto] = await enriquecerCiclos(prisma, [ciclo]);
  return dto!;
}

// ─── Registrar Encaste ───────────────────────────────────────────────────────

export async function registrarEncaste(
  ctx: ContextoUsuario,
  datos: DatosCrearEncaste,
): Promise<CicloReproductivoDto> {
  const fechaEncaste = new Date(datos.fechaEncaste);
  const diaEncaste = fechaLocalISO(fechaEncaste);
  const hoy = fechaLocalISO();
  const esFuturo = diaEncaste > hoy;
  const estadoCiclo: EstadoCicloReproductivo = esFuturo ? 'PROGRAMADO' : 'ACTIVO';
  const estadoEvento = esFuturo ? 'PROGRAMADO' : 'REALIZADO';
  const fechaPartoEstimadaIso = sumarDias(diaEncaste, DIAS_GESTACION_REFERENCIAL);
  const observaciones = normalizarTexto(datos.observaciones);

  return prisma.$transaction(async (tx: TX) => {
    const madre = await tx.animal.findFirst({
      where: { id: datos.idMadre, idPredio: ctx.idPredio },
      select: { id: true, numeroOreja: true, sexo: true, estado: true },
    });
    if (!madre || madre.estado !== 'ACTIVO') {
      throw new ErrorReglaNegocio(
        'MADRE_INVALIDA',
        'La hembra seleccionada no existe o no está activa en este predio.',
      );
    }
    if (madre.sexo !== 'HEMBRA') {
      throw new ErrorReglaNegocio(
        'SEXO_INVALIDO',
        `El animal #${madre.numeroOreja} es macho; selecciona una hembra reproductora.`,
      );
    }

    const cicloVigente = await tx.cicloReproductivo.findFirst({
      where: { idMadre: madre.id, estado: { in: ['PROGRAMADO', 'ACTIVO'] } },
      select: { id: true, estado: true },
    });
    if (cicloVigente) {
      throw new ErrorConflicto(
        'CICLO_ACTIVO_EXISTENTE',
        `La hembra #${madre.numeroOreja} ya tiene un ciclo reproductivo ${cicloVigente.estado === 'PROGRAMADO' ? 'programado' : 'activo'}.`,
      );
    }

    let padre: { id: string; numeroOreja: string; sexo: SexoAnimal; estado: EstadoAnimal } | null =
      null;
    if (datos.idPadre) {
      padre = await tx.animal.findFirst({
        where: { id: datos.idPadre, idPredio: ctx.idPredio },
        select: { id: true, numeroOreja: true, sexo: true, estado: true },
      });
      if (!padre || padre.estado !== 'ACTIVO') {
        throw new ErrorReglaNegocio(
          'PADRE_INVALIDO',
          'El carnero seleccionado no existe o no está activo en este predio.',
        );
      }
      if (padre.sexo !== 'MACHO') {
        throw new ErrorReglaNegocio(
          'SEXO_INVALIDO',
          `El animal #${padre.numeroOreja} es hembra; selecciona un carnero macho.`,
        );
      }
    }

    const animalesEvento = padre ? [madre.id, padre.id] : [madre.id];
    const resumenPadre = padre ? ` con carnero #${padre.numeroOreja}` : '';
    const descripcionEvento = [
      `${etiquetaTipoEncaste(datos.tipoEncaste)} de hembra #${madre.numeroOreja}${resumenPadre}.`,
      esFuturo
        ? 'Encaste programado (pendiente de confirmación).'
        : `Ciclo gestacional iniciado (referencia 150 días: ${fechaPartoEstimadaIso}).`,
      observaciones,
    ]
      .filter(Boolean)
      .join(' ');

    // 1. Evento ENCASTE en Calendario (REALIZADO si hoy/pasado, PROGRAMADO si futuro).
    const eventoEncaste = await tx.evento.create({
      data: {
        idPredio: ctx.idPredio,
        idCreador: ctx.idUsuario,
        tipo: 'ENCASTE',
        estado: estadoEvento,
        fechaInicio: fechaEncaste,
        descripcion: descripcionEvento,
      },
      select: { id: true },
    });

    await tx.eventoAnimal.createMany({
      data: animalesEvento.map((idAnimal) => ({ idEvento: eventoEncaste.id, idAnimal })),
    });

    // 2. CicloReproductivo (ACTIVO si hoy/pasado, PROGRAMADO si futuro).
    const ciclo = await tx.cicloReproductivo.create({
      data: {
        idPredio: ctx.idPredio,
        idMadre: madre.id,
        idPadre: padre?.id ?? null,
        idCreador: ctx.idUsuario,
        tipoEncaste: datos.tipoEncaste,
        fechaEncaste,
        fechaPartoEstimada: aFechaSolo(fechaPartoEstimadaIso),
        estado: estadoCiclo,
        observaciones,
        idEventoEncaste: eventoEncaste.id,
      },
      select: { id: true },
    });

    // 3. Bitacora append-only de cada animal involucrado (madre y padre).
    const tituloBitacora = esFuturo ? 'Encaste programado' : 'Encaste registrado';
    await registrarEventoReproductivoEnAnimales(tx, {
      idAnimales: [madre.id],
      idUsuario: ctx.idUsuario,
      idEvento: eventoEncaste.id,
      titulo: tituloBitacora,
      descripcion: [
        `${etiquetaTipoEncaste(datos.tipoEncaste)}${resumenPadre}.`,
        esFuturo
          ? 'Pendiente de confirmación para iniciar el ciclo gestacional.'
          : `Parto estimado referencial (150 d): ${fechaPartoEstimadaIso}.`,
        observaciones,
      ]
        .filter(Boolean)
        .join(' '),
      datos: {
        tipoEvento: 'ENCASTE',
        cicloId: ciclo.id,
        rol: 'MADRE',
        estadoCiclo,
        tipoEncaste: datos.tipoEncaste,
        padreOreja: padre?.numeroOreja ?? null,
        fechaPartoEstimada: fechaPartoEstimadaIso,
      },
      fechaEvento: fechaEncaste,
    });

    if (padre) {
      await registrarEventoReproductivoEnAnimales(tx, {
        idAnimales: [padre.id],
        idUsuario: ctx.idUsuario,
        idEvento: eventoEncaste.id,
        titulo: tituloBitacora,
        descripcion: [
          `${etiquetaTipoEncaste(datos.tipoEncaste)} como carnero padre con hembra #${madre.numeroOreja}.`,
          observaciones,
        ]
          .filter(Boolean)
          .join(' '),
        datos: {
          tipoEvento: 'ENCASTE',
          cicloId: ciclo.id,
          rol: 'PADRE',
          estadoCiclo,
          tipoEncaste: datos.tipoEncaste,
          madreOreja: madre.numeroOreja,
          fechaPartoEstimada: fechaPartoEstimadaIso,
        },
        fechaEvento: fechaEncaste,
      });
    }

    return leerCiclo(tx, ciclo.id);
  });
}

// ─── Confirmar Encaste Programado ────────────────────────────────────────────

export async function confirmarEncaste(
  ctx: ContextoUsuario,
  idCiclo: string,
  datos: DatosConfirmarEncaste,
): Promise<CicloReproductivoDto> {
  return prisma.$transaction(async (tx: TX) => {
    const ciclo = await tx.cicloReproductivo.findFirst({
      where: { id: idCiclo, idPredio: ctx.idPredio },
      include: {
        madre: { select: { id: true, numeroOreja: true, estado: true } },
        padre: { select: { id: true, numeroOreja: true } },
      },
    });
    if (!ciclo) {
      throw new ErrorNoEncontrado('No se encontró el ciclo reproductivo solicitado.');
    }
    if (ciclo.estado !== 'PROGRAMADO') {
      throw new ErrorConflicto(
        'CICLO_NO_PROGRAMADO',
        'Solo se pueden confirmar encastes que estén en estado programado.',
      );
    }
    if (ciclo.madre.estado !== 'ACTIVO') {
      throw new ErrorReglaNegocio(
        'MADRE_INACTIVA',
        `La hembra #${ciclo.madre.numeroOreja} ya no está activa en el rebaño.`,
      );
    }

    const ahora = new Date();
    const fechaEfectiva = datos.fechaEncaste ? new Date(datos.fechaEncaste) : ahora;
    const diaEfectivo = fechaLocalISO(fechaEfectiva);
    if (diaEfectivo > fechaLocalISO(ahora)) {
      throw new ErrorReglaNegocio(
        'FECHA_FUTURA',
        'La fecha de confirmación del encaste no puede ser posterior a hoy.',
      );
    }

    const fechaPartoEstimadaIso = sumarDias(diaEfectivo, DIAS_GESTACION_REFERENCIAL);
    const observacionesFinal =
      datos.observaciones !== undefined
        ? normalizarTexto(datos.observaciones)
        : ciclo.observaciones;

    await tx.cicloReproductivo.update({
      where: { id: ciclo.id },
      data: {
        estado: 'ACTIVO',
        fechaEncaste: fechaEfectiva,
        fechaPartoEstimada: aFechaSolo(fechaPartoEstimadaIso),
        observaciones: observacionesFinal,
        encasteConfirmadoEn: ahora,
        idConfirmadorEncaste: ctx.idUsuario,
      },
    });

    if (ciclo.idEventoEncaste) {
      await tx.evento.update({
        where: { id: ciclo.idEventoEncaste },
        data: {
          estado: 'REALIZADO',
          fechaInicio: fechaEfectiva,
        },
      });
    }

    const animales = ciclo.padre ? [ciclo.madre.id, ciclo.padre.id] : [ciclo.madre.id];
    const resumenPadre = ciclo.padre ? ` con carnero #${ciclo.padre.numeroOreja}` : '';
    await registrarEventoReproductivoEnAnimales(tx, {
      idAnimales: animales,
      idUsuario: ctx.idUsuario,
      idEvento: ciclo.idEventoEncaste,
      titulo: 'Encaste confirmado',
      descripcion: [
        `Se confirmó el encaste de hembra #${ciclo.madre.numeroOreja}${resumenPadre}. Ciclo gestacional activo (parto estimado referencial: ${fechaPartoEstimadaIso}).`,
        observacionesFinal,
      ]
        .filter(Boolean)
        .join(' '),
      datos: {
        tipoEvento: 'ENCASTE',
        accion: 'CONFIRMACION_ENCASTE',
        cicloId: ciclo.id,
        fechaPartoEstimada: fechaPartoEstimadaIso,
      },
      fechaEvento: fechaEfectiva,
    });

    return leerCiclo(tx, ciclo.id);
  });
}

// ─── Registrar Parto (cierre de ciclo + alta de crias + evento PARTO) ────────

export async function registrarParto(
  ctx: ContextoUsuario,
  idCiclo: string,
  datos: DatosRegistrarParto,
): Promise<CicloReproductivoDto> {
  const fechaParto = new Date(datos.fechaParto);
  const diaParto = fechaLocalISO(fechaParto);
  const hoy = fechaLocalISO();

  if (diaParto > hoy) {
    throw new ErrorReglaNegocio(
      'FECHA_FUTURA',
      'La fecha del parto no puede ser posterior a hoy.',
    );
  }

  // Validar que no haya numeros de oreja repetidos entre las crias del mismo parto.
  const orejas = datos.crias.map((c) => c.numeroOreja.trim());
  const setOrejas = new Set(orejas.map((o) => o.toLowerCase()));
  if (setOrejas.size !== orejas.length) {
    throw new ErrorReglaNegocio(
      'OREJA_DUPLICADA_FORMULARIO',
      'No puede haber dos crías con el mismo número de oreja en el mismo parto.',
    );
  }

  const observacionesParto = normalizarTexto(datos.observaciones);

  return prisma.$transaction(async (tx: TX) => {
    const ciclo = await tx.cicloReproductivo.findFirst({
      where: { id: idCiclo, idPredio: ctx.idPredio },
      include: {
        madre: { select: { id: true, numeroOreja: true, raza: true, estado: true } },
        padre: { select: { id: true, numeroOreja: true } },
      },
    });
    if (!ciclo) {
      throw new ErrorNoEncontrado('No se encontró el ciclo reproductivo solicitado.');
    }
    if (ciclo.estado !== 'ACTIVO') {
      throw new ErrorConflicto(
        'CICLO_NO_ACTIVO',
        ciclo.estado === 'PROGRAMADO'
          ? 'Primero confirma que el encaste se realizó antes de registrar un parto.'
          : 'Este ciclo reproductivo ya fue cerrado.',
      );
    }

    const diaEncaste = fechaLocalISO(ciclo.fechaEncaste);
    if (diaParto < diaEncaste) {
      throw new ErrorReglaNegocio(
        'FECHA_PARTO_ANTERIOR',
        'La fecha del parto no puede ser anterior a la fecha de encaste.',
      );
    }

    // Verificar que los numeros de oreja de las crias no existan en el predio.
    const existentes = await tx.animal.findMany({
      where: { idPredio: ctx.idPredio, numeroOreja: { in: orejas } },
      select: { numeroOreja: true },
    });
    if (existentes.length > 0) {
      const repetidas = existentes.map((e) => `#${e.numeroOreja}`).join(', ');
      throw new ErrorConflicto(
        'OREJA_DUPLICADA',
        `Ya existen animales en el predio con el número de oreja: ${repetidas}.`,
      );
    }

    const diasCalculados = Math.max(0, diferenciaDias(diaEncaste, diaParto));
    const diasGestacion = datos.diasGestacion ?? diasCalculados;

    // 1. Alta automatica de cada cria viva como Animal activo en el Rebano.
    const criasCreadas: Array<{
      idAnimal: string;
      numeroOreja: string;
      sexo: SexoAnimal;
      pesoNacerKg: number | null;
      vigor: VigorCria;
      orden: number;
    }> = [];

    for (let i = 0; i < datos.crias.length; i += 1) {
      const c = datos.crias[i]!;
      const numeroOreja = c.numeroOreja.trim();
      const razaCria = normalizarTexto(c.raza) ?? ciclo.madre.raza ?? null;
      const colorCria = normalizarTexto(c.color);
      const pesoNacerKg = c.pesoNacerKg ?? null;

      const animal = await tx.animal.create({
        data: {
          idPredio: ctx.idPredio,
          idRegistrador: ctx.idUsuario,
          numeroOreja,
          sexo: c.sexo,
          raza: razaCria,
          color: colorCria,
          pesoKg: pesoNacerKg,
          fechaNacimiento: aFechaSolo(diaParto),
          descripcion: `Cría de madre #${ciclo.madre.numeroOreja}${ciclo.padre ? ` y carnero #${ciclo.padre.numeroOreja}` : ''} · Vigor al nacer: ${etiquetaVigor(c.vigor)}.`,
        },
      });

      await tx.criaParto.create({
        data: {
          idCiclo: ciclo.id,
          idAnimal: animal.id,
          orden: i + 1,
          pesoNacerKg,
          vigor: c.vigor,
        },
      });

      // RF_06.a - entrada ALTA del nuevo animal.
      await registrarAlta(tx, {
        idAnimal: animal.id,
        idUsuario: ctx.idUsuario,
        numeroOreja: animal.numeroOreja,
        datosIniciales: {
          numeroOreja: animal.numeroOreja,
          sexo: animal.sexo,
          raza: animal.raza,
          color: animal.color,
          pesoKg: pesoNacerKg,
          fechaNacimiento: diaParto,
          origen: 'PARTO',
          cicloId: ciclo.id,
          madreOreja: ciclo.madre.numeroOreja,
          padreOreja: ciclo.padre?.numeroOreja ?? null,
        },
      });

      criasCreadas.push({
        idAnimal: animal.id,
        numeroOreja,
        sexo: c.sexo,
        pesoNacerKg,
        vigor: c.vigor,
        orden: i + 1,
      });
    }

    const resumenCrias = criasCreadas
      .map(
        (cr) =>
          `#${cr.numeroOreja} (${cr.sexo === 'MACHO' ? 'Macho' : 'Hembra'}${cr.pesoNacerKg !== null ? `, ${cr.pesoNacerKg} kg` : ''}, vigor ${etiquetaVigor(cr.vigor)})`,
      )
      .join('; ');

    const descripcionParto = [
      `${etiquetaProlificidad(criasCreadas.length)} de madre #${ciclo.madre.numeroOreja} (${diasGestacion} días de gestación, ref. 150 d).`,
      `Crías: ${resumenCrias}.`,
      observacionesParto,
    ]
      .filter(Boolean)
      .join(' ');

    // 2. Evento PARTO (REALIZADO) en el Calendario con todos los animales involucrados.
    const eventoParto = await tx.evento.create({
      data: {
        idPredio: ctx.idPredio,
        idCreador: ctx.idUsuario,
        tipo: 'PARTO',
        estado: 'REALIZADO',
        fechaInicio: fechaParto,
        descripcion: descripcionParto,
      },
      select: { id: true },
    });

    const todosLosAnimales = [
      ciclo.madre.id,
      ...(ciclo.padre ? [ciclo.padre.id] : []),
      ...criasCreadas.map((cr) => cr.idAnimal),
    ];

    await tx.eventoAnimal.createMany({
      data: todosLosAnimales.map((idAnimal) => ({ idEvento: eventoParto.id, idAnimal })),
    });

    // 3. Cierre del ciclo reproductivo.
    await tx.cicloReproductivo.update({
      where: { id: ciclo.id },
      data: {
        estado: 'FINALIZADO',
        idEventoParto: eventoParto.id,
        fechaParto,
        diasGestacion,
        observacionesParto,
        idRegistradorParto: ctx.idUsuario,
      },
    });

    // 4. Entradas de bitacora para madre, padre (si existe) y cada cria.
    await registrarEventoReproductivoEnAnimales(tx, {
      idAnimales: [ciclo.madre.id],
      idUsuario: ctx.idUsuario,
      idEvento: eventoParto.id,
      titulo: `Parto registrado · ${etiquetaProlificidad(criasCreadas.length)}`,
      descripcion: descripcionParto,
      datos: {
        tipoEvento: 'PARTO',
        cicloId: ciclo.id,
        rol: 'MADRE',
        diasGestacion,
        diasReferenciales: DIAS_GESTACION_REFERENCIAL,
        crias: criasCreadas.map((cr) => ({
          idAnimal: cr.idAnimal,
          numeroOreja: cr.numeroOreja,
          sexo: cr.sexo,
          pesoNacerKg: cr.pesoNacerKg,
          vigor: cr.vigor,
        })),
      },
      fechaEvento: fechaParto,
    });

    if (ciclo.padre) {
      await registrarEventoReproductivoEnAnimales(tx, {
        idAnimales: [ciclo.padre.id],
        idUsuario: ctx.idUsuario,
        idEvento: eventoParto.id,
        titulo: `Nacimiento de crías · Madre #${ciclo.madre.numeroOreja}`,
        descripcion: [
          `${etiquetaProlificidad(criasCreadas.length)} como carnero padre con hembra #${ciclo.madre.numeroOreja}.`,
          `Crías: ${resumenCrias}.`,
        ].join(' '),
        datos: {
          tipoEvento: 'PARTO',
          cicloId: ciclo.id,
          rol: 'PADRE',
          madreOreja: ciclo.madre.numeroOreja,
          criasOrejas: criasCreadas.map((cr) => cr.numeroOreja),
        },
        fechaEvento: fechaParto,
      });
    }

    for (const cr of criasCreadas) {
      await registrarEventoReproductivoEnAnimales(tx, {
        idAnimales: [cr.idAnimal],
        idUsuario: ctx.idUsuario,
        idEvento: eventoParto.id,
        titulo: 'Nacimiento registrado',
        descripcion: [
          `Nacido de madre #${ciclo.madre.numeroOreja}${ciclo.padre ? ` y carnero #${ciclo.padre.numeroOreja}` : ''}.`,
          cr.pesoNacerKg !== null ? `Peso al nacer: ${cr.pesoNacerKg} kg.` : null,
          `Vigor: ${etiquetaVigor(cr.vigor)}.`,
          observacionesParto,
        ]
          .filter(Boolean)
          .join(' '),
        datos: {
          tipoEvento: 'PARTO',
          cicloId: ciclo.id,
          rol: 'CRIA',
          madreOreja: ciclo.madre.numeroOreja,
          padreOreja: ciclo.padre?.numeroOreja ?? null,
          pesoNacerKg: cr.pesoNacerKg,
          vigor: cr.vigor,
        },
        fechaEvento: fechaParto,
      });
    }

    return leerCiclo(tx, ciclo.id);
  });
}

// ─── Cancelar Ciclo ──────────────────────────────────────────────────────────

export async function cancelarCiclo(
  ctx: ContextoUsuario,
  idCiclo: string,
  datos: DatosCancelarCiclo,
): Promise<CicloReproductivoDto> {
  const motivo = datos.motivo.trim();
  const ahora = new Date();

  return prisma.$transaction(async (tx: TX) => {
    const ciclo = await tx.cicloReproductivo.findFirst({
      where: { id: idCiclo, idPredio: ctx.idPredio },
      include: {
        madre: { select: { id: true, numeroOreja: true } },
        padre: { select: { id: true, numeroOreja: true } },
      },
    });
    if (!ciclo) {
      throw new ErrorNoEncontrado('No se encontró el ciclo reproductivo solicitado.');
    }
    if (ciclo.estado !== 'ACTIVO' && ciclo.estado !== 'PROGRAMADO') {
      throw new ErrorConflicto(
        'CICLO_YA_CERRADO',
        'Este ciclo reproductivo ya está cerrado y no se puede cancelar.',
      );
    }

    const eraProgramado = ciclo.estado === 'PROGRAMADO';

    await tx.cicloReproductivo.update({
      where: { id: ciclo.id },
      data: {
        estado: 'CANCELADO',
        motivoCancelacion: motivo,
        canceladoEn: ahora,
      },
    });

    // Si era un encaste programado a futuro, retirar el evento del Calendario (borrado logico).
    if (eraProgramado && ciclo.idEventoEncaste) {
      await tx.evento.update({
        where: { id: ciclo.idEventoEncaste },
        data: { estado: 'ELIMINADO', eliminadoEn: ahora },
      });
      await marcarEventoEliminado(tx, ciclo.idEventoEncaste);
    }

    const animales = ciclo.padre ? [ciclo.madre.id, ciclo.padre.id] : [ciclo.madre.id];
    await registrarEventoReproductivoEnAnimales(tx, {
      idAnimales: animales,
      idUsuario: ctx.idUsuario,
      idEvento: null,
      titulo: eraProgramado ? 'Encaste programado cancelado' : 'Ciclo reproductivo cancelado',
      descripcion: `Motivo: ${motivo}`,
      datos: {
        accion: 'CANCELACION_CICLO',
        cicloId: ciclo.id,
        estadoAnterior: ciclo.estado,
        motivo,
      },
      fechaEvento: ahora,
    });

    return leerCiclo(tx, ciclo.id);
  });
}
