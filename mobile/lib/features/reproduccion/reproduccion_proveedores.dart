import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/proveedores.dart';
import 'datos/ciclo_reproductivo.dart';
import 'datos/reproduccion_repositorio.dart';

final reproduccionRepositorioProvider = Provider<ReproduccionRepositorio>(
  (ref) => ReproduccionRepositorio(ref.watch(dioProvider)),
);

/// Resumen del hub de Ciclo Reproductivo (métricas + alertas próximas de parto).
final resumenReproduccionProvider = FutureProvider<ResumenReproduccion>(
  (ref) => ref.watch(reproduccionRepositorioProvider).obtenerResumen(),
);

/// Todos los ciclos vigentes (`ACTIVO` + `PROGRAMADO`) del predio.
final ciclosVigentesProvider = FutureProvider<List<CicloReproductivo>>(
  (ref) => ref.watch(reproduccionRepositorioProvider).listarCiclos(estado: 'VIGENTES'),
);

/// Detalle individual de un ciclo reproductivo.
final cicloDetalleProvider = FutureProvider.family<CicloReproductivo, String>(
  (ref, id) => ref.watch(reproduccionRepositorioProvider).obtenerCiclo(id),
);
