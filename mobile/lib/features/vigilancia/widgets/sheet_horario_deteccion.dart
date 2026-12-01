import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/red/cliente_api.dart';
import '../../../core/tema/ovi_colores.dart';
import '../../../core/widgets/ovi_widgets.dart';
import '../datos/alerta.dart';
import '../datos/horario_deteccion.dart';
import '../vigilancia_proveedores.dart';

/// Abre el configurador de horario diario de detección para el Productor.
Future<void> mostrarSheetHorarioDeteccion(
  BuildContext context, {
  required DispositivoEdge dispositivo,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: OviColores.tarjeta,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _SheetHorarioDeteccion(dispositivo: dispositivo),
  );
}

/// Muestra un selector rápido cuando el Productor pausa manualmente durante un
/// horario activo, permitiendo elegir entre pausar hasta el fin del turno o
/// hasta reactivar manualmente.
///
/// Retorna `'HASTA_FIN_TURNO'`, `'INDEFINIDA'`, o `null` si canceló.
Future<String?> mostrarOpcionesPausaDeteccion(
  BuildContext context, {
  required HorarioDeteccion horario,
}) {
  return showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    backgroundColor: OviColores.tarjeta,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      final texto = Theme.of(ctx).textTheme;
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: OviColores.borde,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('Pausar detección de ovejas', style: texto.titleMedium),
            const SizedBox(height: 4),
            Text(
              'El video en vivo seguirá disponible y las alertas previas dejarán de sonar.',
              style: texto.bodySmall,
            ),
            const SizedBox(height: 16),
            _OpcionPausa(
              icono: Icons.schedule_rounded,
              titulo: 'Hasta el fin del turno (${horario.horaFin})',
              subtitulo:
                  'Se reactivará automáticamente el próximo día a las ${horario.horaInicio}.',
              destacada: true,
              alTocar: () => Navigator.of(ctx).pop('HASTA_FIN_TURNO'),
            ),
            const SizedBox(height: 10),
            _OpcionPausa(
              icono: Icons.pause_circle_outline_rounded,
              titulo: 'Hasta reactivar manualmente',
              subtitulo:
                  'La detección quedará detenida hasta que vuelvas a reanudarla.',
              destacada: false,
              alTocar: () => Navigator.of(ctx).pop('INDEFINIDA'),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      );
    },
  );
}

class _OpcionPausa extends StatelessWidget {
  const _OpcionPausa({
    required this.icono,
    required this.titulo,
    required this.subtitulo,
    required this.destacada,
    required this.alTocar,
  });

  final IconData icono;
  final String titulo;
  final String subtitulo;
  final bool destacada;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Material(
      color: destacada ? OviColores.superficie : OviColores.tarjeta,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: destacada ? OviColores.primary : OviColores.borde,
          width: destacada ? 1.4 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: destacada
                      ? OviColores.superficieSecundaria
                      : OviColores.neutroFondo,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icono,
                  color: destacada
                      ? OviColores.primaryDark
                      : OviColores.textoSecundario,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: texto.titleSmall),
                    const SizedBox(height: 2),
                    Text(subtitulo, style: texto.bodySmall),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: OviColores.textoSecundario,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetHorarioDeteccion extends ConsumerStatefulWidget {
  const _SheetHorarioDeteccion({required this.dispositivo});

  final DispositivoEdge dispositivo;

  @override
  ConsumerState<_SheetHorarioDeteccion> createState() =>
      _SheetHorarioDeteccionState();
}

class _SheetHorarioDeteccionState
    extends ConsumerState<_SheetHorarioDeteccion> {
  late bool _activo;
  late String _horaInicio;
  late String _horaFin;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    final inicial = widget.dispositivo.horarioDeteccion ?? HorarioDeteccion.defecto;
    _activo = inicial.activo;
    _horaInicio = inicial.horaInicio;
    _horaFin = inicial.horaFin;
  }

  HorarioDeteccion get _borrador => HorarioDeteccion(
        activo: _activo,
        horaInicio: _horaInicio,
        horaFin: _horaFin,
      );

  TimeOfDay _aTimeOfDay(String hhmm) {
    final partes = hhmm.split(':');
    return TimeOfDay(
      hour: int.parse(partes[0]),
      minute: int.parse(partes[1]),
    );
  }

  String _desdeTimeOfDay(TimeOfDay t) {
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  Future<void> _seleccionarHora({required bool esInicio}) async {
    final actual = _aTimeOfDay(esInicio ? _horaInicio : _horaFin);
    final elegida = await showTimePicker(
      context: context,
      initialTime: actual,
      helpText: esInicio ? 'Hora de inicio de detección' : 'Hora de fin de detección',
      builder: (ctx, child) {
        return MediaQuery(
          data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        );
      },
    );
    if (elegida == null || !mounted) return;
    setState(() {
      final formateada = _desdeTimeOfDay(elegida);
      if (esInicio) {
        _horaInicio = formateada;
      } else {
        _horaFin = formateada;
      }
    });
  }

  Future<void> _guardar() async {
    final borrador = _borrador;
    if (!borrador.esValido || _guardando) return;

    setState(() => _guardando = true);
    try {
      await ref
          .read(vigilanciaRepositorioProvider)
          .guardarHorarioDeteccion(widget.dispositivo.id, borrador);
      if (!mounted) return;
      Navigator.of(context).pop();
      mostrarMensaje(
        context,
        borrador.activo
            ? 'Horario guardado (${borrador.resumen}).'
            : 'Horario desactivado. Monitoreo continuo (24/7).',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      mostrarMensaje(context, comoErrorApi(e).mensaje, esError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final borrador = _borrador;
    final horasIguales = _activo && _horaInicio == _horaFin;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        24 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: OviColores.borde,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(Icons.schedule_rounded, color: OviColores.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Horario de detección', style: texto.titleMedium),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Define en qué horario funciona el conteo automático y las alertas. Fuera de este rango la cámara sigue disponible en vivo.',
            style: texto.bodySmall,
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: OviColores.superficie,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: OviColores.borde),
            ),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Activar horario diario',
                style: texto.titleSmall,
              ),
              subtitle: Text(
                _activo
                    ? 'Detección activa solo dentro del rango'
                    : 'Monitoreo continuo las 24 horas',
                style: texto.bodySmall,
              ),
              value: _activo,
              onChanged: _guardando ? null : (v) => setState(() => _activo = v),
            ),
          ),
          if (_activo) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _SelectorHora(
                    etiqueta: 'Inicio',
                    hora: _horaInicio,
                    habilitado: !_guardando,
                    alTocar: () => _seleccionarHora(esInicio: true),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    color: OviColores.textoSecundario,
                    size: 20,
                  ),
                ),
                Expanded(
                  child: _SelectorHora(
                    etiqueta: 'Fin',
                    hora: _horaFin,
                    habilitado: !_guardando,
                    alTocar: () => _seleccionarHora(esInicio: false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (horasIguales)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: OviColores.peligroFondo,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 16,
                      color: Color(0xFFC2381C),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'La hora de fin debe ser distinta a la hora de inicio.',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFC2381C),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (borrador.cruzaMedianoche)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: OviColores.superficieSecundaria,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.nightlight_round,
                      size: 16,
                      color: OviColores.primaryDark,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Horario nocturno: detecta desde las $_horaInicio hasta las $_horaFin del día siguiente.',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: OviColores.primaryDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _guardando ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancelar'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: (borrador.esValido && !_guardando) ? _guardar : null,
                  child: _guardando
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Guardar'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SelectorHora extends StatelessWidget {
  const _SelectorHora({
    required this.etiqueta,
    required this.hora,
    required this.habilitado,
    required this.alTocar,
  });

  final String etiqueta;
  final String hora;
  final bool habilitado;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Material(
      color: OviColores.tarjeta,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: OviColores.borde),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: habilitado ? alTocar : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(etiqueta, style: texto.bodySmall),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    hora,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: OviColores.primaryDark,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.access_time_rounded,
                    size: 18,
                    color: OviColores.primary,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
