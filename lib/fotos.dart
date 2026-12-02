import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as pth;
import 'package:path_provider/path_provider.dart';
import 'db.dart';
import 'estilos.dart';

/// Fotos de productos: se guardan como archivos en la carpeta de la app
/// y en la base de datos solo se guarda el nombre del archivo (columna `imagen`).
class Fotos {
  static Directory? _dir;
  static final _picker = ImagePicker();

  /// Sube cada vez que llega una foto de otro dispositivo. Las miniaturas lo usan como parte de su llave:
  /// una tarjeta que ya mostraba el ícono (porque el producto llegó antes que su foto) vuelve a cargar
  /// el archivo; sin esto Flutter reutiliza el resultado fallido y la foto no aparecía hasta reiniciar.
  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  static bool get hayCamara =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> iniciar() async {
    if (kIsWeb) return;
    try {
      final base = await getApplicationDocumentsDirectory();
      final d = Directory(pth.join(base.path, 'fotos'));
      if (!await d.exists()) await d.create(recursive: true);
      _dir = d;
    } catch (e) {
      debugPrint('No se pudo preparar la carpeta de fotos: $e');
    }
    await _limpiarRutasViejas();
    await recuperarVinculos();
  }

  /// Los productos que vinieron de seed.sql traen rutas viejas ('productos/prod_....png') que no existen
  /// en la carpeta de fotos. Mientras sigan ahí, cada tarjeta intenta leer un archivo que no está en cada
  /// reconstrucción (los errores de imagen no se guardan en caché). Aquí se vacían, pero solo las rutas
  /// cuyo archivo realmente no existe; nunca se borra ningún archivo. Con la base ya limpia es una consulta
  /// que no devuelve filas.
  static Future<void> _limpiarRutasViejas() async {
    final d = _dir;
    if (d == null) return;
    try {
      final db = await Db.get();
      final filas = await db.query('productos',
          columns: ['id', 'imagen'], where: "imagen LIKE 'productos/%'");
      if (filas.isEmpty) return;
      final lote = db.batch();
      var n = 0;
      for (final f in filas) {
        final nombre = (f['imagen'] as String?) ?? '';
        if (nombre.isEmpty || await File(pth.join(d.path, nombre)).exists()) continue;
        lote.update('productos', {'imagen': '', 'updated_at': Db.ahoraMs()}, where: 'id = ?', whereArgs: [f['id']]);
        n++;
      }
      if (n > 0) await lote.commit(noResult: true);
      debugPrint('Fotos: $n rutas de imagen inexistentes vaciadas');
    } catch (e) {
      debugPrint('No se pudieron limpiar las rutas de fotos: $e');
    }
  }

  /// Archivo de la foto, o null si el producto no tiene.
  static File? archivo(String? nombre) {
    if (kIsWeb || _dir == null || nombre == null || nombre.isEmpty) return null;
    return File(pth.join(_dir!.path, nombre));
  }

  /// Nombre de archivo seguro (sin rutas): solo letras, números, '_', '-' y '.'.
  static bool nombreValido(String n) => RegExp(r'^[A-Za-z0-9_\-]+\.[A-Za-z0-9]{2,5}$').hasMatch(n);

  /// true si la foto ya está en este dispositivo.
  static Future<bool> existe(String nombre) async {
    final f = archivo(nombre);
    return f != null && await f.exists();
  }

  /// Bytes de la foto local, o null si no existe.
  static Future<Uint8List?> leerBytes(String nombre) async {
    final f = archivo(nombre);
    if (f == null || !await f.exists()) return null;
    return f.readAsBytes();
  }

  /// Guarda en la carpeta de fotos una imagen que llegó de otro dispositivo (sincronización).
  static Future<void> guardarRemota(String nombre, Uint8List bytes) async {
    final d = _dir;
    if (d == null || !nombreValido(nombre)) return;
    await File(pth.join(d.path, nombre)).writeAsBytes(bytes, flush: true);
  }

  /// Recupera fotos que quedaron en la carpeta pero perdieron su vínculo con el producto (nombre vaciado
  /// por una sincronización anterior). Archivos `p<id>_<ms>.jpg`: se asigna el más reciente al producto
  /// con ese id si no tiene foto y nadie más usa ese archivo. Solo se ejecuta una vez.
  static Future<void> recuperarVinculos() async {
    final d = _dir;
    if (d == null) return;
    try {
      if (await Db.getConfig('fotos_recuperadas') == '1') return;
      final db = await Db.get();
      final usadas = {
        for (final f in await db.query('productos', columns: ['imagen']))
          if (((f['imagen'] as String?) ?? '').isNotEmpty) f['imagen'] as String,
      };
      final mejor = <int, String>{}; // id producto -> archivo más reciente
      final re = RegExp(r'^p(\d+)_(\d+)\.jpg$');
      final ts = <int, int>{};
      await for (final e in d.list()) {
        if (e is! File) continue;
        final nombre = pth.basename(e.path);
        final m = re.firstMatch(nombre);
        if (m == null || usadas.contains(nombre)) continue;
        final id = int.parse(m.group(1)!);
        final t = int.parse(m.group(2)!);
        if (t > (ts[id] ?? 0)) {
          ts[id] = t;
          mejor[id] = nombre;
        }
      }
      for (final en in mejor.entries) {
        final fila = await db.query('productos', columns: ['imagen'], where: 'id = ?', whereArgs: [en.key]);
        if (fila.isEmpty || ((fila.first['imagen'] as String?) ?? '').isNotEmpty) continue;
        await db.update('productos', {'imagen': en.value, 'updated_at': Db.ahoraMs()},
            where: 'id = ?', whereArgs: [en.key]);
      }
      await Db.setConfig('fotos_recuperadas', '1');
    } catch (e) {
      debugPrint('No se pudieron recuperar los vínculos de fotos: $e');
    }
  }

  /// Toma/elige una foto, la reduce (máx. 640 px, calidad 75) y la asigna al producto.
  /// Devuelve false si el usuario canceló.
  static Future<bool> cambiar(int idProducto, ImageSource origen, String? anterior) async {
    final x = await elegir(origen);
    if (x == null) return false;
    await guardarDesde(idProducto, x.path, anterior);
    return true;
  }

  /// Abre la cámara o la galería y devuelve la foto ya reducida (máx. 640 px, calidad 75), sin guardarla.
  static Future<XFile?> elegir(ImageSource origen) =>
      _picker.pickImage(source: origen, maxWidth: 640, maxHeight: 640, imageQuality: 75);

  /// Copia una foto ya elegida a la carpeta de la app y la asigna al producto.
  static Future<void> guardarDesde(int idProducto, String ruta, String? anterior) async {
    if (_dir == null) throw Exception('La carpeta de fotos no está disponible');
    final nombre = 'p${idProducto}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(ruta).copy(pth.join(_dir!.path, nombre));
    await Db.guardarImagen(idProducto, nombre);
    await borrar(anterior);
  }

  static Future<void> quitar(int idProducto, String? anterior) async {
    await Db.guardarImagen(idProducto, '');
    await borrar(anterior);
  }

  /// Borra el archivo de una foto (si existe).
  static Future<void> borrar(String? nombre) async {
    try {
      final f = archivo(nombre);
      if (f != null && await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// Borra todas las fotos guardadas (se usa al restablecer los datos).
  static Future<void> borrarTodas() async {
    final d = _dir;
    if (d == null) return;
    try {
      await for (final e in d.list()) {
        if (e is File) await e.delete();
      }
    } catch (_) {}
  }
}

/// QR de cobro: una sola imagen que se sube desde Ajustes. Se copia a la carpeta de documentos de la app
/// y el nombre del archivo se guarda en `config` (clave 'qr_cobro'; vacío = sin QR).
class QrCobro {
  static const _clave = 'qr_cobro';

  /// Archivo del QR subido, o null si no hay (o el archivo ya no existe).
  static Future<File?> archivo() async {
    if (kIsWeb) return null;
    final nombre = await Db.getConfig(_clave);
    if (nombre == null || nombre.isEmpty) return null;
    final f = File(pth.join((await getApplicationDocumentsDirectory()).path, nombre));
    return await f.exists() ? f : null;
  }

  /// Abre la galería y guarda la imagen elegida como QR de cobro (sin reducirla, para que se siga
  /// pudiendo escanear). Borra el QR anterior. Devuelve false si el usuario canceló.
  static Future<bool> subir() async {
    final x = await Fotos._picker.pickImage(source: ImageSource.gallery);
    if (x == null) return false;
    final base = (await getApplicationDocumentsDirectory()).path;
    final ext = pth.extension(x.path);
    final nombre = 'qr_cobro_${DateTime.now().millisecondsSinceEpoch}${ext.isEmpty ? '.jpg' : ext}';
    final anterior = await Db.getConfig(_clave);
    await File(x.path).copy(pth.join(base, nombre));
    await Db.setConfig(_clave, nombre);
    await _borrar(anterior, base);
    return true;
  }

  static Future<void> quitar() async {
    final anterior = await Db.getConfig(_clave);
    await Db.setConfig(_clave, '');
    await _borrar(anterior, (await getApplicationDocumentsDirectory()).path);
  }

  static Future<void> _borrar(String? nombre, String base) async {
    if (nombre == null || nombre.isEmpty) return;
    try {
      final f = File(pth.join(base, nombre));
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

/// Miniatura cuadrada del producto; si no hay foto muestra un ícono (de licor por defecto,
/// o el de la tienda si se indica en [icono]).
class FotoProducto extends StatelessWidget {
  final String? imagen;
  final double size;
  final IconData icono;
  final BoxFit fit;
  const FotoProducto({
    super.key,
    required this.imagen,
    this.size = 64,
    this.icono = Icons.liquor_outlined,
    this.fit = BoxFit.cover,
  });

  @override
  Widget build(BuildContext context) {
    final icon = Icon(icono, color: C.outline, size: size * .44);
    final f = Fotos.archivo(imagen);
    // Se decodifica al tamaño real en pantalla (píxeles físicos, con tope de 2x): una foto de 640 px
    // decodificada a ~320 px usa 4 veces menos memoria que a tamaño completo.
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0);
    final decodificar = (size * dpr).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: size,
        height: size,
        color: C.container,
        alignment: Alignment.center,
        child: f == null
            ? icon
            : Image.file(
                f,
                key: ValueKey('${f.path}#${Fotos.version.value}'),
                width: size,
                height: size,
                fit: fit,
                cacheWidth: decodificar,
                errorBuilder: (_, __, ___) => icon,
              ),
      ),
    );
  }
}
