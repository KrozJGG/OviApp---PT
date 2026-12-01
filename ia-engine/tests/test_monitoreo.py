import unittest

from ia_engine.monitoreo import EstadoConfigEdge, parsear_configuracion_edge


class TestMonitoreoEdge(unittest.TestCase):
    def test_parsear_payload_nulo_o_retrocompatible_asume_activo(self) -> None:
        self.assertEqual(parsear_configuracion_edge(None), EstadoConfigEdge())
        self.assertEqual(
            parsear_configuracion_edge({"regionInteres": None, "regionInteresUpdatedAt": None}),
            EstadoConfigEdge(roi=None, deteccion_activa=True, estado_monitoreo="ACTIVO"),
        )

    def test_parsear_fuera_de_horario_y_pausado_manual(self) -> None:
        fuera = parsear_configuracion_edge(
            {
                "regionInteres": None,
                "deteccionActiva": False,
                "estadoMonitoreo": "FUERA_DE_HORARIO",
            }
        )
        self.assertFalse(fuera.deteccion_activa)
        self.assertEqual(fuera.estado_monitoreo, "FUERA_DE_HORARIO")

        pausado = parsear_configuracion_edge(
            {
                "regionInteres": None,
                "deteccionActiva": False,
                "estadoMonitoreo": "PAUSADO_MANUAL",
            }
        )
        self.assertFalse(pausado.deteccion_activa)
        self.assertEqual(pausado.estado_monitoreo, "PAUSADO_MANUAL")

    def test_parsear_con_roi_y_estado_activo(self) -> None:
        cfg = parsear_configuracion_edge(
            {
                "regionInteres": {
                    "tipo": "RECTANGULO",
                    "puntos": [
                        {"x": 0.1, "y": 0.1},
                        {"x": 0.9, "y": 0.1},
                        {"x": 0.9, "y": 0.9},
                        {"x": 0.1, "y": 0.9},
                    ],
                },
                "regionInteresUpdatedAt": "2026-12-01T15:00:00Z",
                "deteccionActiva": True,
                "estadoMonitoreo": "ACTIVO",
            }
        )
        self.assertTrue(cfg.deteccion_activa)
        self.assertEqual(cfg.estado_monitoreo, "ACTIVO")
        self.assertIsNotNone(cfg.roi)

    def test_estado_desconocido_hace_fallback_segun_deteccion_activa(self) -> None:
        cfg = parsear_configuracion_edge(
            {
                "deteccionActiva": False,
                "estadoMonitoreo": "VALOR_INEXISTENTE",
            }
        )
        self.assertFalse(cfg.deteccion_activa)
        self.assertEqual(cfg.estado_monitoreo, "PAUSADO_MANUAL")


if __name__ == "__main__":
    unittest.main()
