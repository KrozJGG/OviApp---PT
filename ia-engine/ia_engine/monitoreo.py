"""
Parseo de la configuracion operativa entregada por GET /api/v1/edge/configuracion.

Separa la logica de interpretacion del payload (ROI + estado de monitoreo) para
mantenerla facil de probar sin depender de OpenCV ni Ultralytics.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from .roi import RegionInteres, parsear_roi

_ESTADOS_VALIDOS = {"ACTIVO", "PAUSADO_MANUAL", "FUERA_DE_HORARIO"}


@dataclass(frozen=True)
class EstadoConfigEdge:
    """Instantanea de configuracion activa para el ciclo de inferencia."""

    roi: RegionInteres | None = None
    deteccion_activa: bool = True
    estado_monitoreo: str = "ACTIVO"


def parsear_configuracion_edge(data: dict[str, Any] | None) -> EstadoConfigEdge:
    """
    Interpreta el payload de `/api/v1/edge/configuracion`.

    Si los campos nuevos no estan presentes (retrocompatibilidad), asume
    `deteccion_activa=True` y `estado_monitoreo="ACTIVO"`.
    """
    if not isinstance(data, dict):
        return EstadoConfigEdge()

    roi = parsear_roi(data)

    raw_activa = data.get("deteccionActiva")
    deteccion_activa = raw_activa if isinstance(raw_activa, bool) else True

    raw_estado = data.get("estadoMonitoreo")
    if isinstance(raw_estado, str) and raw_estado in _ESTADOS_VALIDOS:
        estado_monitoreo = raw_estado
    else:
        estado_monitoreo = "ACTIVO" if deteccion_activa else "PAUSADO_MANUAL"

    return EstadoConfigEdge(
        roi=roi,
        deteccion_activa=deteccion_activa,
        estado_monitoreo=estado_monitoreo,
    )
