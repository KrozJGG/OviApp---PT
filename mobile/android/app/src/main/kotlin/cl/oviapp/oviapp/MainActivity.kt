package cl.oviapp.oviapp

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CANAL_ARCHIVOS = "cl.oviapp.oviapp/archivos"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CANAL_ARCHIVOS)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "abrirArchivo" -> {
                        val ruta = call.argument<String>("ruta")
                        val tipoMime = call.argument<String>("tipoMime")
                        if (ruta.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        result.success(abrirArchivoLocal(ruta, tipoMime))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun abrirArchivoLocal(ruta: String, tipoMime: String?): Boolean {
        val archivo = File(ruta)
        if (!archivo.exists()) return false

        val uri = try {
            FileProvider.getUriForFile(this, "$packageName.oviapp.fileprovider", archivo)
        } catch (_: IllegalArgumentException) {
            return false
        }

        val mimeLimpio = tipoMime?.substringBefore(';')?.trim()?.ifEmpty { null }
        val candidatos = buildList {
            if (mimeLimpio != null) add(mimeLimpio)
            if (mimeLimpio == "text/csv") add("text/plain")
            add("*/*")
        }.distinct()

        for (mime in candidatos) {
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, mime)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                clipData = ClipData.newUri(contentResolver, archivo.name, uri)
            }
            val chooser = Intent.createChooser(intent, "Abrir reporte con").apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            try {
                startActivity(chooser)
                return true
            } catch (_: ActivityNotFoundException) {
                // Probar con el siguiente tipo MIME candidato.
            }
        }
        return false
    }
}
