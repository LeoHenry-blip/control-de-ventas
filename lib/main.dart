import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app.dart';
import 'avisos.dart';
import 'estilos.dart';
import 'fotos.dart';
import 'sync.dart';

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
  runApp(const LicoreriaApp());
  // Después de pintar la app: Firebase (sin esperar a internet), permiso de notificaciones y revisión
  // de stock / días sin ventas.
  _iniciarFirebase();
  Avisos.iniciar();
}

/// Conecta con Firebase (usa android/app/google-services.json) y entra como usuario anónimo.
/// La primera vez necesita internet; después la sesión queda guardada en el celular.
/// Si falla (por ejemplo sin internet la primera vez) la app sigue funcionando con su base local.
/// Se llama después de `runApp` y sin `await`: la primera pantalla no espera la conexión.
Future<void> _iniciarFirebase() async {
  try {
    await Firebase.initializeApp();
    final auth = FirebaseAuth.instance;
    if (auth.currentUser == null) await auth.signInAnonymously();
    debugPrint('Firebase listo (usuario ${auth.currentUser?.uid})');
    // Sincronización entre dispositivos (no bloquea la app; sigue funcionando offline).
    await Sync.iniciar();
  } catch (e) {
    debugPrint('No se pudo iniciar Firebase: $e');
  }
}
