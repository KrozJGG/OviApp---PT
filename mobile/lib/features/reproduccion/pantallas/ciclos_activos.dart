import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/red/cliente_api.dart';
import '../../../core/router/rutas.dart';
import '../../../core/tema/ovi_colores.dart';
import '../../../core/tema/ovi_tema.dart';
import '../../../core/widgets/ovi_estados.dart';
import '../../../core/widgets/ovi_widgets.dart';
import '../../bitacora/bitacora_proveedores.dart';
import '../../calendario/calendario_proveedores.dart';
import '../../rebano/rebano_proveedores.dart';
import '../datos/ciclo_reproductivo.dart';
import '../reproduccion_proveedores.dart';
import '../widgets/anillo_gestacion.dart';

/// Vista 4 — Ver Ciclos Activos (y Encastes Programados pendientes de confirmación).
class PantallaCiclosActivos extends ConsumerStatefulWidget {
  const PantallaCiclosActivos({super.key, this.cicloIdInicial});

  final String? cicloIdInicial;

  @override
  ConsumerState<PantallaCiclosActivos> createState() => _PantallaCiclosActivosState();
}

class _PantallaCiclosActivosState extends ConsumerState<PantallaCiclosActivos> {
  String _segmento = 'ACTIVO';
  String? _seleccionadoId;
  bool _inicializado = false;

  void _sincronizarSeleccion(List<CicloReproductivo> todos) {
    if (!_inicializado && widget.cicloIdInicial != null) {
      final buscado = todos.where((c) => c.id == widget.cicloIdInicial).firstOrNull;
      if (buscado != null) {
        _segmento = buscado.estado == 'PROGRAMADO' ? 'PROGRAMADO' : 'ACTIVO';
        _seleccionadoId = buscado.id;
      }
      _inicializado = true;
    }

    final visibles = todos.where((c) => c.estado == _segmento).toList(growable: false);
    if (visibles.isEmpty && !_inicializado) {
      final otro = _segmento == 'ACTIVO' ? 'PROGRAMADO' : 'ACTIVO';
      if (todos.any((c) => c.estado == otro)) {
        _segmento = otro;
      }
      _inicializado = true;
    }

    final delSegmento = todos.where((c) => c.estado == _segmento).toList(growable: false);
    if (delSegmento.isEmpty) {
      _seleccionadoId = null;
    } else if (!delSegmento.any((c) => c.id == _seleccionadoId)) {
      _seleccionadoId = delSegmento.first.id;
    }
  }

  Future<void> _confirmarEncaste(CicloReproductivo ciclo) async {
    var fechaConfirmacion = DateTime.now();

    final confirmado = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: OviColores.superficie,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (hoja) => StatefulBuilder(
        builder: (hoja, refrescar) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            20 + MediaQuery.viewInsetsOf(hoja).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Confirmar encaste #${ciclo.madre.numeroOreja}',
                style: Theme.of(hoja).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Al confirmar se iniciará el ciclo reproductivo activo y el conteo de días de gestación (ref. 150 días).',
                style: Theme.of(hoja).textTheme.bodySmall,
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.calendar_today_rounded, size: 18),
                      label: Text(Fmt.fecha(fechaConfirmacion)),
                      onPressed: () async {
                        final elegida = await showDatePicker(
                          context: hoja,
                          initialDate: fechaConfirmacion,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now(),
                        );
                        if (elegida != null) {
                          refrescar(() {
                            fechaConfirmacion = DateTime(
                              elegida.year,
                              elegida.month,
                              elegida.day,
                              fechaConfirmacion.hour,
                              fechaConfirmacion.minute,
                            );
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.schedule_rounded, size: 18),
                      label: Text(Fmt.hora(fechaConfirmacion)),
                      onPressed: () async {
                        final hora = await showTimePicker(
                          context: hoja,
                          initialTime: TimeOfDay.fromDateTime(fechaConfirmacion),
                        );
                        if (hora != null) {
                          refrescar(() {
                            fechaConfirmacion = DateTime(
                              fechaConfirmacion.year,
                              fechaConfirmacion.month,
                              fechaConfirmacion.day,
                              hora.hour,
                              hora.minute,
                            );
                          });
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.of(hoja).pop(true),
                child: const Text('Confirmar encaste realizado'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(hoja).pop(false),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmado != true || !mounted) return;

    try {
      final actualizado = await ref
          .read(reproduccionRepositorioProvider)
          .confirmarEncaste(ciclo.id, fechaEncaste: fechaConfirmacion);

      _invalidarTodo(ciclo);
      if (!mounted) return;
      setState(() {
        _segmento = 'ACTIVO';
        _seleccionadoId = actualizado.id;
      });
      mostrarMensaje(context, 'Encaste confirmado. Ciclo activo iniciado.');
    } catch (e) {
      if (mounted) mostrarMensaje(context, comoErrorApi(e).mensaje, esError: true);
    }
  }

  Future<void> _cancelarCiclo(CicloReproductivo ciclo) async {
    final controlador = TextEditingController();
    final motivo = await showDialog<String>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: Text(
          ciclo.estaProgramado ? 'Cancelar encaste programado' : 'Cancelar ciclo reproductivo',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Se dejará constancia del motivo en la bitácora de #${ciclo.madre.numeroOreja}${ciclo.padre != null ? ' y #${ciclo.padre!.numeroOreja}' : ''}.',
              style: Theme.of(dialogo).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controlador,
              autofocus: true,
              maxLines: 3,
              maxLength: 500,
              decoration: const InputDecoration(
                hintText: 'Ej. Repetición de celo, pérdida gestacional, error de registro…',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogo).pop(),
            child: const Text('Volver'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: OviColores.peligro),
            onPressed: () {
              final texto = controlador.text.trim();
              if (texto.length < 3) return;
              Navigator.of(dialogo).pop(texto);
            },
            child: const Text('Confirmar cancelación'),
          ),
        ],
      ),
    );
    controlador.dispose();

    if (motivo == null || !mounted) return;

    try {
      await ref
          .read(reproduccionRepositorioProvider)
          .cancelarCiclo(ciclo.id, motivo: motivo);
      _invalidarTodo(ciclo);
      if (!mounted) return;
      mostrarMensaje(context, 'Ciclo cancelado y registrado en bitácora.');
    } catch (e) {
      if (mounted) mostrarMensaje(context, comoErrorApi(e).mensaje, esError: true);
    }
  }

  void _invalidarTodo(CicloReproductivo ciclo) {
    ref.invalidate(ciclosVigentesProvider);
    ref.invalidate(resumenReproduccionProvider);
    ref.invalidate(resumenInicioProvider);
    ref.invalidate(agendaDelMesProvider);
    ref.invalidate(agendaDeHoyProvider);
    ref.invalidate(fichaAnimalProvider(ciclo.madre.id));
    ref.invalidate(bitacoraProvider(ciclo.madre.id));
    if (ciclo.padre != null) {
      ref.invalidate(fichaAnimalProvider(ciclo.padre!.id));
      ref.invalidate(bitacoraProvider(ciclo.padre!.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ciclosAsync = ref.watch(ciclosVigentesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ciclos activos'),
        actions: [
          IconButton(
            tooltip: 'Registrar encaste',
            icon: const Icon(Icons.add_circle_outline_rounded),
            onPressed: () => context.goNamed(Rutas.encasteNuevo),
          ),
        ],
      ),
      body: OviAsync<List<CicloReproductivo>>(
        valor: ciclosAsync,
        alReintentar: () => ref.invalidate(ciclosVigentesProvider),
        estaVacio: (lista) => lista.isEmpty,
        vacio: OviEstadoVacio(
          mensaje: 'Sin ciclos reproductivos vigentes',
          detalle: 'Registra un encaste para iniciar el seguimiento gestacional del rebaño.',
          icono: Icons.timelapse_rounded,
          accion: FilledButton.icon(
            onPressed: () => context.goNamed(Rutas.encasteNuevo),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Registrar encaste'),
          ),
        ),
        enDatos: (todos) {
          _sincronizarSeleccion(todos);
          final activos = todos.where((c) => c.estaActivo).toList(growable: false);
          final programados = todos.where((c) => c.estaProgramado).toList(growable: false);
          final visibles = _segmento == 'ACTIVO' ? activos : programados;
          final actual = visibles.where((c) => c.id == _seleccionadoId).firstOrNull;

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(ciclosVigentesProvider);
              ref.invalidate(resumenReproduccionProvider);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
              children: [
                // ── Selector En gestación / Programados ─────────────────────
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                        value: 'ACTIVO',
                        label: Text('En gestación (${activos.length})'),
                      ),
                      ButtonSegment(
                        value: 'PROGRAMADO',
                        label: Text('Programados (${programados.length})'),
                      ),
                    ],
                    selected: {_segmento},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => setState(() {
                      _segmento = s.first;
                      final lista = _segmento == 'ACTIVO' ? activos : programados;
                      _seleccionadoId = lista.isEmpty ? null : lista.first.id;
                    }),
                  ),
                ),
                const SizedBox(height: 16),

                if (visibles.isEmpty)
                  OviEstadoVacio(
                    mensaje: _segmento == 'ACTIVO'
                        ? 'No hay gestaciones activas'
                        : 'No hay encastes programados',
                    detalle: _segmento == 'ACTIVO'
                        ? 'Registra un encaste o confirma uno programado para iniciar el conteo.'
                        : 'Puedes programar encastes futuros desde Registrar encaste.',
                    icono: _segmento == 'ACTIVO'
                        ? Icons.timelapse_rounded
                        : Icons.event_outlined,
                  )
                else ...[
                  // ── Carrusel horizontal de vientres ────────────────────────
                  SizedBox(
                    height: 108,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: visibles.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (_, i) {
                        final c = visibles[i];
                        final elegido = c.id == actual?.id;
                        return _TarjetaCarrusel(
                          ciclo: c,
                          elegido: elegido,
                          alTocar: () => setState(() => _seleccionadoId = c.id),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (actual != null)
                    actual.estaProgramado
                        ? _DetalleProgramado(
                            ciclo: actual,
                            alConfirmar: () => _confirmarEncaste(actual),
                            alCancelar: () => _cancelarCiclo(actual),
                          )
                        : _DetalleActivo(
                            ciclo: actual,
                            alCancelar: () => _cancelarCiclo(actual),
                          ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TarjetaCarrusel extends StatelessWidget {
  const _TarjetaCarrusel({
    required this.ciclo,
    required this.elegido,
    required this.alTocar,
  });

  final CicloReproductivo ciclo;
  final bool elegido;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final colorTexto = elegido ? Colors.white : OviColores.textoPrimario;
    final colorSub = elegido ? Colors.white70 : OviColores.textoSecundario;

    return SizedBox(
      width: 210,
      child: OviTarjeta(
        padding: const EdgeInsets.all(14),
        color: elegido ? OviColores.primary : OviColores.tarjeta,
        alTocar: alTocar,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(
                  ciclo.esPreParto
                      ? Icons.warning_amber_rounded
                      : (ciclo.estaProgramado ? Icons.event_rounded : Icons.female_rounded),
                  size: 18,
                  color: elegido
                      ? Colors.white
                      : (ciclo.esPreParto ? OviColores.advertencia : OviColores.primary),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '#${ciclo.madre.numeroOreja}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colorTexto,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: elegido
                        ? Colors.white.withValues(alpha: 0.2)
                        : (ciclo.esPreParto
                            ? OviColores.advertenciaFondo
                            : OviColores.superficieSecundaria),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    ciclo.estaProgramado
                        ? 'En ${ciclo.diasParaEncaste} d'
                        : (ciclo.esPreParto
                            ? 'Pre-parto'
                            : '${ciclo.progresoPct.toStringAsFixed(0)}%'),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: elegido
                          ? Colors.white
                          : (ciclo.esPreParto
                              ? const Color(0xFFB45309)
                              : OviColores.primaryDark),
                    ),
                  ),
                ),
              ],
            ),
            Text(
              ciclo.estaProgramado
                  ? 'Encaste: ${Fmt.diaMes(ciclo.fechaEncaste)}'
                  : 'Día ${ciclo.diasTranscurridos} / 150',
              style: TextStyle(fontSize: 12.5, color: colorSub, fontWeight: FontWeight.w500),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: ciclo.estaProgramado ? 0 : (ciclo.progresoPct / 100).clamp(0.0, 1.0),
                minHeight: 5,
                backgroundColor: elegido
                    ? Colors.white.withValues(alpha: 0.25)
                    : OviColores.superficieSecundaria,
                color: elegido
                    ? Colors.white
                    : (ciclo.esPreParto ? OviColores.advertencia : OviColores.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetalleActivo extends StatelessWidget {
  const _DetalleActivo({required this.ciclo, required this.alCancelar});

  final CicloReproductivo ciclo;
  final VoidCallback alCancelar;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final subtituloDias = ciclo.diasRestantes >= 0
        ? 'Faltan ${ciclo.diasRestantes} días para fecha referencial (150 d)'
        : '${ciclo.diasRestantes.abs()} días sobre la fecha referencial (150 d)';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Tarjeta central con anillo gestacional ──────────────────────────
        OviTarjeta(
          child: Column(
            children: [
              OviChip(
                texto: 'Oveja #${ciclo.madre.numeroOreja}',
                tono: TonoChip.info,
                icono: Icons.pets_rounded,
              ),
              const SizedBox(height: 8),
              Text(
                'Día ${ciclo.diasTranscurridos} de gestación',
                style: texto.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(subtituloDias, style: texto.bodySmall, textAlign: TextAlign.center),
              const SizedBox(height: 18),
              AnilloGestacion(
                progresoPct: ciclo.progresoPct,
                diasTranscurridos: ciclo.diasTranscurridos,
                etapaGestacional: ciclo.etapaGestacional,
                esPreParto: ciclo.esPreParto,
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: OviColores.superficie,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    _MiniMetrica(
                      icono: Icons.event_outlined,
                      etiqueta: 'Parto ref.',
                      valor: Fmt.diaMes(ciclo.fechaPartoEstimada),
                    ),
                    _MiniMetrica(
                      icono: Icons.male_rounded,
                      etiqueta: 'Carnero',
                      valor: ciclo.padre != null ? '#${ciclo.padre!.numeroOreja}' : 'Insem.',
                    ),
                    _MiniMetrica(
                      icono: Icons.monitor_weight_outlined,
                      etiqueta: 'Peso madre',
                      valor: Fmt.peso(ciclo.madre.pesoKg),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // ── Fichas de Madre y Carnero Padre ─────────────────────────────────
        _FichasProgenitores(ciclo: ciclo),

        // ── Observaciones y última nota de bitácora ─────────────────────────
        const SizedBox(height: 14),
        OviTarjeta(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OviEncabezadoSeccion(
                titulo: 'Seguimiento y bitácora',
                detalle: ciclo.ultimaNotaMadre != null
                    ? Fmt.diaMes(ciclo.ultimaNotaMadre!.fecha)
                    : null,
              ),
              if (ciclo.observaciones != null && ciclo.observaciones!.trim().isNotEmpty) ...[
                Text('Observaciones del encaste', style: texto.bodySmall),
                const SizedBox(height: 2),
                Text(ciclo.observaciones!, style: texto.bodyMedium),
                const SizedBox(height: 10),
              ],
              if (ciclo.ultimaNotaMadre != null) ...[
                Text(ciclo.ultimaNotaMadre!.titulo, style: texto.titleSmall),
                if (ciclo.ultimaNotaMadre!.descripcion != null &&
                    ciclo.ultimaNotaMadre!.descripcion!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(ciclo.ultimaNotaMadre!.descripcion!, style: texto.bodySmall),
                ],
              ] else
                Text('Sin notas recientes en bitácora.', style: texto.bodySmall),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // ── Acciones principales ────────────────────────────────────────────
        FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(OviTema.alturaMinimaControl + 6),
          ),
          onPressed: () => context.goNamed(
            Rutas.partoNuevo,
            queryParameters: {'cicloId': ciclo.id},
          ),
          icon: const Icon(Icons.child_care_rounded),
          label: const Text('Marcar parto de esta oveja'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => context.goNamed(
            Rutas.animalBitacora,
            pathParameters: {'id': ciclo.madre.id},
            queryParameters: {'oreja': ciclo.madre.numeroOreja},
          ),
          icon: const Icon(Icons.history_rounded, size: 20),
          label: const Text('Ver bitácora de la madre'),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: OviColores.peligro),
          onPressed: alCancelar,
          icon: const Icon(Icons.cancel_outlined, size: 19),
          label: const Text('Cancelar ciclo reproductivo'),
        ),
      ],
    );
  }
}

class _DetalleProgramado extends StatelessWidget {
  const _DetalleProgramado({
    required this.ciclo,
    required this.alConfirmar,
    required this.alCancelar,
  });

  final CicloReproductivo ciclo;
  final VoidCallback alConfirmar;
  final VoidCallback alCancelar;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OviTarjeta(
          color: OviColores.superficieSecundaria,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const OviChip(
                    texto: 'Encaste programado',
                    tono: TonoChip.info,
                    icono: Icons.event_available_rounded,
                  ),
                  const Spacer(),
                  Text(
                    ciclo.diasParaEncaste == 0
                        ? 'Hoy'
                        : 'En ${ciclo.diasParaEncaste} ${ciclo.diasParaEncaste == 1 ? 'día' : 'días'}',
                    style: texto.titleSmall?.copyWith(color: OviColores.primaryDark),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                Fmt.fechaHora(ciclo.fechaEncaste),
                style: texto.titleLarge?.copyWith(color: OviColores.primaryDark),
              ),
              const SizedBox(height: 4),
              Text(
                'El conteo de gestación (150 d referenciales) comenzará cuando confirmes manualmente que el encaste se realizó con éxito.',
                style: texto.bodySmall?.copyWith(color: OviColores.textoPrimario),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _FichasProgenitores(ciclo: ciclo),
        if (ciclo.observaciones != null && ciclo.observaciones!.trim().isNotEmpty) ...[
          const SizedBox(height: 14),
          OviTarjeta(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OviEncabezadoSeccion(titulo: 'Observaciones'),
                Text(ciclo.observaciones!, style: texto.bodyMedium),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(OviTema.alturaMinimaControl + 6),
          ),
          onPressed: alConfirmar,
          icon: const Icon(Icons.check_circle_outline_rounded),
          label: const Text('Confirmar encaste realizado'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: OviColores.peligro,
            side: const BorderSide(color: OviColores.peligro),
          ),
          onPressed: alCancelar,
          icon: const Icon(Icons.cancel_outlined, size: 20),
          label: const Text('Cancelar encaste programado'),
        ),
      ],
    );
  }
}

class _FichasProgenitores extends StatelessWidget {
  const _FichasProgenitores({required this.ciclo});

  final CicloReproductivo ciclo;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const OviEncabezadoSeccion(titulo: 'Vientre y semental'),
        OviTarjeta(
          alTocar: () => context.goNamed(
            Rutas.animalFicha,
            pathParameters: {'id': ciclo.madre.id},
          ),
          child: Column(
            children: [
              Row(
                children: [
                  OviIconoSexo(sexo: 'HEMBRA', tamano: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('#${ciclo.madre.numeroOreja}', style: texto.titleMedium),
                  ),
                  const OviChip(texto: 'Madre', tono: TonoChip.info),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right_rounded, color: OviColores.textoSecundario),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _CeldaDato(etiqueta: 'Raza', valor: Fmt.oGuion(ciclo.madre.raza)),
                  _CeldaDato(etiqueta: 'Edad', valor: Fmt.oGuion(ciclo.madre.edadTexto)),
                  _CeldaDato(etiqueta: 'Partos prev.', valor: '${ciclo.madre.partosPrevios}'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        OviTarjeta(
          alTocar: ciclo.padre == null
              ? null
              : () => context.goNamed(
                    Rutas.animalFicha,
                    pathParameters: {'id': ciclo.padre!.id},
                  ),
          child: Column(
            children: [
              Row(
                children: [
                  OviIconoSexo(sexo: 'MACHO', tamano: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      ciclo.padre != null ? '#${ciclo.padre!.numeroOreja}' : 'Sin carnero',
                      style: texto.titleMedium,
                    ),
                  ),
                  const OviChip(texto: 'Carnero padre', tono: TonoChip.neutro),
                  if (ciclo.padre != null) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right_rounded, color: OviColores.textoSecundario),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _CeldaDato(
                    etiqueta: 'Método',
                    valor: Etiquetas.tipoEncaste(ciclo.tipoEncaste),
                  ),
                  _CeldaDato(
                    etiqueta: 'Fecha encaste',
                    valor: Fmt.diaMes(ciclo.fechaEncaste),
                  ),
                  _CeldaDato(
                    etiqueta: 'Raza',
                    valor: Fmt.oGuion(ciclo.padre?.raza),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MiniMetrica extends StatelessWidget {
  const _MiniMetrica({
    required this.icono,
    required this.etiqueta,
    required this.valor,
  });

  final IconData icono;
  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        children: [
          Icon(icono, size: 18, color: OviColores.primary),
          const SizedBox(height: 4),
          Text(etiqueta, style: texto.bodySmall?.copyWith(fontSize: 11.5)),
          const SizedBox(height: 2),
          Text(
            valor,
            style: texto.titleSmall?.copyWith(fontSize: 13.5),
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _CeldaDato extends StatelessWidget {
  const _CeldaDato({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta, style: texto.bodySmall?.copyWith(fontSize: 11.5)),
          const SizedBox(height: 2),
          Text(
            valor,
            style: texto.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
