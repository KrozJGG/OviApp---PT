import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/alertas_tiempo_real/preferencias_alertas.dart';
import '../../../core/router/rutas.dart';
import '../../../core/tema/ovi_colores.dart';
import '../datos/alerta.dart';
import '../datos/horario_deteccion.dart';
import '../vigilancia_proveedores.dart';

/// Barra fija superior que muestra en todo momento el conteo de ovejas
/// detectadas frente a las activas del predio y el estado de pausa de alertas.
class BarraConteoEnVivo extends ConsumerWidget {
  const BarraConteoEnVivo({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estadoAsync = ref.watch(estadoVigilanciaEnVivoProvider);
    final pausadas = ref.watch(alertasPausadasProvider);
    final dispositivo = estadoAsync.valueOrNull?.principal;

    final _EstiloBarra estilo = _resolverEstilo(estadoAsync, dispositivo);

    return Material(
      color: estilo.fondo,
      child: SafeArea(
        bottom: false,
        child: InkWell(
          onTap: () => context.goNamed(Rutas.vigilancia),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(estilo.icono, size: 17, color: estilo.tinta),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          estilo.textoPrincipal,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: estilo.tinta,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ),
                      if (estilo.etiquetaSecundaria != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            estilo.etiquetaSecundaria!,
                            style: TextStyle(
                              color: estilo.tinta,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (pausadas) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => context.goNamed(Rutas.mas),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: OviColores.advertencia,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.notifications_off_rounded,
                            size: 13,
                            color: Color(0xFF1A1A2E),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Pausadas',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1A1A2E),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else ...[
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: estilo.tinta.withValues(alpha: 0.8),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static _EstiloBarra _resolverEstilo(
    AsyncValue<EstadoVigilancia> async,
    DispositivoEdge? d,
  ) {
    if (async.isLoading && d == null) {
      return const _EstiloBarra(
        fondo: OviColores.primaryDark,
        tinta: Colors.white,
        icono: Icons.sensors_rounded,
        textoPrincipal: 'Conectando monitoreo…',
      );
    }
    if (d == null) {
      return const _EstiloBarra(
        fondo: OviColores.textoPrimario,
        tinta: Colors.white,
        icono: Icons.videocam_off_outlined,
        textoPrincipal: 'Sin cámara registrada',
      );
    }

    final esperadas = d.conteoEsperado;
    final detectadas = d.ultimoConteo;

    if (!d.enLinea) {
      final resumen = (d.deteccionActiva && detectadas != null && esperadas != null)
          ? '$detectadas / $esperadas ovejas · Sin señal'
          : 'Cámara sin señal';
      return _EstiloBarra(
        fondo: OviColores.textoPrimario,
        tinta: Colors.white,
        icono: Icons.signal_wifi_off_rounded,
        textoPrincipal: resumen,
      );
    }

    if (d.esPausadoManual) {
      final hasta = d.pausadaHasta != null
          ? 'Hasta ${formatearHoraHHmm(d.pausadaHasta!)}'
          : 'Manual';
      return _EstiloBarra(
        fondo: const Color(0xFFB45309),
        tinta: Colors.white,
        icono: Icons.pause_circle_filled_rounded,
        textoPrincipal: 'Detección pausada',
        etiquetaSecundaria: hasta,
      );
    }

    if (d.esFueraDeHorario) {
      final rango = d.horarioDeteccion?.resumen;
      return _EstiloBarra(
        fondo: const Color(0xFF334155),
        tinta: Colors.white,
        icono: Icons.bedtime_rounded,
        textoPrincipal: 'Monitoreo en reposo',
        etiquetaSecundaria: rango ?? 'Fuera de horario',
      );
    }

    if (detectadas == null || esperadas == null) {
      return const _EstiloBarra(
        fondo: OviColores.primaryDark,
        tinta: Colors.white,
        icono: Icons.sensors_rounded,
        textoPrincipal: 'En línea · Esperando conteo',
      );
    }

    final faltantes = esperadas - detectadas;
    if (faltantes > 0) {
      return _EstiloBarra(
        fondo: OviColores.peligro,
        tinta: Colors.white,
        icono: Icons.warning_amber_rounded,
        textoPrincipal: '$detectadas / $esperadas ovejas',
        etiquetaSecundaria: faltantes == 1 ? 'Falta 1' : 'Faltan $faltantes',
      );
    }

    return _EstiloBarra(
      fondo: OviColores.primaryDark,
      tinta: Colors.white,
      icono: Icons.check_circle_rounded,
      textoPrincipal: '$detectadas / $esperadas ovejas',
      etiquetaSecundaria: 'En línea',
    );
  }
}

class _EstiloBarra {
  const _EstiloBarra({
    required this.fondo,
    required this.tinta,
    required this.icono,
    required this.textoPrincipal,
    this.etiquetaSecundaria,
  });

  final Color fondo;
  final Color tinta;
  final IconData icono;
  final String textoPrincipal;
  final String? etiquetaSecundaria;
}
