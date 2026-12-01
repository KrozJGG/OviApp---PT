"""
Punto de entrada del módulo ia-engine.

Ejecutado con: python -m ia_engine

Flujo en CPU con soporte de Región de Interés (ROI):
1. Carga el modelo YOLO en formato ONNX (`task="detect"`).
2. Inicia `CapturadorRTSP` en segundo plano conservando solo el último frame.
3. Sincroniza periódicamente la ROI configurada desde el backend (`GET /edge/configuracion`).
4. Aplica recorte con margen + filtrado exacto por polígono (o frame completo si no hay ROI).
5. Estabiliza el conteo con mediana móvil y envía el heartbeat periódico al backend.

Se detiene limpiamente con Ctrl+C (SIGINT) o SIGTERM (Docker stop).
"""

from __future__ import annotations

import logging
import signal
import statistics
import sys
import threading
import time
from collections import deque

from ultralytics import YOLO

from .captura_rtsp import CapturadorRTSP
from .cliente_api import ClienteAPI
from .config import config, parsear_streams
from .monitoreo import EstadoConfigEdge, parsear_configuracion_edge
from .postproceso import filtrar_contencion
from .roi import RegionInteres, contar_en_roi, recortar_frame

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
    stream=sys.stdout,
)

logger = logging.getLogger("ia_engine")

_REINTENTO_STREAM_SEG = 3.0


def _describir_roi(roi: RegionInteres | None) -> str:
    if roi is None:
        return "imagen completa"
    return f"{roi.tipo} ({len(roi.puntos)} vértices)"


def _sincronizar_configuracion(
    cliente: ClienteAPI,
    actual: EstadoConfigEdge,
) -> tuple[EstadoConfigEdge, bool, bool]:
    """
    Consulta el backend y reporta cambios en ROI o en el estado de monitoreo.

    Si el backend no responde temporalmente, conserva la ultima configuracion
    conocida para no interrumpir la vigilancia por microcortes de red.
    """
    ok, data = cliente.obtener_configuracion()
    if not ok:
        return actual, False, False

    nueva = parsear_configuracion_edge(data)
    cambio_roi = nueva.roi != actual.roi
    cambio_estado = (
        nueva.deteccion_activa != actual.deteccion_activa
        or nueva.estado_monitoreo != actual.estado_monitoreo
    )

    if cambio_roi:
        logger.info("ROI actualizada → %s", _describir_roi(nueva.roi))

    return nueva, cambio_roi, cambio_estado


def main() -> None:
    """Punto de entrada principal."""
    logger.info("═══════════════════════════════════════════════════")
    logger.info("  OviApp — Módulo de IA (conteo ovino CPU + ONNX)")
    logger.info("═══════════════════════════════════════════════════")

    streams = parsear_streams(config.rtsp_streams)
    if not streams:
        logger.error("No se configuraron streams RTSP. Revisa RTSP_STREAMS.")
        sys.exit(1)

    nombre_stream, url_rtsp = next(iter(streams.items()))
    if len(streams) > 1:
        logger.warning(
            "Se configuraron %d streams; este modo lineal monitoreará '%s'.",
            len(streams),
            nombre_stream,
        )

    if config.tile_size > 0:
        logger.warning(
            "TILE_SIZE=%d configurado, pero Ultralytics 8.4 no soporta el argumento 'tile'; "
            "se ejecutará inferencia de fotograma completo.",
            config.tile_size,
        )

    logger.info("Stream '%s' → %s", nombre_stream, url_rtsp)
    logger.info(
        "Modelo ONNX: %s (imgsz=%d, confianza=%.2f, iou=%.2f, ios=%.2f, intervalo=%.2fs)",
        config.model_path,
        config.imgsz,
        config.confianza_minima,
        config.iou_nms,
        config.ios_contencion,
        config.intervalo_inferencia_seg,
    )
    logger.info(
        "ROI modo=%s (margen=%.2f, sync=%ds) | Mediana=%d muestras | Heartbeat=%ds",
        config.roi_modo,
        config.roi_margen_recorte,
        config.roi_sync_intervalo_seg,
        config.ventana_mediana,
        config.heartbeat_intervalo_seg,
    )

    modelo = YOLO(config.model_path, task="detect")
    cliente = ClienteAPI(backend_url=config.backend_url, api_key=config.edge_api_key)

    detenido = threading.Event()

    def _manejar_senal(signum: int, _frame: object) -> None:
        logger.info("Señal %s recibida — deteniendo...", signal.Signals(signum).name)
        detenido.set()

    signal.signal(signal.SIGINT, _manejar_senal)
    signal.signal(signal.SIGTERM, _manejar_senal)

    estado_edge, _, _ = _sincronizar_configuracion(cliente, EstadoConfigEdge())
    logger.info(
        "Configuración inicial: ROI=%s | Monitoreo=%s (activa=%s)",
        _describir_roi(estado_edge.roi),
        estado_edge.estado_monitoreo,
        estado_edge.deteccion_activa,
    )

    capturador = CapturadorRTSP(url_rtsp=url_rtsp, reintento_seg=_REINTENTO_STREAM_SEG)
    if estado_edge.deteccion_activa:
        capturador.iniciar()
    else:
        logger.info(
            "Iniciando en modo reposo (%s) — inferencia YOLO pausada hasta reactivación.",
            estado_edge.estado_monitoreo,
        )
        cliente.enviar_heartbeat(None)

    ventana: deque[int] = deque(maxlen=config.ventana_mediana)
    ahora_inicio = time.monotonic()
    proximo_heartbeat = ahora_inicio + config.heartbeat_intervalo_seg
    proximo_sync_config = ahora_inicio + config.roi_sync_intervalo_seg
    ultimo_seq = 0

    logger.info("Módulo ia-engine iniciado.")

    try:
        while not detenido.is_set():
            ahora = time.monotonic()

            if ahora >= proximo_sync_config:
                anterior = estado_edge
                estado_edge, cambio_roi, cambio_estado = _sincronizar_configuracion(
                    cliente,
                    anterior,
                )
                if cambio_roi:
                    ventana.clear()

                if cambio_estado:
                    if not estado_edge.deteccion_activa and anterior.deteccion_activa:
                        ventana.clear()
                        capturador.detener()
                        logger.info(
                            "Monitoreo en reposo (%s) — captura RTSP e inferencia YOLO pausadas.",
                            estado_edge.estado_monitoreo,
                        )
                        cliente.enviar_heartbeat(None)
                        proximo_heartbeat = time.monotonic() + config.heartbeat_intervalo_seg
                    elif estado_edge.deteccion_activa and not anterior.deteccion_activa:
                        ventana.clear()
                        ultimo_seq = 0
                        capturador.iniciar()
                        logger.info(
                            "Monitoreo reactivado (%s) — reanudando captura RTSP e inferencia YOLO.",
                            estado_edge.estado_monitoreo,
                        )
                    elif not estado_edge.deteccion_activa:
                        logger.info(
                            "Motivo de reposo actualizado → %s.",
                            estado_edge.estado_monitoreo,
                        )

                proximo_sync_config = time.monotonic() + config.roi_sync_intervalo_seg

            # ── Modo reposo (fuera de horario o pausado manualmente) ──────────
            if not estado_edge.deteccion_activa:
                ahora_hb = time.monotonic()
                if ahora_hb >= proximo_heartbeat:
                    if cliente.enviar_heartbeat(None):
                        logger.info(
                            "[%s] Heartbeat de presencia enviado (en reposo: %s)",
                            nombre_stream,
                            estado_edge.estado_monitoreo,
                        )
                    proximo_heartbeat = time.monotonic() + config.heartbeat_intervalo_seg

                espera_reposo = min(
                    max(0.05, proximo_sync_config - time.monotonic()),
                    max(0.05, proximo_heartbeat - time.monotonic()),
                )
                detenido.wait(espera_reposo)
                continue

            # ── Modo activo: captura frame e inferencia YOLO ──────────────────
            roi_actual = estado_edge.roi
            capturado = capturador.obtener_ultimo_frame(ultimo_seq=ultimo_seq, timeout=0.5)
            if capturado is not None:
                ultimo_seq, frame = capturado
                inicio_inf = time.monotonic()

                try:
                    if roi_actual is None:
                        imagen = frame
                        offset = (0, 0)
                    elif config.roi_modo == "recorte":
                        imagen, (x1, y1, _, _) = recortar_frame(
                            frame,
                            roi_actual,
                            margen=config.roi_margen_recorte,
                        )
                        offset = (x1, y1)
                    else:
                        imagen = frame
                        offset = (0, 0)

                    resultados = modelo.predict(
                        source=imagen,
                        imgsz=config.imgsz,
                        conf=config.confianza_minima,
                        iou=config.iou_nms,
                        device="cpu",
                        verbose=False,
                    )

                    boxes = resultados[0].boxes if resultados else None
                    if boxes is None or len(boxes) == 0:
                        conteo_frame = 0
                    else:
                        indices = filtrar_contencion(
                            boxes.xyxy.tolist(),
                            boxes.conf.tolist(),
                            umbral_ios=config.ios_contencion,
                        )
                        if roi_actual is None:
                            conteo_frame = len(indices)
                        else:
                            alto_orig, ancho_orig = frame.shape[:2]
                            xywh_todas = boxes.xywh.tolist()
                            xywh_filtradas = [xywh_todas[i] for i in indices]
                            conteo_frame = contar_en_roi(
                                xywh_filtradas,
                                ancho_orig,
                                alto_orig,
                                roi_actual,
                                offset=offset,
                            )

                    ventana.append(conteo_frame)
                except Exception as e:
                    logger.warning("[%s] Error procesando frame: %s", nombre_stream, e)

                duracion_inf = time.monotonic() - inicio_inf
                restante = config.intervalo_inferencia_seg - duracion_inf
                if restante > 0:
                    espera_max = min(
                        restante,
                        max(0.0, proximo_heartbeat - time.monotonic()),
                        max(0.0, proximo_sync_config - time.monotonic()),
                    )
                    if espera_max > 0:
                        detenido.wait(espera_max)

            ahora_hb = time.monotonic()
            if ahora_hb >= proximo_heartbeat:
                if len(ventana) > 0:
                    mediana = int(round(statistics.median(ventana)))
                    if cliente.enviar_heartbeat(mediana):
                        logger.info(
                            "[%s] Heartbeat enviado — %d ovejas detectadas (roi=%s, muestras=%s)",
                            nombre_stream,
                            mediana,
                            _describir_roi(roi_actual),
                            list(ventana),
                        )
                proximo_heartbeat = time.monotonic() + config.heartbeat_intervalo_seg
    finally:
        capturador.detener()
        cliente.enviar_desconexion()
        logger.info("Módulo ia-engine detenido.")


if __name__ == "__main__":
    main()
