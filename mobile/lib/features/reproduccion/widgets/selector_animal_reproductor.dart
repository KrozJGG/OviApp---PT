import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formato.dart';
import '../../../core/tema/ovi_colores.dart';
import '../../../core/widgets/ovi_estados.dart';
import '../../../core/widgets/ovi_widgets.dart';
import '../../../core/widgets/selectores.dart';

/// Hoja de selección única de un animal activo filtrado por sexo (`HEMBRA` o `MACHO`).
///
/// Permite excluir IDs (por ejemplo, hembras que ya tienen un ciclo vigente).
Future<AnimalSeleccionable?> elegirAnimalReproductor(
  BuildContext context, {
  required String sexo,
  required String titulo,
  String? seleccionadoId,
  Set<String> excluidosIds = const {},
  bool permitirLimpiar = false,
}) {
  return showModalBottomSheet<AnimalSeleccionable?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: OviColores.superficie,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _HojaAnimalReproductor(
      sexo: sexo,
      titulo: titulo,
      seleccionadoId: seleccionadoId,
      excluidosIds: excluidosIds,
      permitirLimpiar: permitirLimpiar,
    ),
  );
}

class _HojaAnimalReproductor extends ConsumerStatefulWidget {
  const _HojaAnimalReproductor({
    required this.sexo,
    required this.titulo,
    required this.seleccionadoId,
    required this.excluidosIds,
    required this.permitirLimpiar,
  });

  final String sexo;
  final String titulo;
  final String? seleccionadoId;
  final Set<String> excluidosIds;
  final bool permitirLimpiar;

  @override
  ConsumerState<_HojaAnimalReproductor> createState() => _HojaAnimalReproductorState();
}

class _HojaAnimalReproductorState extends ConsumerState<_HojaAnimalReproductor> {
  final _busqueda = TextEditingController();
  String _filtro = '';

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animales = ref.watch(animalesActivosProvider);
    final alto = MediaQuery.sizeOf(context).height * 0.8;
    final esHembra = widget.sexo == 'HEMBRA';

    return SizedBox(
      height: alto,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: OviColores.borde,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(widget.titulo, style: Theme.of(context).textTheme.titleMedium),
                ),
                if (widget.permitirLimpiar && widget.seleccionadoId != null)
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(
                      const AnimalSeleccionable(id: '', numeroOreja: '', sexo: 'MACHO'),
                    ),
                    child: const Text('Quitar'),
                  ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Cerrar',
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              controller: _busqueda,
              onChanged: (v) => setState(() => _filtro = v.trim().toLowerCase()),
              decoration: const InputDecoration(
                hintText: 'Buscar por N° de oreja o raza…',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: OviAsync<List<AnimalSeleccionable>>(
              valor: animales,
              alReintentar: () => ref.invalidate(animalesActivosProvider),
              enDatos: (lista) {
                final porSexo = lista
                    .where((a) => a.sexo == widget.sexo && !widget.excluidosIds.contains(a.id))
                    .toList(growable: false);

                if (porSexo.isEmpty) {
                  return OviEstadoVacio(
                    mensaje: esHembra
                        ? 'No hay hembras disponibles'
                        : 'No hay carneros machos activos',
                    detalle: esHembra
                        ? 'Todas las hembras activas ya tienen un ciclo vigente o no hay hembras registradas.'
                        : 'Registra al menos un macho activo en Rebaño.',
                    icono: Icons.pets_outlined,
                  );
                }

                final visibles = _filtro.isEmpty
                    ? porSexo
                    : porSexo
                        .where((a) => '${a.numeroOreja} ${a.raza ?? ''}'
                            .toLowerCase()
                            .contains(_filtro))
                        .toList(growable: false);

                if (visibles.isEmpty) {
                  return const OviEstadoVacio(
                    mensaje: 'Sin resultados',
                    detalle: 'Prueba con otro número de oreja o raza.',
                    icono: Icons.search_off_rounded,
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  itemCount: visibles.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final a = visibles[i];
                    final elegido = a.id == widget.seleccionadoId;
                    return OviTarjeta(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      color: elegido ? OviColores.superficieSecundaria : null,
                      alTocar: () => Navigator.of(context).pop(a),
                      child: Row(
                        children: [
                          OviIconoSexo(sexo: a.sexo, tamano: 38),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '#${a.numeroOreja}',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                Text(
                                  '${Fmt.oGuion(a.raza)} · ${Etiquetas.sexo(a.sexo)}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            elegido
                                ? Icons.check_circle_rounded
                                : Icons.chevron_right_rounded,
                            color: elegido ? OviColores.primary : OviColores.textoSecundario,
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
