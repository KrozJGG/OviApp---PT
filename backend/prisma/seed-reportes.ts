import 'dotenv/config';
import { randomUUID } from 'node:crypto';
import bcrypt from 'bcryptjs';
import { PrismaPg } from '@prisma/adapter-pg';
import { PrismaClient, type Prisma } from '../src/generated/prisma/client';
import type {
  EstadoEvento,
  MotivoBaja,
  SexoAnimal,
  TipoEvento,
} from '../src/generated/prisma/enums';

/**
 * Seed masivo para probar el panel de Reportes (RF23/RF24).
 *
 * Genera ~12 meses de historia con estacionalidad realista (encaste en otoño,
 * partos y esquila en primavera, mortalidad en invierno, ventas en marzo/abril
 * y fin de año) para que las series mensuales, tasas y rankings tengan forma.
 *
 *   npm run db:seed:reportes
 *
 * Es DESTRUCTIVO (trunca todo, igual que `db:seed`) y determinista: dos
 * corridas el mismo dia producen el mismo dataset. Credenciales identicas al
 * seed demo: manuel@oviapp.cl / Ovi2026!
 */

if (process.env.NODE_ENV === 'production') {
  console.error('seed-reportes: se niega a correr con NODE_ENV=production.');
  process.exit(1);
}

const adapter = new PrismaPg({ connectionString: process.env.DATABASE_URL! });
const prisma = new PrismaClient({ adapter });

const PASSWORD_DEMO = 'Ovi2026!';
const API_KEY_NORTE = 'edge_hatonorte.7f3a91c4e08b45d2a6f1';
const API_KEY_SUR = 'edge_hatosur.1b2c3d4e5f60718293a4';

const N_ACTIVOS = 18;
const N_INACTIVOS = 8;
const DIAS_HISTORIA = 364;
const DIAS_FUTURO = 45;

// ── Utilidades deterministas ────────────────────────────────────────────────

function prng(semilla: number): () => number {
  let s = semilla >>> 0;
  return () => {
    s = (s * 1_664_525 + 1_013_904_223) >>> 0;
    return s / 0x1_0000_0000;
  };
}

const azar = prng(20261129);
const entre = (a: number, b: number): number => a + azar() * (b - a);
const entero = (a: number, b: number): number => Math.floor(entre(a, b + 1));
const elegir = <T>(arr: readonly T[]): T => arr[Math.floor(azar() * arr.length)]!;

function ponderado<T>(opciones: ReadonlyArray<readonly [T, number]>): T {
  const total = opciones.reduce((suma, [, p]) => suma + p, 0);
  let r = azar() * total;
  for (const [valor, p] of opciones) {
    r -= p;
    if (r <= 0) return valor;
  }
  return opciones[opciones.length - 1]![0];
}

function muestra<T>(arr: readonly T[], n: number): T[] {
  const copia = [...arr];
  const k = Math.min(n, copia.length);
  for (let i = 0; i < k; i += 1) {
    const j = i + Math.floor(azar() * (copia.length - i));
    [copia[i], copia[j]] = [copia[j]!, copia[i]!];
  }
  return copia.slice(0, k);
}

function lotes<T>(arr: readonly T[], tamano = 1500): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < arr.length; i += tamano) out.push(arr.slice(i, i + tamano));
  return out;
}

// ── Fechas: "hoy" se calcula en la zona del predio (America/Santiago) ───────

const AHORA = new Date();
const hoyIso = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Santiago' }).format(AHORA);
const [anioHoy, mesHoy, diaHoy] = hoyIso.split('-').map(Number) as [number, number, number];
const BASE_MS = Date.UTC(anioHoy, mesHoy - 1, diaHoy);
const DIA_MS = 86_400_000;
const HORA_MS = 3_600_000;

/** Medianoche UTC de hace `o` dias (columnas @db.Date). */
const diaSolo = (o: number): Date => new Date(BASE_MS - o * DIA_MS);

/** Instante de hace `o` dias a la `horaUtc` (11-20 UTC cae el mismo dia en Santiago). */
const instante = (o: number, horaUtc: number): Date =>
  new Date(BASE_MS - o * DIA_MS + horaUtc * HORA_MS);

/** Igual que `instante`, pero nunca en el futuro (para hechos ya ocurridos). */
const instantePasado = (o: number, horaUtc: number): Date =>
  new Date(Math.min(instante(o, horaUtc).getTime(), AHORA.getTime() - HORA_MS));

const mesDe = (o: number): number => diaSolo(o).getUTCMonth() + 1;

/** Muestrea un offset de dias con probabilidad proporcional al peso del mes. */
function diaEstacional(max: number, peso: (mes: number) => number, min = 0): number {
  const PESO_MAX = 4;
  for (;;) {
    const o = entero(min, max);
    if (azar() * PESO_MAX < peso(mesDe(o))) return o;
  }
}

// ── Catalogos ───────────────────────────────────────────────────────────────

const RAZAS = [
  ['Suffolk', 30],
  ['Merino', 25],
  ['Corriedale', 20],
  ['Romney Marsh', 10],
  ['Criolla', 8],
  ['Texel', 7],
] as const;
const COLORES = ['Blanco', 'Blanco con manchas', 'Negro', 'Café claro', 'Gris'] as const;

const PESO_ALTA = (mes: number): number =>
  ({ 3: 2.5, 4: 2, 6: 0.6, 7: 0.8, 8: 2.5, 9: 3.5, 10: 3, 11: 1.5 })[mes] ?? 1;

const PESO_BAJA: Record<MotivoBaja, (mes: number) => number> = {
  VENTA: (mes) => ({ 3: 3.5, 4: 3.5, 5: 2, 11: 2.5, 12: 2.5 })[mes] ?? 0.8,
  FAENA: (mes) => ({ 12: 3, 1: 2.5, 4: 2 })[mes] ?? 0.7,
  MUERTE: (mes) => ({ 6: 3.2, 7: 3.5, 8: 3, 9: 2 })[mes] ?? 0.6,
};

const TIPOS_EVENTO: TipoEvento[] = ['ESQUILA', 'ENCASTE', 'PARTO', 'ATENCION_SANITARIA', 'OTRO'];

/** Eventos esperados por mes calendario para cada tipo. */
function frecuenciaMensual(tipo: TipoEvento, mes: number): number {
  switch (tipo) {
    case 'ESQUILA':
      return [10, 11, 12, 1].includes(mes) ? (mes === 11 ? 3 : 2) : 0;
    case 'ENCASTE':
      return [3, 4, 5].includes(mes) ? (mes === 4 ? 3 : 2) : 0;
    case 'PARTO':
      return [8, 9, 10].includes(mes) ? (mes === 9 ? 4 : 3) : mes === 11 ? 1 : 0;
    case 'ATENCION_SANITARIA':
      return mes === 3 || mes === 9 ? 6 : 3;
    case 'OTRO':
      return 1.5;
  }
}

const DESCRIPCIONES_EVENTO: Record<TipoEvento, string[]> = {
  ESQUILA: ['Esquila general del rebaño', 'Esquila lote hembras', 'Esquila lote machos', 'Esquila pre-parto'],
  ENCASTE: ['Encaste lote hembras adultas', 'Encaste con carnero Suffolk', 'Encaste lote primerizas', 'Encaste inseminación'],
  PARTO: ['Partos potrero maternidad', 'Registro de partos lote A', 'Partos lote primerizas', 'Partos de la semana'],
  ATENCION_SANITARIA: [
    'Vacunación clostridial',
    'Desparasitación interna',
    'Baño antiparasitario externo',
    'Control podal',
    'Visita veterinaria de rutina',
    'Vitaminas y minerales',
  ],
  OTRO: ['Traslado de potrero', 'Pesaje del lote', 'Selección y apartado', 'Revisión de dentadura'],
};

const TAREAS: Array<readonly [string, string]> = [
  ['Revisar cercos', 'Recorrer el perímetro y reparar tramos caídos.'],
  ['Reponer sal mineral', 'Bebederos y saladeros de los potreros activos.'],
  ['Rotar rebaño de potrero', 'Evitar sobrepastoreo.'],
  ['Limpiar bebederos', 'Limpieza de cañerías y flotadores.'],
  ['Preparar galpón de esquila', 'Limpiar y habilitar el galpón.'],
  ['Comprar antiparasitario', 'Para la próxima desparasitación.'],
  ['Revisar caravanas', 'Verificar números de oreja activos.'],
  ['Contar rebaño en potrero', 'Conteo manual para cruzar con la cámara.'],
  ['Reparar corral de manejo', 'Revisar puertas y mangas.'],
  ['Revisar estado de pasturas', 'Medir altura y cobertura del pasto.'],
  ['Cargar fardos al galpón', 'Reserva de forraje para invierno.'],
  ['Mantención de la cámara', 'Limpiar lente y revisar conexión.'],
  ['Apartar corderos para venta', 'Selección por peso.'],
  ['Revisar madres próximas a parir', 'Ronda diaria en el potrero maternidad.'],
  ['Desinfectar instalaciones', 'Corral, manga y bebederos.'],
  ['Actualizar registro SAG', 'Movimientos y bajas del mes.'],
];

const NOTAS = [
  'Se observa leve cojera en la pata trasera derecha.',
  'Buen estado corporal en la revisión de hoy.',
  'Se aparta para observación por falta de apetito.',
  'Ganancia de peso sostenida en el último control.',
  'Se detecta mastitis leve, se inicia tratamiento.',
  'Condición corporal baja, se refuerza suplementación.',
  'Revisión de dentadura sin novedades.',
  'Se reubica en lote de engorda.',
];

const ESPECIES_MOD = ['pesoKg', 'color'] as const;

// ── Tipos locales ───────────────────────────────────────────────────────────

interface AnimalSeed {
  id: string;
  numeroOreja: string;
  sexo: SexoAnimal;
  raza: string;
  color: string;
  pesoKg: number;
  fechaNacimiento: Date;
  idRegistrador: string;
  /** Dias atras en que se dio de alta. */
  diaAlta: number;
  /** Dias atras de la baja, o null si sigue activo. */
  diaBaja: number | null;
  motivo: MotivoBaja | null;
}

/** El animal ya existia y seguia en el rebano el dia `o` (dias atras). */
const existeEn = (a: AnimalSeed, o: number): boolean =>
  a.diaAlta > o && (a.diaBaja === null || a.diaBaja < o);

// ── Main ────────────────────────────────────────────────────────────────────

async function main(): Promise<void> {
  console.log(`Fecha base (America/Santiago): ${hoyIso}`);
  console.log('Limpiando datos anteriores...');
  // TRUNCATE no dispara los triggers de fila: el guardian append-only de la
  // bitacora (RF_06) no bloquea el reseteo. CASCADE arrastra todo lo que
  // cuelga de predio (usuarios, animales, eventos, tareas, edge, ciclos...).
  await prisma.$executeRawUnsafe(`TRUNCATE TABLE "predio" RESTART IDENTITY CASCADE`);

  // ── Predios y usuarios ────────────────────────────────────────────────────
  const predio = await prisma.predio.create({
    data: { nombre: 'Fundo El Manzano', ubicacion: 'Ñuble, Región de Ñuble' },
  });
  const otroPredio = await prisma.predio.create({
    data: { nombre: 'Fundo Los Maitenes', ubicacion: 'Biobío' },
  });

  const hash = await bcrypt.hash(PASSWORD_DEMO, 10);
  const crearUsuario = (
    nombre: string,
    email: string,
    rol: 'PRODUCTOR' | 'TRABAJADOR',
    idPredio = predio.id,
  ) => prisma.usuario.create({ data: { idPredio, nombre, email, passwordHash: hash, rol } });

  const manuel = await crearUsuario('Manuel Sáez', 'manuel@oviapp.cl', 'PRODUCTOR');
  const rosa = await crearUsuario('Rosa Millán', 'rosa@oviapp.cl', 'TRABAJADOR');
  const pedro = await crearUsuario('Pedro Huenchual', 'pedro@oviapp.cl', 'TRABAJADOR');
  const luis = await crearUsuario('Luis Contreras', 'luis@oviapp.cl', 'TRABAJADOR');
  await crearUsuario('Carmen Vidal', 'carmen@oviapp.cl', 'PRODUCTOR', otroPredio.id);

  const todos = [manuel, rosa, pedro, luis];

  // ── Animales ──────────────────────────────────────────────────────────────
  const pendientes: Array<Omit<AnimalSeed, 'numeroOreja'>> = [];

  const nuevoAnimal = (
    diaAlta: number,
    diaBaja: number | null,
    motivo: MotivoBaja | null,
  ): Omit<AnimalSeed, 'numeroOreja'> => {
    const esCria = diaAlta <= DIAS_HISTORIA && azar() < 0.3;
    const sexo: SexoAnimal = azar() > (esCria ? 0.5 : 0.8) ? 'MACHO' : 'HEMBRA';
    let fechaNacimiento: Date;
    let pesoKg: number;
    if (esCria) {
      const edad = entero(0, 8);
      fechaNacimiento = diaSolo(diaAlta + edad);
      pesoKg = Math.round(Math.min(25, 4 + (edad + diaAlta * 0.2) * 0.9 + entre(0, 4)) * 10) / 10;
    } else {
      fechaNacimiento = diaSolo(diaAlta + entero(150, 1500));
      pesoKg = Math.round((sexo === 'MACHO' ? entre(55, 78) : entre(38, 58)) * 10) / 10;
    }
    return {
      id: randomUUID(),
      sexo,
      raza: ponderado(RAZAS),
      color: elegir(COLORES),
      pesoKg,
      fechaNacimiento,
      idRegistrador: elegir(todos).id,
      diaAlta,
      diaBaja,
      motivo,
    };
  };

  for (let i = 0; i < N_ACTIVOS; i += 1) {
    const stock = azar() < 0.36;
    const diaAlta = stock ? entero(DIAS_HISTORIA + 2, 1100) : diaEstacional(DIAS_HISTORIA, PESO_ALTA, 1);
    pendientes.push(nuevoAnimal(diaAlta, null, null));
  }

  for (let i = 0; i < N_INACTIVOS; i += 1) {
    const motivo = ponderado<MotivoBaja>([
      ['VENTA', 48],
      ['MUERTE', 27],
      ['FAENA', 25],
    ]);
    const diaBaja = diaEstacional(DIAS_HISTORIA, PESO_BAJA[motivo]);
    pendientes.push(nuevoAnimal(diaBaja + entero(30, 700), diaBaja, motivo));
  }

  // Numero de oreja correlativo: los mas antiguos tienen los numeros mas bajos.
  pendientes.sort((a, b) => b.diaAlta - a.diaAlta);
  const animales: AnimalSeed[] = pendientes.map((a, i) => ({
    ...a,
    numeroOreja: String(i + 1).padStart(4, '0'),
  }));

  console.log(`Insertando ${animales.length} animales...`);
  for (const lote of lotes(animales)) {
    await prisma.animal.createMany({
      data: lote.map((a) => ({
        id: a.id,
        idPredio: predio.id,
        numeroOreja: a.numeroOreja,
        idRegistrador: a.idRegistrador,
        sexo: a.sexo,
        raza: a.raza,
        color: a.color,
        pesoKg: a.pesoKg,
        fechaNacimiento: a.fechaNacimiento,
        estado: a.diaBaja === null ? ('ACTIVO' as const) : ('INACTIVO' as const),
        motivoBaja: a.motivo,
        fechaBaja: a.diaBaja === null ? null : diaSolo(a.diaBaja),
        createdAt: instantePasado(a.diaAlta, 14),
      })),
    });
  }

  // ── Bitacora: ALTA, BAJA, NOTA y MODIFICACION ─────────────────────────────
  const bitacora: Prisma.BitacoraEntradaCreateManyInput[] = [];

  for (const a of animales) {
    const fechaAlta = instantePasado(a.diaAlta, 14);
    bitacora.push({
      idAnimal: a.id,
      idUsuario: a.idRegistrador,
      tipo: 'ALTA',
      titulo: `Alta del animal #${a.numeroOreja}`,
      descripcion: 'Ingreso al rebaño con sus datos iniciales.',
      datos: { numeroOreja: a.numeroOreja },
      fechaEvento: fechaAlta,
      createdAt: fechaAlta,
    });
    if (a.diaBaja !== null && a.motivo !== null) {
      const fechaBaja = instantePasado(a.diaBaja, 15);
      bitacora.push({
        idAnimal: a.id,
        idUsuario: manuel.id,
        tipo: 'BAJA',
        titulo: `Baja por ${a.motivo.toLowerCase()}`,
        descripcion:
          'El animal fue dado de baja del rebaño. Se conserva su historial completo para trazabilidad SAG.',
        datos: { motivo: a.motivo, fecha: diaSolo(a.diaBaja).toISOString().slice(0, 10) },
        fechaEvento: fechaBaja,
        createdAt: fechaBaja,
      });
    }
  }

  /** Dia aleatorio (offset) en que `a` estaba en el rebano, o null si no hay. */
  const diaVigente = (a: AnimalSeed): number | null => {
    const lo = a.diaBaja === null ? 0 : a.diaBaja + 1;
    const hi = Math.min(DIAS_HISTORIA, a.diaAlta - 1);
    return hi < lo ? null : entero(lo, hi);
  };

  for (let i = 0; i < 40; i += 1) {
    const a = elegir(animales);
    const o = diaVigente(a);
    if (o === null) continue;
    const fecha = instantePasado(o, entero(12, 19));
    bitacora.push({
      idAnimal: a.id,
      idUsuario: elegir(todos).id,
      tipo: 'NOTA',
      titulo: 'Nota',
      descripcion: elegir(NOTAS),
      fechaEvento: fecha,
      createdAt: fecha,
    });
  }

  for (let i = 0; i < 25; i += 1) {
    const a = elegir(animales);
    const o = diaVigente(a);
    if (o === null) continue;
    const campo = elegir(ESPECIES_MOD);
    const anterior = campo === 'pesoKg' ? Math.max(3, Math.round((a.pesoKg - entre(1, 6)) * 10) / 10) : elegir(COLORES);
    const nuevo = campo === 'pesoKg' ? a.pesoKg : a.color;
    const etiqueta = campo === 'pesoKg' ? 'Peso' : 'Color';
    const fecha = instantePasado(o, entero(12, 19));
    bitacora.push({
      idAnimal: a.id,
      idUsuario: elegir(todos).id,
      tipo: 'MODIFICACION',
      titulo: `Se edito ${etiqueta}`,
      descripcion: `${etiqueta}: ${anterior} -> ${nuevo}`,
      datos: { cambios: [{ campo, valorAnterior: anterior, valorNuevo: nuevo }] },
      fechaEvento: fecha,
      createdAt: fecha,
    });
  }

  // ── Eventos (ENCASTE / PARTO / ESQUILA / SANITARIA / OTRO) ────────────────
  const etiquetaEvento: Record<TipoEvento, string> = {
    ESQUILA: 'Esquila',
    ENCASTE: 'Encaste',
    PARTO: 'Parto',
    ATENCION_SANITARIA: 'Atención sanitaria',
    OTRO: 'Otro evento',
  };

  const eventosData: Array<{
    id: string;
    idPredio: string;
    idCreador: string;
    tipo: TipoEvento;
    descripcion: string;
    fechaInicio: Date;
    estado: EstadoEvento;
    eliminadoEn: Date | null;
    createdAt: Date;
  }> = [];
  const eventoAnimalData: Array<{ idEvento: string; idAnimal: string }> = [];
  const resumenEventos: Record<TipoEvento, number> = {
    ESQUILA: 0,
    ENCASTE: 0,
    PARTO: 0,
    ATENCION_SANITARIA: 0,
    OTRO: 0,
  };

  for (let o = DIAS_HISTORIA; o >= -DIAS_FUTURO; o -= 1) {
    const mes = mesDe(o);
    for (const tipo of TIPOS_EVENTO) {
      if (azar() >= frecuenciaMensual(tipo, mes) / 30) continue;

      const vigentes = animales.filter((a) => existeEn(a, o));
      const hembras = vigentes.filter((a) => a.sexo === 'HEMBRA');
      const base = tipo === 'ENCASTE' || tipo === 'PARTO' ? hembras : vigentes;
      if (base.length === 0) continue;

      const cantidad =
        tipo === 'ESQUILA'
          ? Math.ceil(base.length * entre(0.6, 0.95))
          : tipo === 'ENCASTE'
            ? entero(3, 10)
            : tipo === 'PARTO'
              ? entero(1, 5)
              : tipo === 'ATENCION_SANITARIA'
                ? Math.ceil(base.length * entre(0.3, 0.9))
                : entero(1, 4);

      const participantes = muestra(base, cantidad);
      const idEvento = randomUUID();
      const pasado = o > 0;
      const eliminado = pasado && azar() < 0.04;
      const fechaInicio = instante(o, entero(11, 19));
      const estado: EstadoEvento = eliminado ? 'ELIMINADO' : pasado ? 'REALIZADO' : 'PROGRAMADO';
      const descripcion = elegir(DESCRIPCIONES_EVENTO[tipo]);
      const creadoEn = instantePasado(o + entero(1, 12), 14);

      eventosData.push({
        id: idEvento,
        idPredio: predio.id,
        idCreador: manuel.id,
        tipo,
        descripcion,
        fechaInicio,
        estado,
        eliminadoEn: eliminado ? instantePasado(Math.max(0, o - entero(0, 2)), 16) : null,
        createdAt: creadoEn,
      });
      if (!eliminado) resumenEventos[tipo] += 1;

      for (const a of participantes) {
        eventoAnimalData.push({ idEvento, idAnimal: a.id });
        bitacora.push({
          idAnimal: a.id,
          idUsuario: manuel.id,
          tipo: 'EVENTO',
          idEvento,
          titulo: etiquetaEvento[tipo],
          descripcion,
          datos: { tipoEvento: tipo },
          eventoEliminado: eliminado,
          fechaEvento: fechaInicio,
          createdAt: creadoEn,
        });
      }
    }
  }

  console.log(`Insertando ${eventosData.length} eventos y ${eventoAnimalData.length} vinculos animal-evento...`);
  for (const lote of lotes(eventosData)) await prisma.evento.createMany({ data: lote });
  for (const lote of lotes(eventoAnimalData)) await prisma.eventoAnimal.createMany({ data: lote });

  console.log(`Insertando ${bitacora.length} entradas de bitacora...`);
  for (const lote of lotes(bitacora)) await prisma.bitacoraEntrada.createMany({ data: lote });

  // ── Tareas ────────────────────────────────────────────────────────────────
  const TASA_BASE = new Map<string, number>([
    [rosa.id, 0.92],
    [manuel.id, 0.88],
    [luis.id, 0.84],
    [pedro.id, 0.66],
  ]);

  const tareasData: Array<{
    id: string;
    idPredio: string;
    idCreador: string;
    titulo: string;
    descripcion: string;
    fechaLimite: Date;
    estado: 'ACTIVA' | 'COMPLETADA';
    completadaEn: Date | null;
    idCompletadaPor: string | null;
    createdAt: Date;
  }> = [];
  const tareaUsuarioData: Array<{ idTarea: string; idUsuario: string }> = [];
  const tareaAnimalData: Array<{ idTarea: string; idAnimal: string }> = [];
  const resumenTareas = { completadas: 0, aTiempo: 0, vencidas: 0, pendientes: 0 };

  for (let o = DIAS_HISTORIA; o >= -30; o -= 1) {
    const cuantas = (azar() < 0.75 ? 1 : 0) + (azar() < 0.2 ? 1 : 0);
    for (let n = 0; n < cuantas; n += 1) {
      const [titulo, descripcion] = elegir(TAREAS);
      const principal = ponderado([
        [rosa, 35],
        [pedro, 25],
        [luis, 25],
        [manuel, 15],
      ] as const);
      const responsables = [principal];
      if (azar() < 0.25) {
        const otro = elegir(todos.filter((u) => u.id !== principal.id));
        responsables.push(otro);
      }

      const idTarea = randomUUID();
      const pasada = o >= 1;
      // Julio rinde peor (invierno) y las tareas muy viejas casi siempre se cierran.
      let p = (TASA_BASE.get(principal.id) ?? 0.8) - (mesDe(o) === 7 ? 0.25 : 0);
      if (o > 45) p = Math.min(0.97, p + 0.08);
      const completada = pasada && azar() < p;

      let completadaEn: Date | null = null;
      let idCompletadaPor: string | null = null;
      if (completada) {
        const aTiempo = azar() < 0.78;
        const offsetCompleta = aTiempo ? o + entero(0, 3) : Math.max(0, o - entero(1, 7));
        completadaEn = instantePasado(offsetCompleta, entero(13, 20));
        idCompletadaPor = elegir(responsables).id;
        resumenTareas.completadas += 1;
        if (aTiempo) resumenTareas.aTiempo += 1;
      } else if (pasada) {
        resumenTareas.vencidas += 1;
      } else {
        resumenTareas.pendientes += 1;
      }

      tareasData.push({
        id: idTarea,
        idPredio: predio.id,
        idCreador: azar() < 0.6 ? manuel.id : elegir(todos).id,
        titulo,
        descripcion,
        fechaLimite: diaSolo(o),
        estado: completada ? 'COMPLETADA' : 'ACTIVA',
        completadaEn,
        idCompletadaPor,
        createdAt: instantePasado(o + entero(2, 12), 13),
      });
      for (const r of responsables) tareaUsuarioData.push({ idTarea, idUsuario: r.id });

      if (pasada && azar() < 0.15) {
        const vigentes = animales.filter((a) => existeEn(a, o));
        for (const a of muestra(vigentes, entero(1, 6))) {
          tareaAnimalData.push({ idTarea, idAnimal: a.id });
        }
      }
    }
  }

  console.log(`Insertando ${tareasData.length} tareas...`);
  for (const lote of lotes(tareasData)) await prisma.tarea.createMany({ data: lote });
  for (const lote of lotes(tareaUsuarioData)) await prisma.tareaUsuario.createMany({ data: lote });
  for (const lote of lotes(tareaAnimalData)) await prisma.tareaAnimal.createMany({ data: lote });

  // ── Vigilancia ────────────────────────────────────────────────────────────
  const activosHoy = animales.filter((a) => a.diaBaja === null).length;
  const [prefijoNorte, secretoNorte] = API_KEY_NORTE.split('.') as [string, string];
  const [prefijoSur, secretoSur] = API_KEY_SUR.split('.') as [string, string];

  const camaraNorte = await prisma.dispositivoEdge.create({
    data: {
      idPredio: predio.id,
      nombre: 'Cámara Hato Norte',
      apiKeyPrefijo: prefijoNorte,
      apiKeyHash: await bcrypt.hash(secretoNorte, 10),
      ultimoConteo: Math.max(0, activosHoy - 1),
      ultimoHeartbeat: new Date(AHORA.getTime() - 60 * 1000),
      regionInteres: {
        tipo: 'RECTANGULO',
        puntos: [
          { x: 0.1, y: 0.15 },
          { x: 0.9, y: 0.15 },
          { x: 0.9, y: 0.85 },
          { x: 0.1, y: 0.85 },
        ],
      },
      regionInteresUpdatedAt: instantePasado(30, 15),
    },
  });
  // Segunda camara, caida hace horas: el reporte debe mostrarla "sin conexion".
  const camaraSur = await prisma.dispositivoEdge.create({
    data: {
      idPredio: predio.id,
      nombre: 'Cámara Hato Sur',
      apiKeyPrefijo: prefijoSur,
      apiKeyHash: await bcrypt.hash(secretoSur, 10),
      ultimoConteo: Math.max(0, activosHoy - 4),
      ultimoHeartbeat: new Date(AHORA.getTime() - 5 * HORA_MS),
    },
  });

  const vigilanciaData: Array<{
    idPredio: string;
    idDispositivo: string;
    tipo: 'DISCREPANCIA_CONTEO' | 'DESCONEXION';
    conteoDetectado: number;
    animalesActivos: number;
    diferencia: number;
    ocurridoEn: Date;
    createdAt: Date;
  }> = [];
  let resumenDiscrepancias = 0;
  let resumenDesconexiones = 0;

  for (let o = DIAS_HISTORIA; o >= 0; o -= 1) {
    const mes = mesDe(o);
    const activos = animales.filter((a) => a.diaAlta > o && (a.diaBaja === null || a.diaBaja <= o)).length;
    if (activos === 0) continue;
    const idDispositivo = () => (azar() < 0.65 ? camaraNorte.id : camaraSur.id);

    // Mas movimiento (y mas discrepancias) en julio-agosto, previo a los partos.
    if (azar() < 0.2 + (mes === 7 || mes === 8 ? 0.12 : 0)) {
      const diferencia = Math.min(
        activos,
        ponderado([
          [1, 40],
          [2, 30],
          [3, 15],
          [4, 8],
          [5, 5],
          [6, 2],
        ] as const),
      );
      const ocurridoEn = instantePasado(o, entero(10, 23));
      vigilanciaData.push({
        idPredio: predio.id,
        idDispositivo: idDispositivo(),
        tipo: 'DISCREPANCIA_CONTEO',
        conteoDetectado: Math.max(0, activos - diferencia),
        animalesActivos: activos,
        diferencia,
        ocurridoEn,
        createdAt: ocurridoEn,
      });
      resumenDiscrepancias += 1;
    }
    if (azar() < 0.07) {
      const ocurridoEn = instantePasado(o, entero(10, 23));
      vigilanciaData.push({
        idPredio: predio.id,
        idDispositivo: idDispositivo(),
        tipo: 'DESCONEXION',
        conteoDetectado: activos,
        animalesActivos: activos,
        diferencia: 0,
        ocurridoEn,
        createdAt: ocurridoEn,
      });
      resumenDesconexiones += 1;
    }
  }

  console.log(`Insertando ${vigilanciaData.length} eventos de vigilancia...`);
  for (const lote of lotes(vigilanciaData)) await prisma.eventoVigilancia.createMany({ data: lote });

  // ── Resumen ───────────────────────────────────────────────────────────────
  const bajas = animales.filter((a) => a.diaBaja !== null);
  const porMotivo = (m: MotivoBaja): number => bajas.filter((a) => a.motivo === m).length;

  console.log(`
Seed de reportes listo.

  Predio             ${predio.nombre}
  Animales           ${animales.length}  (activos: ${activosHoy}, inactivos: ${bajas.length})
  Bajas              venta ${porMotivo('VENTA')} / muerte ${porMotivo('MUERTE')} / faena ${porMotivo('FAENA')}
  Eventos            ${Object.entries(resumenEventos).map(([t, n]) => `${t} ${n}`).join(' / ')}
  Tareas             ${tareasData.length}  (completadas ${resumenTareas.completadas}, a tiempo ${resumenTareas.aTiempo}, vencidas ${resumenTareas.vencidas}, pendientes ${resumenTareas.pendientes})
  Vigilancia         ${resumenDiscrepancias} discrepancias / ${resumenDesconexiones} desconexiones  (2 camaras, una sin conexion)
  Bitacora           ${bitacora.length} entradas

  Usuarios           manuel@oviapp.cl (PRODUCTOR) / rosa, pedro, luis @oviapp.cl (TRABAJADOR)
                     carmen@oviapp.cl (PRODUCTOR de otro predio, para RNF_08)
  Contraseña         ${PASSWORD_DEMO}
  API key edge       ${API_KEY_NORTE}  (Hato Norte, en linea)
                     ${API_KEY_SUR}  (Hato Sur, sin conexion)
`);
}

main()
  .then(() => prisma.$disconnect())
  .catch(async (e: unknown) => {
    console.error(e);
    await prisma.$disconnect();
    process.exit(1);
  });
