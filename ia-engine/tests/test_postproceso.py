import unittest

from ia_engine.postproceso import filtrar_contencion


class TestPostprocesoContencion(unittest.TestCase):
    def test_vacio_y_elemento_unico(self) -> None:
        self.assertEqual(filtrar_contencion([], []), [])
        self.assertEqual(filtrar_contencion([[10.0, 10.0, 50.0, 50.0]], [0.8]), [0])

    def test_suprime_caja_anidada_en_oveja_grande(self) -> None:
        # Caja 0: oveja completa (200x150 = 30000 px²), conf 0.88
        # Caja 1: sub-caja sobre patas traseras contenida 100% dentro de caja 0 (60x140 = 8400 px²), conf 0.39
        # IoU = 8400 / 30000 = 0.28 (< 0.45), pero IoS = 8400 / 8400 = 1.00 (>= 0.65)
        boxes = [
            [500.0, 400.0, 700.0, 550.0],
            [505.0, 405.0, 565.0, 545.0],
        ]
        confs = [0.88, 0.39]
        self.assertEqual(filtrar_contencion(boxes, confs, umbral_ios=0.65), [0])

    def test_conserva_ovejas_adyacentes_parcialmente_solapadas(self) -> None:
        # Dos ovejas de tamaño similar (50x30 = 1500 px²) solapadas 20 px en horizontal:
        # intersección = 20x30 = 600 px² -> IoS = 600 / 1500 = 0.40 (< 0.65)
        boxes = [
            [200.0, 260.0, 250.0, 290.0],
            [230.0, 260.0, 280.0, 290.0],
        ]
        confs = [0.78, 0.55]
        self.assertEqual(filtrar_contencion(boxes, confs, umbral_ios=0.65), [0, 1])

    def test_ordena_por_confianza_descendente(self) -> None:
        # Caja 1 tiene mayor confianza que caja 0 y la contiene completamente
        boxes = [
            [505.0, 405.0, 565.0, 545.0],
            [500.0, 400.0, 700.0, 550.0],
            [100.0, 250.0, 140.0, 280.0],
        ]
        confs = [0.35, 0.90, 0.72]
        self.assertEqual(filtrar_contencion(boxes, confs, umbral_ios=0.65), [1, 2])

    def test_umbral_uno_desactiva_filtro(self) -> None:
        boxes = [
            [500.0, 400.0, 700.0, 550.0],
            [505.0, 405.0, 565.0, 545.0],
        ]
        confs = [0.88, 0.39]
        self.assertEqual(filtrar_contencion(boxes, confs, umbral_ios=1.0), [0, 1])

    def test_caja_degenerada_no_falla(self) -> None:
        boxes = [
            [10.0, 10.0, 10.0, 10.0],
            [10.0, 10.0, 50.0, 50.0],
        ]
        confs = [0.40, 0.85]
        self.assertEqual(filtrar_contencion(boxes, confs, umbral_ios=0.65), [1, 0])


if __name__ == "__main__":
    unittest.main()
