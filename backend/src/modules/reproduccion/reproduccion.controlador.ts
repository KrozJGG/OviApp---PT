import type { Request, Response } from 'express';
import { ctxDe } from '../../shared/contexto';
import { esquemaParamId, validarCuerpo, validarParams, validarQuery } from '../../shared/validacion';
import {
  esquemaCancelarCiclo,
  esquemaConfirmarEncaste,
  esquemaCrearEncaste,
  esquemaListadoCiclos,
  esquemaRegistrarParto,
} from './reproduccion.esquemas';
import {
  cancelarCiclo,
  confirmarEncaste,
  listarCiclos,
  obtenerCiclo,
  obtenerResumen,
  registrarEncaste,
  registrarParto,
} from './reproduccion.servicio';

/** GET /reproduccion/resumen */
export async function resumen(req: Request, res: Response): Promise<void> {
  const ctx = ctxDe(req);
  res.json(await obtenerResumen(ctx));
}

/** GET /reproduccion/ciclos */
export async function listar(req: Request, res: Response): Promise<void> {
  const ctx = ctxDe(req);
  const filtros = validarQuery(esquemaListadoCiclos, req);
  res.json({ datos: await listarCiclos(ctx, filtros) });
}

/** GET /reproduccion/ciclos/:id */
export async function detalle(req: Request, res: Response): Promise<void> {
  const ctx = ctxDe(req);
  const { id } = validarParams(esquemaParamId, req);
  res.json(await obtenerCiclo(ctx, id));
}

/** POST /reproduccion/encastes */
export async function crearEncaste(req: Request, res: Response): Promise<void> {
  const ctx = ctxDe(req);
  const datos = validarCuerpo(esquemaCrearEncaste, req);
  res.status(201).json(await registrarEncaste(ctx, datos));
}

/** PATCH /reproduccion/ciclos/:id/confirmar-encaste */
export async function confirmar(req: Request, res: Response): Promise<void> {
  const ctx = ctxDe(req);
  const { id } = validarParams(esquemaParamId, req);
  const datos = validarCuerpo(esquemaConfirmarEncaste, req);
  res.json(await confirmarEncaste(ctx, id, datos));
}

/** POST /reproduccion/ciclos/:id/parto */
export async function crearParto(req: Request, res: Response): Promise<void> {
  const ctx = ctxDe(req);
  const { id } = validarParams(esquemaParamId, req);
  const datos = validarCuerpo(esquemaRegistrarParto, req);
  res.json(await registrarParto(ctx, id, datos));
}

/** PATCH /reproduccion/ciclos/:id/cancelar */
export async function cancelar(req: Request, res: Response): Promise<void> {
  const ctx = ctxDe(req);
  const { id } = validarParams(esquemaParamId, req);
  const datos = validarCuerpo(esquemaCancelarCiclo, req);
  res.json(await cancelarCiclo(ctx, id, datos));
}
