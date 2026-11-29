import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/alertas_tiempo_real/servicio_alarma_desaparicion.dart';
import '../../../core/formato.dart';
import '../../../core/router/rutas.dart';
import '../../../core/tema/ovi_colores.dart';

/// Overlay bloqueante de emergencia que se superpone sobre toda la aplicación
/// cuando llega una alerta persistente (> 1 min) de posible desaparición.
class OverlayAlarmaDesaparicion extends ConsumerWidget {
  const OverlayAlarmaDesaparicion({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alarma = ref.watch(alarmaDesaparicionProvider);
    if (alarma == null) return const SizedBox.shrink();

    return ModalAlarmaDesaparicion(
      alarma: alarma,
      alAceptar: () => ref.read(alarmaDesaparicionProvider.notifier).detener(),
      alVerCamara: () {
        final idDisp = alarma.idDispositivo;
        ref.read(alarmaDesaparicionProvider.notifier).detener();
        if (idDisp.isNotEmpty) {
          ref.read(routerProvider).goNamed(
            Rutas.vigilanciaEnVivo,
            pathParameters: {'idDispositivo': idDisp},
          );
        } else {
          ref.read(routerProvider).goNamed(Rutas.vigilancia);
        }
      },
    );
  }
}

class ModalAlarmaDesaparicion extends StatelessWidget {
  const ModalAlarmaDesaparicion({
    super.key,
    required this.alarma,
    required this.alAceptar,
    required this.alVerCamara,
  });

  final AlarmaDesaparicionActiva alarma;
  final VoidCallback alAceptar;
  final VoidCallback alVerCamara;

  @override
  Widget build(BuildContext context) {
    final faltantes = alarma.faltantes;
    final textoFaltantes = faltantes == 1
        ? 'Falta 1 oveja por más de 1 minuto'
        : 'Faltan $faltantes ovejas por más de 1 minuto';

    return PopScope(
      canPop: false,
      child: Material(
        color: Colors.black.withValues(alpha: 0.78),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: OviColores.peligro, width: 3),
                    boxShadow: [
                      BoxShadow(
                        color: OviColores.peligro.withValues(alpha: 0.35),
                        blurRadius: 28,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: const BoxDecoration(
                            color: OviColores.peligroFondo,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.crisis_alert_rounded,
                            color: OviColores.peligro,
                            size: 38,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        '¡POSIBLE DESAPARICIÓN!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFC2381C),
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        textoFaltantes,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: OviColores.textoPrimario,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: OviColores.peligroFondo,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: OviColores.peligro.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              '${alarma.conteoDetectado} / ${alarma.conteoEsperado}',
                              style: const TextStyle(
                                fontSize: 38,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFC2381C),
                                height: 1.05,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Ovejas detectadas vs. activas',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: OviColores.textoSecundario,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${alarma.nombreDispositivo} · ${Fmt.hora(alarma.fechaDeteccion)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: OviColores.textoPrimario,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Al presionar Aceptar dejará de sonar para que puedas actuar. Si el conteo no se normaliza, volverá a sonar en 1 minuto.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: OviColores.textoSecundario,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: alAceptar,
                        style: FilledButton.styleFrom(
                          backgroundColor: OviColores.peligro,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(54),
                        ),
                        icon: const Icon(Icons.volume_off_rounded),
                        label: const Text('Aceptar (silenciar alarma)'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: alVerCamara,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          foregroundColor: OviColores.primary,
                          side: const BorderSide(color: OviColores.primary),
                        ),
                        icon: const Icon(Icons.videocam_rounded),
                        label: const Text('Ver cámara en vivo'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
