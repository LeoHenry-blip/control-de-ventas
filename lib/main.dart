import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app.dart';
import 'avisos.dart';
import 'estilos.dart';
import 'fotos.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Equipos con poca RAM (4 GB o menos): se limita la caché de imágenes decodificadas.
  // Por defecto Flutter guarda hasta 1000 imágenes / 100 MB; aquí 60 imágenes / 32 MB.
  PaintingBinding.instance.imageCache
    ..maximumSize = 60
    ..maximumSizeBytes = 32 << 20;
  // Fuentes incluidas en la app (google_fonts/): nunca se descarga nada de internet ni pesa más.
  GoogleFonts.config.allowRuntimeFetching = false;
  await Fotos.iniciar(); // carpeta de fotos lista antes de pintar las tarjetas
  await Tema.cargar(); // tema claro/oscuro guardado, para no parpadear al abrir
  await Tema.cargarEscala(); // tamaño de letra guardado para este celular
  // Firebase se inicializa ANTES de pintar la app: la pantalla de login necesita saber de entrada
  // si ya hay una sesión guardada. Si no hay internet la primera vez, sigue sin Firebase y la app
  // queda sin inicio de sesión (Shell lo detecta y no bloquea el uso local más abajo).
  try {
    await Firebase.initializeApp();
  } catch (e) {
    debugPrint('No se pudo iniciar Firebase: $e');
  }
  runApp(const LicoreriaApp());
  Avisos.iniciar();
}
