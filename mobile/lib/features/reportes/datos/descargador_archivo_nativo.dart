import 'dart:io';

import 'package:flutter/services.dart';

import 'resultado_descarga.dart';

const MethodChannel _canalArchivos = MethodChannel('cl.oviapp.oviapp/archivos');

/// Guarda el archivo exportado en el almacenamiento local del dispositivo
/// (carpeta Descargas en Android si es escribible, o carpeta temporal del sistema),
/// intenta abrirlo con el selector de aplicaciones del sistema en Android
/// y retorna el resultado con su ubicación.
Future<ResultadoDescarga> guardarArchivoExportado({
  required Uint8List bytes,
  required String nombreArchivo,
  required String tipoMime,
}) async {
  File? archivoGuardado;
  String mensaje = '';

  if (Platform.isAndroid) {
    final descargas = Directory('/storage/emulated/0/Download');
    try {
      if (await descargas.exists()) {
        final destinoDescargas = File('${descargas.path}/$nombreArchivo');
        await destinoDescargas.writeAsBytes(bytes, flush: true);
        archivoGuardado = destinoDescargas;
        mensaje = 'Guardado en Descargas/$nombreArchivo';
      }
    } catch (_) {
      // Sin permiso de almacenamiento externo: usamos el directorio temporal.
    }
  }

  if (archivoGuardado == null) {
    final destino = Directory.systemTemp;
    final archivoTemp =
        File('${destino.path}${Platform.pathSeparator}$nombreArchivo');
    await archivoTemp.writeAsBytes(bytes, flush: true);
    archivoGuardado = archivoTemp;
    mensaje = 'Reporte guardado en ${archivoTemp.path}';
  }

  final abierto = Platform.isAndroid
      ? await abrirArchivoExportado(
          rutaArchivo: archivoGuardado.path,
          tipoMime: tipoMime,
        )
      : false;

  return ResultadoDescarga(
    mensaje: mensaje,
    rutaArchivo: archivoGuardado.path,
    tipoMime: tipoMime,
    abiertoAutomaticamente: abierto,
  );
}

/// Abre un archivo local previamente guardado usando el selector nativo de Android.
Future<bool> abrirArchivoExportado({
  required String rutaArchivo,
  required String tipoMime,
}) async {
  try {
    final resultado = await _canalArchivos.invokeMethod<bool>(
      'abrirArchivo',
      <String, String>{
        'ruta': rutaArchivo,
        'tipoMime': tipoMime,
      },
    );
    return resultado ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}
