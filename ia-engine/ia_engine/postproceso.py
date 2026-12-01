"""
Post-procesamiento de detecciones YOLO.

Aplica supresión por contención basada en IoS (Intersection over Smaller area):
    IoS(A, B) = área(A ∩ B) / min(área(A), área(B))

Motivación:
    En planos con ovejas grandes en primer plano, YOLO+NMS estándar (IoU) puede
    dejar pasar una caja secundaria pequeña contenida casi por completo dentro
    de la caja de la oveja completa (por ejemplo, las patas traseras), porque la
    IoU resulta baja (~0.30-0.40) aunque la contención sea muy alta (>0.85).
    Filtrar por IoS elimina esas cajas anidadas sin suprimir dos ovejas
    adyacentes parcialmente solapadas.
"""

from __future__ import annotations

from typing import Sequence


def _area_xyxy(box: Sequence[float]) -> float:
    ancho = max(0.0, float(box[2]) - float(box[0]))
    alto = max(0.0, float(box[3]) - float(box[1]))
    return ancho * alto


def filtrar_contencion(
    boxes_xyxy: Sequence[Sequence[float]],
    confianzas: Sequence[float],
    umbral_ios: float = 0.65,
) -> list[int]:
    """
    Filtra cajas duplicadas contenidas dentro de otra detección de mayor confianza.

    Args:
        boxes_xyxy: Lista de cajas en formato `[x1, y1, x2, y2]`.
        confianzas: Confianza asociada a cada caja (mismo largo que `boxes_xyxy`).
        umbral_ios: Umbral de contención en `(0, 1]`. Si es `>= 1.0`, el filtro
            queda desactivado y se conservan todas las detecciones.

    Returns:
        Índices de las cajas conservadas, ordenados de mayor a menor confianza.
    """
    n = len(boxes_xyxy)
    if n == 0:
        return []

    orden = sorted(range(n), key=lambda i: float(confianzas[i]), reverse=True)
    if umbral_ios >= 1.0 or n == 1:
        return orden

    areas = [_area_xyxy(b) for b in boxes_xyxy]
    conservados: list[int] = []

    for idx in orden:
        box_a = boxes_xyxy[idx]
        area_a = areas[idx]
        suprimida = False

        for prev_idx in conservados:
            box_b = boxes_xyxy[prev_idx]
            area_b = areas[prev_idx]
            min_area = min(area_a, area_b)
            if min_area <= 0.0:
                continue

            xx1 = max(float(box_a[0]), float(box_b[0]))
            yy1 = max(float(box_a[1]), float(box_b[1]))
            xx2 = min(float(box_a[2]), float(box_b[2]))
            yy2 = min(float(box_a[3]), float(box_b[3]))

            inter = max(0.0, xx2 - xx1) * max(0.0, yy2 - yy1)
            if inter / min_area >= umbral_ios:
                suprimida = True
                break

        if not suprimida:
            conservados.append(idx)

    return conservados
