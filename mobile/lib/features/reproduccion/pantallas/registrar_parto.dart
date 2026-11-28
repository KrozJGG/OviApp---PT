import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/red/cliente_api.dart';
import '../../../core/red/error_api.dart';
import '../../../core/router/rutas.dart';
import '../../../core/tema/ovi_colores.dart';
import '../../../core/tema/ovi_tema.dart';
import '../../../core/widgets/ovi_estados.dart';
import '../../../core/widgets/ovi_widgets.dart';
import '../../../core/widgets/selectores.dart';
import '../../bitacora/bitacora_proveedores.dart';
import '../../calendario/calendario_proveedores.dart';
import '../../rebano/rebano_proveedores.dart';
import '../datos/ciclo_reproductivo.dart';
import '../reproduccion_proveedores.dart';
import '../widgets/barra_rango_gestacion.dart';

/// Vista 3 — Registrar Parto (Acta de parición).
///
/// Cuando se llega desde «Marcar parto de esta oveja» en Ciclos Activos, precarga
/// el ciclo seleccionado con los valores del momento (`DateTime.now()` y días de
/// gestación calculados automáticamente). Al confirmar cierra el ciclo, crea el
/// evento `PARTO` en Calendario, registra en bitácora de todos los involucrados
/// y da de alta cada cría como nuevo animal activo en el Rebaño.
class PantallaRegistrarParto extends ConsumerStatefulWidget {
  const PantallaRegistrarParto({super.key, this.cicloIdInicial});

  final String? cicloIdInicial;

  @override
  ConsumerState<PantallaRegistrarParto> createState() => _PantallaRegistrarPartoState();
}

class _PantallaRegistrarPartoState extends ConsumerState<PantallaRegistrarParto> {
  final _formulario = GlobalKey<FormState>();
  final _observaciones = TextEditingController();

  String? _cicloId;
  bool _precargado = false;
  DateTime _fechaParto = DateTime.now();
  int _diasGestacion = 150;
  int _cantidadCrias = 1;
  final List<_ControlCria> _crias = [];
  bool _enviando = false;
  ErrorApi? _error;

  @override
  void initState() {
    super.initState();
    _sincronizarCantidadCrias(1, razaMadre: null);
  }

  @override
  void dispose() {
    _observaciones.dispose();
    for (final c in _crias) {
      c.dispose();
    }
    super.dispose();
  }

  void _precargarCiclo(List<CicloReproductivo> activos) {
    if (_precargado || activos.isEmpty) return;
    _precargado = true;
    final elegido = widget.cicloIdInicial != null
        ? (activos.where((c) => c.id == widget.cicloIdInicial).firstOrNull ?? activos.first)
        : activos.first;
    _cicloId = elegido.id;
    _fechaParto = DateTime.now();
    _diasGestacion = _calcularDias(elegido.fechaEncaste, _fechaParto);
    for (final c in _crias) {
      if (c.raza.text.isEmpty && elegido.madre.raza != null) {
        c.raza.text = elegido.madre.raza!;
      }
    }
  }

  int _calcularDias(DateTime encaste, DateTime parto) {
    final a = DateTime(encaste.toLocal().year, encaste.toLocal().month, encaste.toLocal().day);
    final b = DateTime(parto.toLocal().year, parto.toLocal().month, parto.toLocal().day);
    return b.difference(a).inDays.clamp(100, 180);
  }

  void _sincronizarCantidadCrias(int cantidad, {String? razaMadre}) {
    _cantidadCrias = cantidad;
    while (_crias.length < cantidad) {
      final idx = _crias.length;
      _crias.add(
        _ControlCria(
          sexo: idx.isEven ? 'MACHO' : 'HEMBRA',
          vigor: 'EXCELENTE',
          razaInicial: razaMadre ?? '',
        ),
      );
    }
    while (_crias.length > cantidad) {
      _crias.removeLast().dispose();
    }
  }

  Future<void> _guardar(CicloReproductivo ciclo) async {
    setState(() => _error = null);
    if (!_formulario.currentState!.validate()) return;

    final payloads = <DatosCriaParto>[];
    final orejasVistas = <String>{};

    for (var i = 0; i < _crias.length; i += 1) {
      final c = _crias[i];
      final oreja = c.oreja.text.trim();
      if (!orejasVistas.add(oreja.toLowerCase())) {
        setState(() {
          _error = ErrorApi(
            codigo: 'OREJA_DUPLICADA_FORMULARIO',
            mensaje: 'El número de oreja #$oreja está repetido entre las crías.',
          );
        });
        return;
      }

      final pesoTexto = c.peso.text.trim().replaceAll(',', '.');
      double? peso;
      if (pesoTexto.isNotEmpty) {
        peso = double.tryParse(pesoTexto);
        if (peso == null || peso <= 0) {
          setState(() {
            _error = ErrorApi(
              codigo: 'PESO_INVALIDO',
              mensaje: 'Revisa el peso al nacer de la cría ${i + 1}.',
            );
          });
          return;
        }
      }

      payloads.add(
        DatosCriaParto(
          numeroOreja: oreja,
          sexo: c.sexo,
          vigor: c.vigor,
          pesoNacerKg: peso,
          raza: c.raza.text.trim().isEmpty ? ciclo.madre.raza : c.raza.text.trim(),
          color: c.color.text.trim().isEmpty ? null : c.color.text.trim(),
        ),
      );
    }

    setState(() => _enviando = true);
    try {
      await ref.read(reproduccionRepositorioProvider).registrarParto(
            ciclo.id,
            fechaParto: _fechaParto,
            diasGestacion: _diasGestacion,
            observaciones: _observaciones.text.trim(),
            crias: payloads,
          );

      ref.invalidate(resumenReproduccionProvider);
      ref.invalidate(ciclosVigentesProvider);
      ref.invalidate(animalesActivosProvider);
      ref.read(rebanoProvider.notifier).recargar();
      ref.invalidate(resumenInicioProvider);
      ref.invalidate(agendaDelMesProvider);
      ref.invalidate(agendaDeHoyProvider);
      ref.invalidate(fichaAnimalProvider(ciclo.madre.id));
      ref.invalidate(bitacoraProvider(ciclo.madre.id));
      if (ciclo.padre != null) {
        ref.invalidate(fichaAnimalProvider(ciclo.padre!.id));
        ref.invalidate(bitacoraProvider(ciclo.padre!.id));
      }

      if (!mounted) return;
      mostrarMensaje(
        context,
        'Parto registrado. ${payloads.length} ${payloads.length == 1 ? 'cría dada' : 'crías dadas'} de alta en Rebaño.',
      );
      context.goNamed(Rutas.reproduccion);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = comoErrorApi(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ciclosAsync = ref.watch(ciclosVigentesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Registrar parto')),
      body: OviAsync<List<CicloReproductivo>>(
        valor: ciclosAsync,
        alReintentar: () => ref.invalidate(ciclosVigentesProvider),
        enDatos: (todos) {
          final activos = todos.where((c) => c.estaActivo).toList(growable: false);
          if (activos.isEmpty) {
            return OviEstadoVacio(
              mensaje: 'No hay gestaciones activas',
              detalle: 'Para registrar un parto primero debe existir un ciclo reproductivo activo.',
              icono: Icons.child_care_rounded,
              accion: FilledButton(
                onPressed: () => context.goNamed(Rutas.encasteNuevo),
                child: const Text('Registrar encaste'),
              ),
            );
          }

          _precargarCiclo(activos);
          final cicloActual =
              activos.where((c) => c.id == _cicloId).firstOrNull ?? activos.first;
          final texto = Theme.of(context).textTheme;

          final (etiquetaRango, tonoRango) = _diasGestacion >= 145 && _diasGestacion <= 153
              ? ('Óptimo', TonoChip.exito)
              : (_diasGestacion < 145
                  ? ('Prematuro', TonoChip.advertencia)
                  : ('Prolongado', TonoChip.peligro));

          return Form(
            key: _formulario,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                // ── 1. Oveja gestante involucrada ───────────────────────────
                OviTarjeta(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const OviEncabezadoSeccion(titulo: 'Oveja involucrada'),
                      DropdownButtonFormField<String>(
                        initialValue: cicloActual.id,
                        decoration: const InputDecoration(
                          labelText: 'Arete y madre gestante',
                          prefixIcon: Icon(Icons.female_rounded),
                        ),
                        items: [
                          for (final c in activos)
                            DropdownMenuItem(
                              value: c.id,
                              child: Text(
                                '#${c.madre.numeroOreja} · ${Fmt.oGuion(c.madre.raza)} (${c.diasTranscurridos} d)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (nuevoId) {
                          if (nuevoId == null) return;
                          final nuevo = activos.firstWhere((c) => c.id == nuevoId);
                          setState(() {
                            _cicloId = nuevo.id;
                            _diasGestacion = _calcularDias(nuevo.fechaEncaste, _fechaParto);
                            for (final cr in _crias) {
                              if (nuevo.madre.raza != null) {
                                cr.raza.text = nuevo.madre.raza!;
                              }
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: OviColores.superficie,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Encaste: ${Fmt.fecha(cicloActual.fechaEncaste)}',
                              style: texto.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            Text(
                              cicloActual.padre != null
                                  ? 'Padre: #${cicloActual.padre!.numeroOreja}'
                                  : 'Inseminación',
                              style: texto.bodySmall?.copyWith(
                                color: OviColores.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // ── 2. Fecha y hora de parición (valores del momento) ───────
                OviTarjeta(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const OviEncabezadoSeccion(titulo: 'Fecha y hora de parición'),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.calendar_today_rounded, size: 18),
                              label: Text(Fmt.fecha(_fechaParto)),
                              onPressed: () async {
                                final elegida = await showDatePicker(
                                  context: context,
                                  initialDate: _fechaParto,
                                  firstDate: cicloActual.fechaEncaste.toLocal(),
                                  lastDate: DateTime.now(),
                                );
                                if (elegida == null) return;
                                setState(() {
                                  _fechaParto = DateTime(
                                    elegida.year,
                                    elegida.month,
                                    elegida.day,
                                    _fechaParto.hour,
                                    _fechaParto.minute,
                                  );
                                  _diasGestacion =
                                      _calcularDias(cicloActual.fechaEncaste, _fechaParto);
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.schedule_rounded, size: 18),
                              label: Text(Fmt.hora(_fechaParto)),
                              onPressed: () async {
                                final hora = await showTimePicker(
                                  context: context,
                                  initialTime: TimeOfDay.fromDateTime(_fechaParto),
                                );
                                if (hora == null) return;
                                setState(() {
                                  _fechaParto = DateTime(
                                    _fechaParto.year,
                                    _fechaParto.month,
                                    _fechaParto.day,
                                    hora.hour,
                                    hora.minute,
                                  );
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // ── 3. Tiempo de gestación + barra zootécnica ───────────────
                OviTarjeta(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      OviEncabezadoSeccion(
                        titulo: 'Tiempo de gestación',
                        accion: OviChip(texto: etiquetaRango, tono: tonoRango),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: OviColores.superficie,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton.filledTonal(
                              onPressed: _diasGestacion > 100
                                  ? () => setState(() => _diasGestacion -= 1)
                                  : null,
                              icon: const Icon(Icons.remove_rounded),
                            ),
                            Column(
                              children: [
                                Text(
                                  '$_diasGestacion días',
                                  style: texto.headlineSmall?.copyWith(color: OviColores.primary),
                                ),
                                Text('Duración real registrada', style: texto.bodySmall),
                              ],
                            ),
                            IconButton.filledTonal(
                              onPressed: _diasGestacion < 180
                                  ? () => setState(() => _diasGestacion += 1)
                                  : null,
                              icon: const Icon(Icons.add_rounded),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      BarraRangoGestacion(dias: _diasGestacion),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // ── 4. Nacimientos, prolificidad y alta de crías ────────────
                OviTarjeta(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const OviEncabezadoSeccion(
                        titulo: 'Nacimientos y alta de crías',
                        accion: OviChip(texto: 'Alta automática', tono: TonoChip.exito),
                      ),
                      Text('Prolificidad / cantidad de crías vivas', style: texto.bodySmall),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<int>(
                          segments: const [
                            ButtonSegment(value: 1, label: Text('Único (1)')),
                            ButtonSegment(value: 2, label: Text('Mellizo (2)')),
                            ButtonSegment(value: 3, label: Text('Trillizo (3)')),
                          ],
                          selected: {_cantidadCrias},
                          showSelectedIcon: false,
                          onSelectionChanged: (s) => setState(() {
                            _sincronizarCantidadCrias(
                              s.first,
                              razaMadre: cicloActual.madre.raza,
                            );
                          }),
                        ),
                      ),
                      const SizedBox(height: 14),
                      for (var i = 0; i < _crias.length; i += 1) ...[
                        _TarjetaCriaFormulario(
                          indice: i,
                          control: _crias[i],
                          alCambiar: () => setState(() {}),
                        ),
                        if (i < _crias.length - 1) const SizedBox(height: 12),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // ── 5. Observaciones del parto ──────────────────────────────
                OviTarjeta(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const OviEncabezadoSeccion(
                        titulo: 'Observaciones del parto',
                        detalle: 'Opcional',
                      ),
                      TextFormField(
                        controller: _observaciones,
                        maxLines: 3,
                        maxLength: 1000,
                        decoration: const InputDecoration(
                          hintText: 'Parto normal o asistido, consumo de calostro, ubre…',
                        ),
                      ),
                    ],
                  ),
                ),

                if (_error != null) ...[
                  const SizedBox(height: 14),
                  OviTarjeta(
                    color: OviColores.peligroFondo,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.error_outline_rounded,
                            size: 19, color: OviColores.peligro),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _error!.mensaje,
                            style: const TextStyle(fontSize: 13.5, color: Color(0xFFC2381C)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _enviando ? null : () => _guardar(cicloActual),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(OviTema.alturaMinimaControl + 6),
                  ),
                  icon: _enviando
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                        )
                      : const Icon(Icons.task_alt_rounded),
                  label: const Text('Confirmar y finalizar ciclo'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: _enviando ? null : () => context.pop(),
                  child: const Text('Cancelar'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ControlCria {
  _ControlCria({
    required this.sexo,
    required this.vigor,
    String razaInicial = '',
  }) : raza = TextEditingController(text: razaInicial);

  final TextEditingController oreja = TextEditingController();
  final TextEditingController peso = TextEditingController();
  final TextEditingController raza;
  final TextEditingController color = TextEditingController();
  String sexo;
  String vigor;

  void dispose() {
    oreja.dispose();
    peso.dispose();
    raza.dispose();
    color.dispose();
  }
}

class _TarjetaCriaFormulario extends StatelessWidget {
  const _TarjetaCriaFormulario({
    required this.indice,
    required this.control,
    required this.alCambiar,
  });

  final int indice;
  final _ControlCria control;
  final VoidCallback alCambiar;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OviColores.superficie,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: OviColores.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: OviColores.primary,
                child: Text(
                  '${indice + 1}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text('Cría ${indice + 1}', style: texto.titleSmall),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: control.oreja,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'N° de oreja / crotal *',
              hintText: 'Ej. 24-01A',
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) {
                return 'Ingresa el número de oreja de la cría.';
              }
              return null;
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: control.sexo,
                  decoration: const InputDecoration(labelText: 'Sexo'),
                  items: const [
                    DropdownMenuItem(value: 'MACHO', child: Text('Macho')),
                    DropdownMenuItem(value: 'HEMBRA', child: Text('Hembra')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      control.sexo = v;
                      alCambiar();
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: control.peso,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Peso (kg)',
                    hintText: 'Ej. 4.2',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: control.vigor,
            decoration: const InputDecoration(labelText: 'Vigor / reflejo'),
            items: const [
              DropdownMenuItem(value: 'EXCELENTE', child: Text('Excelente (de pie)')),
              DropdownMenuItem(value: 'BUENO', child: Text('Bueno (vigoroso)')),
              DropdownMenuItem(value: 'DEBIL', child: Text('Débil (asistir)')),
            ],
            onChanged: (v) {
              if (v != null) {
                control.vigor = v;
                alCambiar();
              }
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: control.raza,
                  decoration: const InputDecoration(labelText: 'Raza (opcional)'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: control.color,
                  decoration: const InputDecoration(labelText: 'Color (opcional)'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
