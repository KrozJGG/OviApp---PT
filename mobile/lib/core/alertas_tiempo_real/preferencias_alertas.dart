import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'notificaciones_locales.dart';

/// Persiste localmente el modo emergencia de pausa de alertas por dispositivo.
///
/// No descarta ni resuelve las alertas en el servidor: solo silencia avisos
/// visuales, notificaciones y alarma sonora en este teléfono.
class AlmacenPreferenciasAlertas {
  AlmacenPreferenciasAlertas({FlutterSecureStorage? almacen})
      : _almacen = almacen ?? const FlutterSecureStorage();

  final FlutterSecureStorage _almacen;
  static const _clavePausadas = 'oviapp.alertas.pausadas';

  Future<bool> leerPausadas() async {
    try {
      final valor = await _almacen.read(key: _clavePausadas);
      return valor == 'true';
    } catch (_) {
      return false;
    }
  }

  Future<void> guardarPausadas(bool pausadas) async {
    try {
      await _almacen.write(key: _clavePausadas, value: pausadas ? 'true' : 'false');
    } catch (_) {
      // Sin almacenamiento seguro persistente, la preferencia vive en memoria.
    }
  }
}

final almacenPreferenciasAlertasProvider = Provider<AlmacenPreferenciasAlertas>(
  (_) => AlmacenPreferenciasAlertas(),
);

class AlertasPausadasNotifier extends StateNotifier<bool> {
  AlertasPausadasNotifier(
    this._almacen, {
    void Function(bool pausadas)? alCambiarPausa,
  })  : _alCambiarPausa = alCambiarPausa,
        super(false) {
    _cargar();
  }

  final AlmacenPreferenciasAlertas _almacen;
  final void Function(bool pausadas)? _alCambiarPausa;
  bool _cargadoDesdeAlmacen = false;

  Future<void> _cargar() async {
    final guardadas = await _almacen.leerPausadas();
    if (!mounted || _cargadoDesdeAlmacen) return;
    _cargadoDesdeAlmacen = true;
    state = guardadas;
  }

  Future<void> establecer(bool pausadas) async {
    _cargadoDesdeAlmacen = true;
    state = pausadas;
    await _almacen.guardarPausadas(pausadas);
    _alCambiarPausa?.call(pausadas);
  }

  Future<void> alternar() => establecer(!state);
}

final StateNotifierProvider<AlertasPausadasNotifier, bool> alertasPausadasProvider =
    StateNotifierProvider<AlertasPausadasNotifier, bool>((ref) {
  return AlertasPausadasNotifier(
    ref.watch(almacenPreferenciasAlertasProvider),
    alCambiarPausa: (pausadas) {
      if (pausadas) {
        ref.read(notificacionesLocalesProvider).cancelarTodas();
      }
    },
  );
});
