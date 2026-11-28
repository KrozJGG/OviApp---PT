import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/red/cliente_api.dart';
import '../../../core/red/error_api.dart';
import '../../../core/router/rutas.dart';
import '../../../core/tema/ovi_colores.dart';
import '../../../core/tema/ovi_tema.dart';
import '../../../core/widgets/ovi_widgets.dart';
import '../../../core/widgets/selectores.dart';
import '../../bitacora/bitacora_proveedores.dart';
import '../../calendario/calendario_proveedores.dart';
import '../../rebano/rebano_proveedores.dart';
import '../datos/ciclo_reproductivo.dart';
import '../reproduccion_proveedores.dart';
import '../widgets/selector_animal_reproductor.dart';

/// Vista 2 — Registrar Encaste (4 pasos ergonómicos para uso en manga/campo).
///
/// - Si la fecha es hoy o anterior: crea ciclo `ACTIVO` + evento `ENCASTE` realizado.
/// - Si la fecha es futura: crea ciclo `PROGRAMADO` + evento `ENCASTE` programado
///   (deberá confirmarse manualmente cuando ocurra).
/// - Al confirmar redirige directamente a `Rutas.ciclosActivos` enfocado en el
///   registro recién creado.
class PantallaRegistrarEncaste extends ConsumerStatefulWidget {
  const PantallaRegistrarEncaste({super.key});

  @override
  ConsumerState<PantallaRegistrarEncaste> createState() => _PantallaRegistrarEncasteState();
}

class _PantallaRegistrarEncasteState extends ConsumerState<PantallaRegistrarEncaste> {
  final _observaciones = TextEditingController();
  final _scroll = ScrollController();

  AnimalSeleccionable? _madre;
  AnimalSeleccionable? _padre;
  String _tipoEncaste = 'MONTA_NATURAL';
  DateTime _fechaEncaste = DateTime.now();
  bool _enviando = false;
  ErrorApi? _error;

  @override
  void dispose() {
    _observaciones.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _esFechaFutura {
    final ahora = DateTime.now();
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    final elegida = DateTime(_fechaEncaste.year, _fechaEncaste.month, _fechaEncaste.day);
    return elegida.isAfter(hoy);
  }

  void _ajustarHora({int horas = 0, int minutos = 0}) {
    setState(() {
      _fechaEncaste = _fechaEncaste.add(Duration(hours: horas, minutes: minutos));
    });
  }

  Future<void> _elegirFecha() async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: _fechaEncaste,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035, 12, 31),
    );
    if (elegida == null) return;
    setState(() {
      _fechaEncaste = DateTime(
        elegida.year,
        elegida.month,
        elegida.day,
        _fechaEncaste.hour,
        _fechaEncaste.minute,
      );
    });
  }

  Future<void> _elegirHora() async {
    final hora = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_fechaEncaste),
    );
    if (hora == null) return;
    setState(() {
      _fechaEncaste = DateTime(
        _fechaEncaste.year,
        _fechaEncaste.month,
        _fechaEncaste.day,
        hora.hour,
        hora.minute,
      );
    });
  }

  void _mostrarErrorValidacion(String codigo, String mensaje) {
    setState(() {
      _error = ErrorApi(codigo: codigo, mensaje: mensaje);
    });
    mostrarMensaje(context, mensaje, esError: true);
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _guardar() async {
    setState(() => _error = null);

    if (_madre == null) {
      _mostrarErrorValidacion('MADRE_REQUERIDA', 'Selecciona la hembra reproductora.');
      return;
    }

    if (_tipoEncaste == 'MONTA_NATURAL' && _padre == null) {
      _mostrarErrorValidacion(
        'PADRE_REQUERIDO',
        'Selecciona el carnero padre para una monta natural.',
      );
      return;
    }

    setState(() => _enviando = true);
    try {
      final creado = await ref.read(reproduccionRepositorioProvider).registrarEncaste(
            idMadre: _madre!.id,
            idPadre: _padre?.id,
            tipoEncaste: _tipoEncaste,
            fechaEncaste: _fechaEncaste,
            observaciones: _observaciones.text.trim(),
          );

      ref.invalidate(resumenReproduccionProvider);
      ref.invalidate(ciclosVigentesProvider);
      ref.invalidate(resumenInicioProvider);
      ref.invalidate(agendaDelMesProvider);
      ref.invalidate(agendaDeHoyProvider);
      ref.invalidate(fichaAnimalProvider(_madre!.id));
      ref.invalidate(bitacoraProvider(_madre!.id));
      if (_padre != null) {
        ref.invalidate(fichaAnimalProvider(_padre!.id));
        ref.invalidate(bitacoraProvider(_padre!.id));
      }

      if (!mounted) return;
      mostrarMensaje(
        context,
        creado.estaProgramado
            ? 'Encaste programado y agendado en el calendario.'
            : 'Encaste registrado. Ciclo reproductivo activo creado.',
      );

      // Redirige directamente a la vista de Ciclos Activos enfocando el nuevo ciclo.
      context.goNamed(
        Rutas.ciclosActivos,
        queryParameters: {'cicloId': creado.id},
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = comoErrorApi(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final ciclosVigentes = ref.watch(ciclosVigentesProvider).valueOrNull ?? const [];
    final madresOcupadas = ciclosVigentes.map((c) => c.madre.id).toSet();
    final fechaEstimada = calcularFechaPartoReferencial(_fechaEncaste);
    final esFutura = _esFechaFutura;

    return Scaffold(
      appBar: AppBar(title: const Text('Registrar encaste')),
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          // ── Paso 1: Reproductores ────────────────────────────────────────
          OviTarjeta(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OviEncabezadoSeccion(
                  titulo: 'Ovejas involucradas',
                  detalle: 'Paso 1 de 4',
                ),
                CampoSeleccion(
                  etiqueta: 'Hembra reproductora',
                  obligatorio: true,
                  icono: Icons.female_rounded,
                  resumen: _madre == null
                      ? 'Seleccionar hembra disponible'
                      : '#${_madre!.numeroOreja} · ${Fmt.oGuion(_madre!.raza)}',
                  error: _error?.codigo == 'MADRE_REQUERIDA' ? _error!.mensaje : null,
                  alTocar: () async {
                    final elegida = await elegirAnimalReproductor(
                      context,
                      sexo: 'HEMBRA',
                      titulo: 'Hembra reproductora',
                      seleccionadoId: _madre?.id,
                      excluidosIds: madresOcupadas,
                    );
                    if (elegida != null && elegida.id.isNotEmpty) {
                      setState(() {
                        _madre = elegida;
                        if (_error?.codigo == 'MADRE_REQUERIDA') _error = null;
                      });
                    }
                  },
                ),
                const SizedBox(height: 16),
                CampoSeleccion(
                  etiqueta: _tipoEncaste == 'MONTA_NATURAL'
                      ? 'Carnero padre'
                      : 'Carnero padre (opcional)',
                  obligatorio: _tipoEncaste == 'MONTA_NATURAL',
                  icono: Icons.male_rounded,
                  resumen: _padre == null
                      ? (_tipoEncaste == 'MONTA_NATURAL'
                          ? 'Seleccionar carnero padre'
                          : 'Sin carnero asignado')
                      : '#${_padre!.numeroOreja} · ${Fmt.oGuion(_padre!.raza)}',
                  error: _error?.codigo == 'PADRE_REQUERIDO' ? _error!.mensaje : null,
                  alTocar: () async {
                    final elegido = await elegirAnimalReproductor(
                      context,
                      sexo: 'MACHO',
                      titulo: 'Carnero reproductor padre',
                      seleccionadoId: _padre?.id,
                      permitirLimpiar: _tipoEncaste == 'INSEMINACION',
                    );
                    if (elegido == null) return;
                    setState(() {
                      _padre = elegido.id.isEmpty ? null : elegido;
                      if (_error?.codigo == 'PADRE_REQUERIDO') _error = null;
                    });
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ── Paso 2: Fecha y hora ─────────────────────────────────────────
          OviTarjeta(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OviEncabezadoSeccion(
                  titulo: 'Fecha y hora del encaste',
                  detalle: 'Paso 2 de 4',
                ),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today_rounded, size: 18),
                        label: Text(Fmt.fecha(_fechaEncaste)),
                        onPressed: _elegirFecha,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.schedule_rounded, size: 18),
                        label: Text(Fmt.hora(_fechaEncaste)),
                        onPressed: _elegirHora,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.my_location_rounded, size: 16),
                      label: const Text('Hora actual'),
                      onPressed: () => setState(() => _fechaEncaste = DateTime.now()),
                    ),
                    ActionChip(
                      label: const Text('-1 h'),
                      onPressed: () => _ajustarHora(horas: -1),
                    ),
                    ActionChip(
                      label: const Text('+1 h'),
                      onPressed: () => _ajustarHora(horas: 1),
                    ),
                    ActionChip(
                      label: const Text('-15 m'),
                      onPressed: () => _ajustarHora(minutos: -15),
                    ),
                    ActionChip(
                      label: const Text('+15 m'),
                      onPressed: () => _ajustarHora(minutos: 15),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ── Paso 3: Tipo de encaste ──────────────────────────────────────
          OviTarjeta(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OviEncabezadoSeccion(
                  titulo: 'Tipo de encaste',
                  detalle: 'Paso 3 de 4',
                ),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'MONTA_NATURAL',
                        icon: Icon(Icons.pets_rounded, size: 18),
                        label: Text('Monta natural'),
                      ),
                      ButtonSegment(
                        value: 'INSEMINACION',
                        icon: Icon(Icons.biotech_rounded, size: 18),
                        label: Text('Inseminación'),
                      ),
                    ],
                    selected: {_tipoEncaste},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => setState(() {
                      _tipoEncaste = s.first;
                      if (_tipoEncaste == 'INSEMINACION' &&
                          _error?.codigo == 'PADRE_REQUERIDO') {
                        _error = null;
                      }
                    }),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ── Paso 4: Observaciones ────────────────────────────────────────
          OviTarjeta(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OviEncabezadoSeccion(
                  titulo: 'Observaciones de campo',
                  detalle: 'Paso 4 de 4',
                ),
                TextFormField(
                  controller: _observaciones,
                  maxLines: 3,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                    hintText: 'Celo detectado, observaciones del servicio en corral…',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ── Banner contextual (estimación 150d o programación futura) ────
          OviTarjeta(
            color: esFutura ? OviColores.advertenciaFondo : OviColores.superficieSecundaria,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: esFutura ? OviColores.advertencia : OviColores.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    esFutura ? Icons.event_note_rounded : Icons.hourglass_top_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        esFutura
                            ? 'Encaste programado a futuro'
                            : 'Parición estimada referencial',
                        style: texto.titleSmall?.copyWith(
                          color: esFutura
                              ? const Color(0xFF92400E)
                              : OviColores.primaryDark,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        esFutura
                            ? 'Se agendará en el Calendario para el ${Fmt.fecha(_fechaEncaste)}. Deberás confirmarlo manualmente cuando ocurra para iniciar el conteo de gestación.'
                            : 'Valor teórico referencial (150 días): ${Fmt.fecha(fechaEstimada)}. Se abrirá el ciclo activo y quedará registrado en la bitácora.',
                        style: texto.bodySmall?.copyWith(
                          color: OviColores.textoPrimario,
                        ),
                      ),
                    ],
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
                  const Icon(Icons.error_outline_rounded, size: 19, color: OviColores.peligro),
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
            onPressed: _enviando ? null : _guardar,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(OviTema.alturaMinimaControl + 6),
            ),
            icon: _enviando
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                  )
                : Icon(esFutura ? Icons.event_available_rounded : Icons.assignment_turned_in_rounded),
            label: Text(
              esFutura ? 'Programar encaste' : 'Registrar encaste en ciclos activos',
            ),
          ),
        ],
      ),
    );
  }
}
