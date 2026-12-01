/// Guardado/descarga multiplataforma de reportes exportados (PDF y CSV).
library;

export 'resultado_descarga.dart';
export 'descargador_archivo_nativo.dart'
    if (dart.library.js_interop) 'descargador_archivo_web.dart';
