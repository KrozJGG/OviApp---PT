import { beforeEach, describe, expect, it } from 'vitest';
import { prisma } from '../src/config/prisma';
import { fechaLocalISO, inicioDelDia, sumarDias } from '../src/shared/fechas';
import { api, crearAnimal, crearEscenario, type Escenario } from './apoyo/fixtures';

const enDias = (dias: number): string =>
  inicioDelDia(sumarDias(fechaLocalISO(), dias)).toISOString();

describe('Modulo de Gestion del Ciclo Reproductivo Ovino', () => {
  let e: Escenario;
  let carnero: { id: string; numeroOreja: string };
  let segundaHembra: { id: string; numeroOreja: string };

  beforeEach(async () => {
    e = await crearEscenario();
    carnero = await crearAnimal({
      idPredio: e.predioA.id,
      idRegistrador: e.productor.id,
      numeroOreja: 'M012',
      sexo: 'MACHO',
      raza: 'Suffolk',
    });
    segundaHembra = await crearAnimal({
      idPredio: e.predioA.id,
      idRegistrador: e.productor.id,
      numeroOreja: 'H082',
      sexo: 'HEMBRA',
      raza: 'Corriedale',
    });
  });

  describe('POST /reproduccion/encastes', () => {
    it('encaste de fecha pasada/hoy crea ciclo ACTIVO, evento ENCASTE REALIZADO (sin evento PARTO) y bitacora en madre y padre', async () => {
      const r = await api(e.app, e.trabajador.token)
        .post('/reproduccion/encastes')
        .send({
          idMadre: e.animal.id,
          idPadre: carnero.id,
          tipoEncaste: 'MONTA_NATURAL',
          fechaEncaste: enDias(-145),
          observaciones: 'Celo marcado en corral norte',
        });

      expect(r.status).toBe(201);
      expect(r.body).toMatchObject({
        estado: 'ACTIVO',
        tipoEncaste: 'MONTA_NATURAL',
        diasTranscurridos: 145,
        diasRestantes: 5,
        etapaGestacional: 'Pre-parto inminente',
        madre: { id: e.animal.id, numeroOreja: e.animal.numeroOreja },
        padre: { id: carnero.id, numeroOreja: carnero.numeroOreja },
      });
      expect(r.body.idEventoEncaste).toBeTruthy();
      expect(r.body.idEventoParto).toBeNull();

      // Solo debe existir el evento ENCASTE (REALIZADO), nunca un evento PARTO estimado.
      const eventos = await prisma.evento.findMany({ where: { idPredio: e.predioA.id } });
      expect(eventos).toHaveLength(1);
      expect(eventos[0]).toMatchObject({ tipo: 'ENCASTE', estado: 'REALIZADO' });

      // Bitacora de madre y carnero padre deben tener la entrada del encaste.
      const bitacoraMadre = await prisma.bitacoraEntrada.findMany({
        where: { idAnimal: e.animal.id, tipo: 'EVENTO' },
      });
      const bitacoraPadre = await prisma.bitacoraEntrada.findMany({
        where: { idAnimal: carnero.id, tipo: 'EVENTO' },
      });
      expect(bitacoraMadre).toHaveLength(1);
      expect(bitacoraPadre).toHaveLength(1);

      // La ficha de madre y padre exponen el ciclo activo.
      const fichaMadre = await api(e.app, e.productor.token).get(`/animales/${e.animal.id}`);
      expect(fichaMadre.status).toBe(200);
      expect(fichaMadre.body.ciclosReproductivosActivos).toHaveLength(1);
      expect(fichaMadre.body.ciclosReproductivosActivos[0]).toMatchObject({
        id: r.body.id,
        estado: 'ACTIVO',
        rolAnimal: 'MADRE',
      });

      const fichaPadre = await api(e.app, e.productor.token).get(`/animales/${carnero.id}`);
      expect(fichaPadre.status).toBe(200);
      expect(fichaPadre.body.ciclosReproductivosActivos).toHaveLength(1);
      expect(fichaPadre.body.ciclosReproductivosActivos[0]).toMatchObject({
        id: r.body.id,
        estado: 'ACTIVO',
        rolAnimal: 'PADRE',
      });
    });

    it('rechaza un segundo ciclo vigente para la misma hembra (409)', async () => {
      const primero = await api(e.app, e.productor.token)
        .post('/reproduccion/encastes')
        .send({
          idMadre: e.animal.id,
          idPadre: carnero.id,
          tipoEncaste: 'MONTA_NATURAL',
          fechaEncaste: enDias(-10),
        });
      expect(primero.status).toBe(201);

      const duplicado = await api(e.app, e.productor.token)
        .post('/reproduccion/encastes')
        .send({
          idMadre: e.animal.id,
          idPadre: carnero.id,
          tipoEncaste: 'MONTA_NATURAL',
          fechaEncaste: enDias(0),
        });
      expect(duplicado.status).toBe(409);
      expect(duplicado.body.error.codigo).toBe('CICLO_ACTIVO_EXISTENTE');
    });

    it('encaste con fecha futura crea ciclo PROGRAMADO y requiere confirmacion manual para pasar a ACTIVO', async () => {
      const r = await api(e.app, e.productor.token)
        .post('/reproduccion/encastes')
        .send({
          idMadre: segundaHembra.id,
          tipoEncaste: 'INSEMINACION',
          fechaEncaste: enDias(5),
          observaciones: 'Inseminacion programada',
        });

      expect(r.status).toBe(201);
      expect(r.body).toMatchObject({
        estado: 'PROGRAMADO',
        diasTranscurridos: 0,
        diasParaEncaste: 5,
      });

      const ev = await prisma.evento.findUniqueOrThrow({ where: { id: r.body.idEventoEncaste } });
      expect(ev.estado).toBe('PROGRAMADO');

      // No se puede registrar parto sin confirmar primero el encaste.
      const partoPrematuro = await api(e.app, e.productor.token)
        .post(`/reproduccion/ciclos/${r.body.id}/parto`)
        .send({
          fechaParto: enDias(0),
          crias: [{ numeroOreja: 'C999', sexo: 'HEMBRA', vigor: 'BUENO' }],
        });
      expect(partoPrematuro.status).toBe(409);
      expect(partoPrematuro.body.error.codigo).toBe('CICLO_NO_ACTIVO');

      // Confirmar encaste realizado -> pasa a ACTIVO y evento ENCASTE pasa a REALIZADO.
      const confirmado = await api(e.app, e.trabajador.token)
        .patch(`/reproduccion/ciclos/${r.body.id}/confirmar-encaste`)
        .send({ fechaEncaste: enDias(0) });

      expect(confirmado.status).toBe(200);
      expect(confirmado.body.estado).toBe('ACTIVO');
      expect(confirmado.body.encasteConfirmadoEn).toBeTruthy();

      const evActualizado = await prisma.evento.findUniqueOrThrow({
        where: { id: r.body.idEventoEncaste },
      });
      expect(evActualizado.estado).toBe('REALIZADO');
    });
  });

  describe('POST /reproduccion/ciclos/:id/parto', () => {
    it('cierra ciclo, crea evento PARTO REALIZADO en calendario, da de alta crias y escribe bitacora de todos', async () => {
      const encaste = await api(e.app, e.productor.token)
        .post('/reproduccion/encastes')
        .send({
          idMadre: e.animal.id,
          idPadre: carnero.id,
          tipoEncaste: 'MONTA_NATURAL',
          fechaEncaste: enDias(-149),
        });
      expect(encaste.status).toBe(201);

      const parto = await api(e.app, e.trabajador.token)
        .post(`/reproduccion/ciclos/${encaste.body.id}/parto`)
        .send({
          fechaParto: enDias(0),
          observaciones: 'Parto mellizo sin complicaciones',
          crias: [
            { numeroOreja: 'CRIA-01A', sexo: 'MACHO', pesoNacerKg: 4.3, vigor: 'EXCELENTE' },
            { numeroOreja: 'CRIA-01B', sexo: 'HEMBRA', pesoNacerKg: 3.9, vigor: 'BUENO' },
          ],
        });

      expect(parto.status).toBe(200);
      expect(parto.body).toMatchObject({
        estado: 'FINALIZADO',
        diasGestacion: 149,
      });
      expect(parto.body.idEventoParto).toBeTruthy();
      expect(parto.body.crias).toHaveLength(2);

      // Evento PARTO creado en calendario como REALIZADO con madre, padre y 2 crias.
      const evParto = await prisma.evento.findUniqueOrThrow({
        where: { id: parto.body.idEventoParto },
        include: { animales: true },
      });
      expect(evParto.tipo).toBe('PARTO');
      expect(evParto.estado).toBe('REALIZADO');
      expect(evParto.animales).toHaveLength(4);

      // Crias creadas como animales activos en el rebano con ALTA + EVENTO en bitacora.
      const cria1 = await prisma.animal.findUniqueOrThrow({
        where: { idPredio_numeroOreja: { idPredio: e.predioA.id, numeroOreja: 'CRIA-01A' } },
        include: { bitacora: true },
      });
      expect(cria1.estado).toBe('ACTIVO');
      expect(cria1.bitacora.map((b) => b.tipo).sort()).toEqual(['ALTA', 'EVENTO']);

      // Madre y padre tienen tanto el encaste como el parto en bitacora.
      const bitMadre = await prisma.bitacoraEntrada.findMany({
        where: { idAnimal: e.animal.id, tipo: 'EVENTO' },
      });
      const bitPadre = await prisma.bitacoraEntrada.findMany({
        where: { idAnimal: carnero.id, tipo: 'EVENTO' },
      });
      expect(bitMadre).toHaveLength(2);
      expect(bitPadre).toHaveLength(2);
    });
  });

  describe('PATCH /reproduccion/ciclos/:id/cancelar y GET /reproduccion/resumen', () => {
    it('cancela un ciclo activo dejando constancia en bitacora y libera a la hembra', async () => {
      const encaste = await api(e.app, e.productor.token)
        .post('/reproduccion/encastes')
        .send({
          idMadre: e.animal.id,
          idPadre: carnero.id,
          tipoEncaste: 'MONTA_NATURAL',
          fechaEncaste: enDias(-144),
        });

      const resumenAntes = await api(e.app, e.productor.token).get('/reproduccion/resumen');
      expect(resumenAntes.status).toBe(200);
      expect(resumenAntes.body).toMatchObject({
        gestacionesActivas: 1,
        partosProximos7Dias: 1,
        hembrasActivas: 2,
      });
      expect(resumenAntes.body.alertasParto).toHaveLength(1);

      const cancelado = await api(e.app, e.productor.token)
        .patch(`/reproduccion/ciclos/${encaste.body.id}/cancelar`)
        .send({ motivo: 'Repetición de celo observada en potrero' });

      expect(cancelado.status).toBe(200);
      expect(cancelado.body.estado).toBe('CANCELADO');

      const resumenDespues = await api(e.app, e.productor.token).get('/reproduccion/resumen');
      expect(resumenDespues.body.gestacionesActivas).toBe(0);

      const bitMadre = await prisma.bitacoraEntrada.findMany({
        where: { idAnimal: e.animal.id, tipo: 'EVENTO' },
      });
      expect(bitMadre.some((b) => b.titulo.includes('cancelado'))).toBe(true);
    });
  });
});
