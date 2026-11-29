import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'notificaciones_locales.dart';
import 'preferencias_alertas.dart';

/// Estado inmutable de la alarma crítica por posible desaparición (> 1 min).
class AlarmaDesaparicionActiva {
  const AlarmaDesaparicionActiva({
    required this.alertaId,
    required this.idDispositivo,
    required this.nombreDispositivo,
    required this.conteoDetectado,
    required this.conteoEsperado,
    required this.descripcion,
    required this.fechaDeteccion,
  });

  final String alertaId;
  final String idDispositivo;
  final String nombreDispositivo;
  final int conteoDetectado;
  final int conteoEsperado;
  final String descripcion;
  final DateTime fechaDeteccion;

  int get faltantes =>
      (conteoEsperado - conteoDetectado) > 0 ? (conteoEsperado - conteoDetectado) : 0;
}

/// Abstracción para reproducir la alarma sonora y vibración, mockeable en tests.
abstract class ReproductorAlarma {
  Future<void> iniciar();
  Future<void> detener();
  void cerrar();
}

class ReproductorAlarmaAudio implements ReproductorAlarma {
  AudioPlayer? _player;
  Timer? _timerVibracion;
  bool _activo = false;

  @override
  Future<void> iniciar() async {
    if (_activo) return;
    _activo = true;

    _timerVibracion?.cancel();
    if (!kIsWeb) {
      unawaited(HapticFeedback.heavyImpact());
      _timerVibracion = Timer.periodic(
        const Duration(milliseconds: 1200),
        (_) => HapticFeedback.heavyImpact(),
      );
    }

    try {
      final player = _player ??= AudioPlayer();
      if (!kIsWeb) {
        await player.setAudioContext(
          AudioContext(
            android: const AudioContextAndroid(
              usageType: AndroidUsageType.alarm,
              contentType: AndroidContentType.sonification,
              audioFocus: AndroidAudioFocus.gainTransientMayDuck,
            ),
            iOS: AudioContextIOS(
              category: AVAudioSessionCategory.playback,
            ),
          ),
        );
      }
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(1.0);
      await player.play(AssetSource('audio/alarma_desaparicion.wav'));
    } catch (_) {
      // En navegadores sin interacción previa o dispositivos sin salida de audio,
      // el modal bloqueante sigue visible sin interrumpir la app.
    }
  }

  @override
  Future<void> detener() async {
    _activo = false;
    _timerVibracion?.cancel();
    _timerVibracion = null;
    try {
      await _player?.stop();
    } catch (_) {}
  }

  @override
  void cerrar() {
    _activo = false;
    _timerVibracion?.cancel();
    _timerVibracion = null;
    try {
      _player?.dispose();
    } catch (_) {}
    _player = null;
  }
}

final reproductorAlarmaProvider = Provider<ReproductorAlarma>((ref) {
  final reproductor = ReproductorAlarmaAudio();
  ref.onDispose(reproductor.cerrar);
  return reproductor;
});

class AlarmaDesaparicionNotifier extends StateNotifier<AlarmaDesaparicionActiva?> {
  AlarmaDesaparicionNotifier({
    required ReproductorAlarma reproductor,
    required bool Function() estaPausada,
    Future<void> Function(String alertaId)? alCancelarNotificacion,
  })  : _reproductor = reproductor,
        _estaPausada = estaPausada,
        _alCancelarNotificacion = alCancelarNotificacion,
        super(null);

  final ReproductorAlarma _reproductor;
  final bool Function() _estaPausada;
  final Future<void> Function(String alertaId)? _alCancelarNotificacion;

  Future<void> activar(AlarmaDesaparicionActiva alarma) async {
    if (_estaPausada()) return;
    state = alarma;
    await _reproductor.iniciar();
  }

  Future<void> detener({String? soloSiAlertaId}) async {
    final actual = state;
    if (actual == null) return;
    if (soloSiAlertaId != null && actual.alertaId != soloSiAlertaId) return;

    state = null;
    await _reproductor.detener();
    await _alCancelarNotificacion?.call(actual.alertaId);
  }
}

final StateNotifierProvider<AlarmaDesaparicionNotifier, AlarmaDesaparicionActiva?>
    alarmaDesaparicionProvider = StateNotifierProvider<
        AlarmaDesaparicionNotifier, AlarmaDesaparicionActiva?>((ref) {
  return AlarmaDesaparicionNotifier(
    reproductor: ref.watch(reproductorAlarmaProvider),
    estaPausada: () => ref.read(alertasPausadasProvider),
    alCancelarNotificacion: (id) =>
        ref.read(notificacionesLocalesProvider).cancelarAlarmaDesaparicion(id),
  );
});
