/// Resultado de guardar un reporte exportado (PDF o CSV).
class ResultadoDescarga {
  const ResultadoDescarga({
    required this.mensaje,
    this.rutaArchivo,
    this.tipoMime,
    this.abiertoAutomaticamente = false,
  });

  final String mensaje;
  final String? rutaArchivo;
  final String? tipoMime;
  final bool abiertoAutomaticamente;

  bool get puedeAbrirse => rutaArchivo != null && rutaArchivo!.isNotEmpty;
}
