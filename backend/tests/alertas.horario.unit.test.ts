import { describe, expect, it } from 'vitest';
import {
  calcularFinVentanaActual,
  estaDentroDeHorario,
  evaluarEstadoMonitoreo,
  parsearHorarioDeteccion,
  type HorarioDeteccion,
} from '../src/modules/alertas/alertas.horario';
import { instanteLocal } from '../src/shared/fechas';

describe('alertas.horario (reglas puras en America/Santiago)', () => {
  const diurno: HorarioDeteccion = {
    activo: true,
    horaInicio: '08:00',
    horaFin: '19:00',
  };

  const nocturno: HorarioDeteccion = {
    activo: true,
    horaInicio: '20:00',
    horaFin: '07:00',
  };

  it('evalua rango diurno [08:00, 19:00) incluyendo bordes exactos', () => {
    expect(estaDentroDeHorario(diurno, instanteLocal('2026-06-15', '07:59'))).toBe(false);
    expect(estaDentroDeHorario(diurno, instanteLocal('2026-06-15', '08:00'))).toBe(true);
    expect(estaDentroDeHorario(diurno, instanteLocal('2026-06-15', '14:30'))).toBe(true);
    expect(estaDentroDeHorario(diurno, instanteLocal('2026-06-15', '18:59'))).toBe(true);
    expect(estaDentroDeHorario(diurno, instanteLocal('2026-06-15', '19:00'))).toBe(false);
    expect(estaDentroDeHorario(diurno, instanteLocal('2026-06-15', '23:30'))).toBe(false);
  });

  it('evalua rango nocturno que cruza medianoche [20:00, 07:00)', () => {
    expect(estaDentroDeHorario(nocturno, instanteLocal('2026-06-15', '19:59'))).toBe(false);
    expect(estaDentroDeHorario(nocturno, instanteLocal('2026-06-15', '20:00'))).toBe(true);
    expect(estaDentroDeHorario(nocturno, instanteLocal('2026-06-15', '23:45'))).toBe(true);
    expect(estaDentroDeHorario(nocturno, instanteLocal('2026-06-16', '00:00'))).toBe(true);
    expect(estaDentroDeHorario(nocturno, instanteLocal('2026-06-16', '06:59'))).toBe(true);
    expect(estaDentroDeHorario(nocturno, instanteLocal('2026-06-16', '07:00'))).toBe(false);
    expect(estaDentroDeHorario(nocturno, instanteLocal('2026-06-16', '12:00'))).toBe(false);
  });

  it('considera siempre activo cuando horario.activo es false', () => {
    const inactivo: HorarioDeteccion = { activo: false, horaInicio: '08:00', horaFin: '19:00' };
    expect(estaDentroDeHorario(inactivo, instanteLocal('2026-06-15', '03:00'))).toBe(true);
  });

  it('calcula fin de ventana actual para turnos diurnos y nocturnos', () => {
    const finDiurno = calcularFinVentanaActual(diurno, instanteLocal('2026-06-15', '16:30'));
    expect(finDiurno?.toISOString()).toBe(instanteLocal('2026-06-15', '19:00').toISOString());

    // Fuera de ventana -> null
    expect(calcularFinVentanaActual(diurno, instanteLocal('2026-06-15', '20:00'))).toBeNull();

    // Nocturno antes de medianoche -> termina manana a las 07:00
    const finNocturnoNoche = calcularFinVentanaActual(
      nocturno,
      instanteLocal('2026-06-15', '22:15'),
    );
    expect(finNocturnoNoche?.toISOString()).toBe(
      instanteLocal('2026-06-16', '07:00').toISOString(),
    );

    // Nocturno pasada la medianoche -> termina hoy a las 07:00
    const finNocturnoMadrugada = calcularFinVentanaActual(
      nocturno,
      instanteLocal('2026-06-16', '02:30'),
    );
    expect(finNocturnoMadrugada?.toISOString()).toBe(
      instanteLocal('2026-06-16', '07:00').toISOString(),
    );
  });

  it('respeta la precedencia de pausa manual indefinida, temporal y horario', () => {
    const ahora = instanteLocal('2026-12-01', '14:00');
    const enDosHoras = instanteLocal('2026-12-01', '16:00');
    const haceUnaHora = instanteLocal('2026-12-01', '13:00');

    // 1. Pausa manual indefinida prevalece siempre
    expect(
      evaluarEstadoMonitoreo(
        { horarioDeteccion: diurno, deteccionPausada: true, pausadaHasta: enDosHoras },
        ahora,
      ),
    ).toEqual({
      estadoMonitoreo: 'PAUSADO_MANUAL',
      deteccionActiva: false,
      pausadaHastaVigente: null,
    });

    // 2. Pausa temporal vigente
    expect(
      evaluarEstadoMonitoreo(
        { horarioDeteccion: diurno, deteccionPausada: false, pausadaHasta: enDosHoras },
        ahora,
      ),
    ).toEqual({
      estadoMonitoreo: 'PAUSADO_MANUAL',
      deteccionActiva: false,
      pausadaHastaVigente: enDosHoras,
    });

    // 3. Pausa temporal expirada dentro de horario -> vuelve a ACTIVO automaticamente
    expect(
      evaluarEstadoMonitoreo(
        { horarioDeteccion: diurno, deteccionPausada: false, pausadaHasta: haceUnaHora },
        ahora,
      ),
    ).toEqual({
      estadoMonitoreo: 'ACTIVO',
      deteccionActiva: true,
      pausadaHastaVigente: null,
    });

    // 4. Fuera de horario sin pausa manual
    expect(
      evaluarEstadoMonitoreo(
        { horarioDeteccion: diurno, deteccionPausada: false, pausadaHasta: null },
        instanteLocal('2026-12-01', '21:00'),
      ),
    ).toEqual({
      estadoMonitoreo: 'FUERA_DE_HORARIO',
      deteccionActiva: false,
      pausadaHastaVigente: null,
    });
  });

  it('parsea defensivamente el JSONB de horario', () => {
    expect(parsearHorarioDeteccion(null)).toBeNull();
    expect(parsearHorarioDeteccion({ activo: true, horaInicio: '99:00', horaFin: '19:00' })).toBeNull();
    expect(
      parsearHorarioDeteccion({ activo: true, horaInicio: '08:00', horaFin: '19:00' }),
    ).toEqual({ activo: true, horaInicio: '08:00', horaFin: '19:00' });
  });
});
