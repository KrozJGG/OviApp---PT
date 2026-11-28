import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/router/rutas.dart';
import '../../../core/tema/ovi_colores.dart';
import '../../../core/tema/ovi_tema.dart';
import '../../../core/widgets/ovi_estados.dart';
import '../../../core/widgets/ovi_widgets.dart';
import '../datos/ciclo_reproductivo.dart';
import '../reproduccion_proveedores.dart';

/// Vista 1 — Hub principal de Gestión del Ciclo Reproductivo Ovino.
///
/// Adapta la guía de Google Stitch a la paleta corporativa `OviColores` y a los
/// datos reales del predio (gestaciones activas, partos previstos en 7 días,
/// hembras activas y alertas de ventana crítica de parición).
class PantallaReproduccion extends ConsumerWidget {
  const PantallaReproduccion({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resumen = ref.watch(resumenReproduccionProvider);
    final texto = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ciclo reproductivo'),
        actions: [
          if (resumen.valueOrNull != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: OviChip(
                  texto: resumen.value!.predioNombre,
                  tono: TonoChip.info,
                  icono: Icons.landscape_outlined,
                ),
              ),
            ),
        ],
      ),
      body: OviAsync<ResumenReproduccion>(
        valor: resumen,
        alReintentar: () => ref.invalidate(resumenReproduccionProvider),
        enDatos: (r) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(resumenReproduccionProvider);
            ref.invalidate(ciclosVigentesProvider);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              // ── Métricas clave del rebaño ────────────────────────────────
              OviTarjeta(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OviEncabezadoSeccion(
                      titulo: 'Estado reproductivo',
                      accion: r.encastesProgramados > 0
                          ? OviChip(
                              texto:
                                  '${r.encastesProgramados} programado${r.encastesProgramados == 1 ? '' : 's'}',
                              tono: TonoChip.info,
                              icono: Icons.event_outlined,
                            )
                          : null,
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: OviMetrica(
                            valor: '${r.gestacionesActivas}',
                            etiqueta: 'Gestaciones\nactivas',
                            color: OviColores.primary,
                            alTocar: () => context.goNamed(Rutas.ciclosActivos),
                          ),
                        ),
                        Expanded(
                          child: OviMetrica(
                            valor: '${r.partosProximos7Dias}',
                            etiqueta: 'Partos\nen 7 días',
                            color: r.partosProximos7Dias > 0
                                ? OviColores.advertencia
                                : OviColores.textoSecundario,
                            alTocar: () => context.goNamed(Rutas.ciclosActivos),
                          ),
                        ),
                        Expanded(
                          child: OviMetrica(
                            valor: '${r.hembrasActivas}',
                            etiqueta: 'Hembras\nactivas',
                            color: OviColores.exito,
                            alTocar: () => context.goNamed(Rutas.rebano),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // ── Tarjetas de acceso prioritario ───────────────────────────
              _TarjetaAccion(
                icono: Icons.favorite_rounded,
                colorIcono: OviColores.primary,
                fondoIcono: OviColores.superficieSecundaria,
                titulo: 'Registrar encaste',
                etiquetaChip: 'Servicio',
                descripcion:
                    'Registrar monta natural o inseminación (realizada hoy/antes o programada a futuro).',
                textoBoton: 'Iniciar registro',
                primario: true,
                alTocar: () => context.goNamed(Rutas.encasteNuevo),
              ),
              const SizedBox(height: 12),

              _TarjetaAccion(
                icono: Icons.child_care_rounded,
                colorIcono: OviColores.exito,
                fondoIcono: OviColores.exitoFondo,
                titulo: 'Registrar parto',
                etiquetaChip: r.gestacionesActivas > 0
                    ? '${r.gestacionesActivas} activa${r.gestacionesActivas == 1 ? '' : 's'}'
                    : null,
                descripcion:
                    'Cierre de ciclo gestacional, peso al nacer, vigor y alta automática de crías en Rebaño.',
                textoBoton: 'Registrar parto',
                colorBoton: OviColores.acento,
                primario: true,
                alTocar: () {
                  if (r.gestacionesActivas == 0) {
                    mostrarMensaje(
                      context,
                      'No hay gestaciones activas. Registra o confirma un encaste primero.',
                    );
                    return;
                  }
                  context.goNamed(Rutas.partoNuevo);
                },
              ),
              const SizedBox(height: 12),

              _TarjetaAccion(
                icono: Icons.timelapse_rounded,
                colorIcono: OviColores.primaryDark,
                fondoIcono: OviColores.superficieSecundaria,
                titulo: 'Ver ciclos activos',
                etiquetaChip: (r.gestacionesActivas + r.encastesProgramados) > 0
                    ? '${r.gestacionesActivas + r.encastesProgramados} vigente${(r.gestacionesActivas + r.encastesProgramados) == 1 ? '' : 's'}'
                    : null,
                descripcion:
                    'Monitoreo gestacional continuo (ref. 150 días), confirmación de encastes programados y registro de partos.',
                textoBoton: 'Ver listado activo',
                primario: false,
                alTocar: () => context.goNamed(Rutas.ciclosActivos),
              ),

              // ── Alertas próximas de parto ────────────────────────────────
              const SizedBox(height: 24),
              OviEncabezadoSeccion(
                titulo: 'Alertas próximas de parto',
                accion: r.alertasParto.isNotEmpty
                    ? const OviChip(
                        texto: 'Prioridad alta',
                        tono: TonoChip.advertencia,
                        icono: Icons.notification_important_rounded,
                      )
                    : null,
              ),
              if (r.alertasParto.isEmpty)
                OviTarjeta(
                  color: OviColores.neutroFondo,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.verified_outlined,
                        color: OviColores.exito,
                        size: 24,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Sin hembras en ventana crítica de parición (día 140 o más).',
                          style: texto.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (final alerta in r.alertasParto) ...[
                  _TarjetaAlertaParto(ciclo: alerta),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TarjetaAccion extends StatelessWidget {
  const _TarjetaAccion({
    required this.icono,
    required this.colorIcono,
    required this.fondoIcono,
    required this.titulo,
    required this.descripcion,
    required this.textoBoton,
    required this.primario,
    required this.alTocar,
    this.etiquetaChip,
    this.colorBoton,
  });

  final IconData icono;
  final Color colorIcono;
  final Color fondoIcono;
  final String titulo;
  final String? etiquetaChip;
  final String descripcion;
  final String textoBoton;
  final bool primario;
  final Color? colorBoton;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;

    return OviTarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: fondoIcono,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icono, color: colorIcono, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(titulo, style: texto.titleMedium)),
                        if (etiquetaChip != null)
                          OviChip(texto: etiquetaChip!, tono: TonoChip.info),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(descripcion, style: texto.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (primario)
            FilledButton(
              onPressed: alTocar,
              style: colorBoton == null
                  ? FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    )
                  : FilledButton.styleFrom(
                      backgroundColor: colorBoton,
                      minimumSize: const Size.fromHeight(52),
                    ),
              child: Text(textoBoton),
            )
          else
            OutlinedButton(
              onPressed: alTocar,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              child: Text(textoBoton),
            ),
        ],
      ),
    );
  }
}

class _TarjetaAlertaParto extends StatelessWidget {
  const _TarjetaAlertaParto({required this.ciclo});

  final CicloReproductivo ciclo;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final progreso = (ciclo.progresoPct / 100).clamp(0.0, 1.0);
    final esUrgente = ciclo.diasTranscurridos >= 146;

    return OviTarjeta(
      alTocar: () => context.goNamed(
        Rutas.ciclosActivos,
        queryParameters: {'cicloId': ciclo.id},
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OviIconoSexo(sexo: ciclo.madre.sexo, tamano: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('#${ciclo.madre.numeroOreja}', style: texto.titleMedium),
                        const SizedBox(width: 8),
                        OviChip(
                          texto: 'Día ${ciclo.diasTranscurridos}',
                          tono: esUrgente ? TonoChip.peligro : TonoChip.advertencia,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${Fmt.oGuion(ciclo.madre.raza)} · Ref. ${Fmt.fecha(ciclo.fechaPartoEstimada)}',
                      style: texto.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Progreso gestacional (ref. 150 d)', style: texto.bodySmall),
              Text(
                '${ciclo.progresoPct.toStringAsFixed(0)}% (${ciclo.diasTranscurridos}/150 d)',
                style: texto.bodySmall?.copyWith(
                  color: OviColores.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progreso,
              minHeight: 8,
              backgroundColor: OviColores.superficieSecundaria,
              color: esUrgente ? OviColores.peligro : OviColores.advertencia,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, OviTema.alturaMinimaControl),
                  ),
                  onPressed: () => context.goNamed(
                    Rutas.ciclosActivos,
                    queryParameters: {'cicloId': ciclo.id},
                  ),
                  child: const Text('Ver ciclo'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, OviTema.alturaMinimaControl),
                  ),
                  onPressed: () => context.goNamed(
                    Rutas.partoNuevo,
                    queryParameters: {'cicloId': ciclo.id},
                  ),
                  child: const Text('Marcar parto'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
