import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/alertas_tiempo_real/preferencias_alertas.dart';
import '../../../core/formato.dart';
import '../../../core/red/cliente_api.dart';
import '../../../core/router/rutas.dart';
import '../../../core/tema/ovi_colores.dart';
import '../../../core/widgets/ovi_estados.dart';
import '../../../core/widgets/ovi_widgets.dart';
import '../../auth/sesion.dart';
import '../datos/alerta.dart';
import '../datos/horario_deteccion.dart';
import '../vigilancia_proveedores.dart';
import '../widgets/banner_alerta_pendiente.dart';
import '../widgets/sheet_horario_deteccion.dart';

/// Pantalla 10 — Vigilancia del rebaño (IF2-SAL).
///
/// Muestra lo que detecta la cámara: el ia-engine envía cada pocos segundos la
/// cantidad de ovejas detectadas, y aquí se compara con las ovejas activas que
/// el usuario tiene registradas.
class PantallaVigilancia extends ConsumerWidget {
  const PantallaVigilancia({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estado = ref.watch(estadoVigilanciaEnVivoProvider);
    final alertasPendientes = ref.watch(alertasPendientesProvider);
    final pausadas = ref.watch(alertasPausadasProvider);
    final esProductor = ref.watch(esProductorProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.videocam_rounded, color: OviColores.primary),
            SizedBox(width: 10),
            Text('Vigilancia del rebaño'),
          ],
        ),
        titleSpacing: 20,
        actions: [
          IconButton(
            tooltip: 'Historial de alertas',
            onPressed: () => context.goNamed(Rutas.vigilanciaAlertas),
            icon: const Icon(Icons.history_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(estadoVigilanciaProvider);
          ref.invalidate(alertasPendientesProvider);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          children: [
            if (pausadas)
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: OviColores.advertenciaFondo,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: OviColores.advertencia),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.notifications_off_rounded,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Alertas pausadas en este teléfono (modo emergencia).',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => ref
                          .read(alertasPausadasProvider.notifier)
                          .establecer(false),
                      child: const Text('Reactivar'),
                    ),
                  ],
                ),
              ),
            if (alertasPendientes.valueOrNull case final pendientes?
                when pendientes.isNotEmpty)
              for (final alerta in pendientes)
                BannerAlertaPendiente(alerta: alerta),
            OviAsync<EstadoVigilancia>(
              valor: estado,
              alReintentar: () => ref.invalidate(estadoVigilanciaProvider),
              enDatos: (e) =>
                  _TarjetaEstado(estado: e, esProductor: esProductor),
            ),
            const SizedBox(height: 16),
            OviTarjeta(
              alTocar: () => context.goNamed(Rutas.vigilanciaAlertas),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                      color: OviColores.superficieSecundaria,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.notifications_active_outlined,
                      color: OviColores.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Historial de alertas',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Revisa alertas pasadas, filtros y quién las atendió',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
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
          ],
        ),
      ),
    );
  }
}

/// Estado del dispositivo: si está en línea, cuándo detectó por última vez,
/// su horario/estado de monitoreo y cuántas ovejas vio frente a las activas.
class _TarjetaEstado extends ConsumerStatefulWidget {
  const _TarjetaEstado({required this.estado, required this.esProductor});

  final EstadoVigilancia estado;
  final bool esProductor;

  @override
  ConsumerState<_TarjetaEstado> createState() => _TarjetaEstadoState();
}

class _TarjetaEstadoState extends ConsumerState<_TarjetaEstado> {
  bool _actualizandoPausa = false;

  Future<void> _pausarDeteccion(DispositivoEdge d) async {
    if (_actualizandoPausa) return;

    String modo = 'INDEFINIDA';
    if (d.tieneHorarioActivo && d.horarioDeteccion != null) {
      final elegido = await mostrarOpcionesPausaDeteccion(
        context,
        horario: d.horarioDeteccion!,
      );
      if (elegido == null || !mounted) return;
      modo = elegido;
    }

    setState(() => _actualizandoPausa = true);
    try {
      await ref
          .read(vigilanciaRepositorioProvider)
          .actualizarPausaDeteccion(d.id, pausada: true, modo: modo);
      if (!mounted) return;
      mostrarMensaje(
        context,
        modo == 'HASTA_FIN_TURNO' && d.horarioDeteccion != null
            ? 'Detección pausada hasta las ${d.horarioDeteccion!.horaFin}.'
            : 'Detección pausada manualmente.',
      );
    } catch (e) {
      if (!mounted) return;
      mostrarMensaje(context, comoErrorApi(e).mensaje, esError: true);
    } finally {
      if (mounted) setState(() => _actualizandoPausa = false);
    }
  }

  Future<void> _reanudarDeteccion(DispositivoEdge d) async {
    if (_actualizandoPausa) return;

    setState(() => _actualizandoPausa = true);
    try {
      await ref
          .read(vigilanciaRepositorioProvider)
          .actualizarPausaDeteccion(d.id, pausada: false);
      if (!mounted) return;
      mostrarMensaje(
        context,
        'Detección reanudada. El conteo se actualizará en unos segundos.',
      );
    } catch (e) {
      if (!mounted) return;
      mostrarMensaje(context, comoErrorApi(e).mensaje, esError: true);
    } finally {
      if (mounted) setState(() => _actualizandoPausa = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final d = widget.estado.principal;

    if (d == null) {
      return const OviEstadoVacio(
        mensaje: 'No hay cámaras registradas',
        detalle:
            'El predio todavía no tiene un dispositivo de detección asociado.',
        icono: Icons.videocam_off_outlined,
      );
    }

    final detectadas = d.ultimoConteo;
    final esperadas = d.conteoEsperado;
    final faltantes = (detectadas != null && esperadas != null)
        ? (esperadas - detectadas)
        : 0;
    final hayDeficit = d.deteccionActiva && faltantes > 0;
    final esNormal =
        d.deteccionActiva && detectadas != null && esperadas != null && !hayDeficit;

    final Color fondoDetectadas = detectadas == null
        ? OviColores.neutroFondo
        : (hayDeficit ? OviColores.peligroFondo : OviColores.exitoFondo);
    final Color tintaDetectadas = detectadas == null
        ? OviColores.textoSecundario
        : (hayDeficit ? const Color(0xFFC2381C) : const Color(0xFF15803D));

    final (chipTexto, chipTono, chipIcono) = !d.enLinea
        ? ('Sin señal', TonoChip.neutro, Icons.signal_wifi_statusbar_null_rounded)
        : d.esPausadoManual
            ? ('En pausa', TonoChip.advertencia, Icons.pause_circle_outline_rounded)
            : d.esFueraDeHorario
                ? ('En reposo', TonoChip.info, Icons.bedtime_outlined)
                : ('En línea', TonoChip.exito, Icons.circle);

    final estiloSecundario = FilledButton.styleFrom(
      backgroundColor: OviColores.superficieSecundaria,
      foregroundColor: OviColores.primaryDark,
      minimumSize: const Size.fromHeight(48),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      textStyle: const TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
      ),
    );

    return OviTarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(d.nombre, style: texto.titleMedium)),
              OviChip(
                texto: chipTexto,
                tono: chipTono,
                icono: chipIcono,
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (d.estaEnReposo)
            _PanelEnReposo(dispositivo: d)
          else ...[
            // ── Panel comparativo destacado: Detectadas vs. Activas ────────
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: fondoDetectadas,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: hayDeficit
                            ? OviColores.peligro.withValues(alpha: 0.45)
                            : (esNormal
                                  ? OviColores.exito.withValues(alpha: 0.45)
                                  : OviColores.borde),
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          detectadas == null ? '—' : '$detectadas',
                          style: TextStyle(
                            fontSize: 38,
                            fontWeight: FontWeight.w800,
                            height: 1.05,
                            color: tintaDetectadas,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Ovejas detectadas',
                          textAlign: TextAlign.center,
                          style: texto.bodySmall?.copyWith(
                            color: tintaDetectadas,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: OviColores.superficie,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: OviColores.borde),
                    ),
                    child: Column(
                      children: [
                        Text(
                          esperadas == null ? '—' : '$esperadas',
                          style: const TextStyle(
                            fontSize: 38,
                            fontWeight: FontWeight.w800,
                            height: 1.05,
                            color: OviColores.primaryDark,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Activas en rebaño',
                          textAlign: TextAlign.center,
                          style: texto.bodySmall?.copyWith(
                            color: OviColores.primaryDark,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (esNormal || hayDeficit) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: hayDeficit
                      ? OviColores.peligroFondo
                      : OviColores.exitoFondo,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      hayDeficit
                          ? Icons.warning_amber_rounded
                          : Icons.verified_rounded,
                      size: 17,
                      color: hayDeficit
                          ? const Color(0xFFC2381C)
                          : const Color(0xFF15803D),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      hayDeficit
                          ? (faltantes == 1
                                ? 'Falta 1 oveja en el encuadre'
                                : 'Faltan $faltantes ovejas en el encuadre')
                          : 'Rebaño completo en cámara',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: hayDeficit
                            ? const Color(0xFFC2381C)
                            : const Color(0xFF15803D),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Dato(
                  etiqueta: d.estaEnReposo
                      ? 'Última señal'
                      : 'Última detección',
                  valor: d.ultimoHeartbeat == null
                      ? 'Sin datos'
                      : Fmt.hace(d.ultimoHeartbeat!),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Zona de detección', style: texto.bodySmall),
                    const SizedBox(height: 4),
                    OviChip(
                      texto: d.resumenRoi,
                      tono: d.tieneRoi ? TonoChip.info : TonoChip.neutro,
                      icono: d.tieneRoi
                          ? Icons.crop_free_rounded
                          : Icons.fullscreen_rounded,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text('Horario de detección:', style: texto.bodySmall),
              const SizedBox(width: 8),
              Flexible(
                child: OviChip(
                  texto: d.resumenHorario,
                  tono: d.tieneHorarioActivo ? TonoChip.info : TonoChip.neutro,
                  icono: Icons.schedule_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Siempre disponible, incluso en reposo o con el chip en "Sin señal":
          // la cámara emite video por MediaMTX de forma independiente del motor IA.
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => context.goNamed(
                Rutas.vigilanciaEnVivo,
                pathParameters: {'idDispositivo': d.id},
              ),
              icon: const Icon(Icons.play_circle_outline_rounded, size: 20),
              label: const Text('Ver en vivo'),
            ),
          ),
          if (widget.esProductor) ...[
            if (d.esPausadoManual) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed:
                      _actualizandoPausa ? null : () => _reanudarDeteccion(d),
                  icon: _actualizandoPausa
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.play_arrow_rounded, size: 22),
                  label: const Text('Reanudar detección'),
                ),
              ),
            ] else if (d.deteccionActiva) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed:
                      _actualizandoPausa ? null : () => _pausarDeteccion(d),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFB45309),
                    side: const BorderSide(color: OviColores.advertencia),
                  ),
                  icon: _actualizandoPausa
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.pause_circle_outline_rounded, size: 20),
                  label: const Text('Pausar detección'),
                ),
              ),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () => mostrarSheetHorarioDeteccion(
                  context,
                  dispositivo: d,
                ),
                style: estiloSecundario,
                icon: const Icon(Icons.schedule_rounded, size: 20),
                label: const Text('Horario de detección'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () => context.goNamed(
                  Rutas.vigilanciaEnVivo,
                  pathParameters: {'idDispositivo': d.id},
                  queryParameters: const {'editarRoi': 'true'},
                ),
                style: estiloSecundario,
                icon: const Icon(Icons.crop_free_rounded, size: 20),
                label: const Text('Zona de detección'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PanelEnReposo extends StatelessWidget {
  const _PanelEnReposo({required this.dispositivo});

  final DispositivoEdge dispositivo;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final esPausaManual = dispositivo.esPausadoManual;
    final fondo = esPausaManual
        ? OviColores.advertenciaFondo
        : OviColores.superficie;
    final borde = esPausaManual
        ? OviColores.advertencia.withValues(alpha: 0.6)
        : OviColores.primaryLight.withValues(alpha: 0.45);
    final tinta = esPausaManual
        ? const Color(0xFF92400E)
        : OviColores.primaryDark;
    final icono = esPausaManual
        ? Icons.pause_circle_filled_rounded
        : Icons.bedtime_rounded;

    final titulo = esPausaManual
        ? 'Detección pausada manualmente'
        : 'Detección en reposo por horario';

    final String detalle;
    if (esPausaManual) {
      if (dispositivo.pausadaHasta != null) {
        final horaFin = formatearHoraHHmm(dispositivo.pausadaHasta!);
        final inicio = dispositivo.horarioDeteccion?.horaInicio;
        detalle = inicio != null
            ? 'Pausada hasta las $horaFin. Se reactivará automáticamente a las $inicio.'
            : 'Pausada temporalmente hasta las $horaFin.';
      } else {
        detalle =
            'El modelo de detección está detenido hasta que el productor lo reanude.';
      }
    } else {
      final horario = dispositivo.horarioDeteccion;
      detalle = horario != null && horario.activo
          ? 'Horario activo: ${horario.resumen}. Próximo inicio automático a las ${horario.horaInicio}.'
          : 'Fuera del horario de monitoreo programado.';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borde),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, color: tinta, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: texto.titleSmall?.copyWith(color: tinta),
                ),
                const SizedBox(height: 4),
                Text(
                  detalle,
                  style: texto.bodySmall?.copyWith(color: tinta),
                ),
                const SizedBox(height: 6),
                Text(
                  'Sin alertas activas · Puedes ver la cámara en vivo en cualquier momento.',
                  style: texto.bodySmall?.copyWith(
                    color: tinta.withValues(alpha: 0.85),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(etiqueta, style: texto.bodySmall),
        const SizedBox(height: 2),
        Text(valor, style: texto.titleSmall),
      ],
    );
  }
}
