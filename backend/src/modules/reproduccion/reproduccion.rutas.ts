import { Router } from 'express';
import { autenticar } from '../../middleware/autenticar';
import * as controlador from './reproduccion.controlador';

/**
 * Modulo de Gestion del Ciclo Reproductivo Ovino.
 * Se monta en /api/v1/reproduccion.
 *
 * Accesible para Productor y Trabajador (operacion en campo: manga y paridera).
 */
export const enrutadorReproduccion = Router();

enrutadorReproduccion.use(autenticar);

enrutadorReproduccion.get('/resumen', controlador.resumen);
enrutadorReproduccion.get('/ciclos', controlador.listar);
enrutadorReproduccion.get('/ciclos/:id', controlador.detalle);
enrutadorReproduccion.post('/encastes', controlador.crearEncaste);
enrutadorReproduccion.patch('/ciclos/:id/confirmar-encaste', controlador.confirmar);
enrutadorReproduccion.post('/ciclos/:id/parto', controlador.crearParto);
enrutadorReproduccion.patch('/ciclos/:id/cancelar', controlador.cancelar);
