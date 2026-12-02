import 'dart:async';
import 'dart:convert';
import 'dart:math' show min;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm, Database;
import 'db.dart';
import 'fotos.dart';

/// Documento a subir: (referencia, datos).
typedef _Doc = (DocumentReference<Map<String, dynamic>>, Map<String, dynamic>);

/// Estado de la sincronizacion entre dispositivos.
enum SyncEstado { sinConfigurar, sincronizando, alDia, sinConexion, error }

/// Sincronizacion en tiempo real entre dispositivos con Firestore, con la base local (SQLite)
/// como fuente de verdad offline.
///
/// Tablas sincronizadas: `productos` (inventario: stock, precios, nombre, categoria, tienda)
/// y `categorias`. Cada fila tiene un `sync_id` estable y `updated_at` (ms). Se gana el cambio
/// mas reciente (last-write-wins). Las filas borradas se propagan con "lapidas".
///
/// Se activa sola cuando Firebase esta listo. Si no hay internet o Firebase no esta configurado,
/// la app sigue funcionando con la base local y reintenta; Firestore ademas guarda cambios
/// offline y los sube al volver la conexion.
///
/// Las fotos de productos son archivos locales: se sincroniza su nombre, no la imagen.
class Sync {
  static const _raiz = 'licoreria_sync';
  // Documento contenedor bajo el que viven las subcolecciones; todos los equipos usan el mismo.
  static const _id = 'default';
  static const _tProductos = 'productos';
  static const _tCategorias = 'categorias';
  static const _tLapidas = 'tombstones';
  // Fotos de productos: cada una (ya reducida a 640 px, ~50-100 KB) se guarda en base64 en un documento
  // cuyo id es el nombre del archivo, para que el otro celular la descargue y la vea.
  static const _tImagenes = 'imagenes';

  // Historial (ventas, reinversiones y su detalle, lo de la pensión) y retiros de ganancias: mismo
  // mecanismo que productos/categorias (sync_id + updated_at), pero declarado como datos en vez de
  // código a mano por cada tabla. 'fks' resuelve, al bajar un cambio, el id local de otra tabla
  // (productos o reinversiones) a partir de su sync_id, porque los ids autoincrementales no
  // coinciden entre equipos.


  static FirebaseFirestore? _fs;
  static bool _listo = false;
  static int _aplicandoN = 0; // >0 mientras se escriben cambios que vienen de otro dispositivo
  static bool get _aplicando => _aplicandoN > 0;
  static bool _empujando = false;
  static bool _pendiente = false; // hubo cambios locales mientras se subía otro lote
  static bool _reconectando = false;
  static bool _escuchando = false;
  static Timer? _programado;
  static Timer? _reintento;
  // Documentos por transaccion (Firestore admite como maximo 500 operaciones).
  static const _tanda = 200;

  static final List<StreamSubscription<dynamic>> _subs = [];

  static const _tablasExtra = [
    _TablaExtra('ventas', [
      'id_vendedor', 'cantidad', 'precio_unitario', 'precio_capital_unitario', 'total', 'ganancia',
      'fecha', 'tienda', 'pago', 'producto_sync_id',
    ], [('id_producto', 'producto_sync_id', _tProductos)]),
    _TablaExtra('reinversiones', ['monto', 'observacion', 'id_usuario', 'fecha', 'tienda']),
    _TablaExtra('reinversiones_detalle', [
      'cantidad', 'precio_unitario', 'subtotal', 'stock_antes', 'capital_antes',
      'producto_sync_id', 'reinversion_sync_id',
    ], [
      ('producto_id', 'producto_sync_id', _tProductos),
      ('reinversion_id', 'reinversion_sync_id', 'reinversiones'),
    ]),
    _TablaExtra('pension_ventas', [
      'fecha', 'almuerzos', 'adicionales', 'precio_almuerzo', 'precio_adicional', 'total', 'detalle', 'pago', 'capital',
    ]),
    _TablaExtra('pension_compras', ['fecha', 'producto', 'precio']),
    _TablaExtra('ganancias_recogidas', ['tienda', 'fecha', 'monto', 'nota']),
  ];

  static const _tablasConocidas = {
    _tProductos, _tCategorias, 'ventas', 'reinversiones', 'reinversiones_detalle',
    'pension_ventas', 'pension_compras', 'ganancias_recogidas',
  };

  /// Estado actual (para mostrarlo en Ajustes).
  static final ValueNotifier<SyncEstado> estado = ValueNotifier(SyncEstado.sinConfigurar);

  /// Ultimo error de Firestore en texto legible (se muestra en Ajustes para saber por que no sincroniza).
  static final ValueNotifier<String?> ultimoError = ValueNotifier<String?>(null);

  /// Ultima vez que se sincronizo sin error (null si nunca).
  static final ValueNotifier<DateTime?> ultima = ValueNotifier<DateTime?>(null);

  /// true si la sincronizacion esta activa.
  static bool get activa => _listo;

  // ---------- Ciclo de vida ----------
  /// Conecta con Firestore y empieza a escuchar cambios. Se llama tras iniciar Firebase.
  static Future<void> iniciar() async {
    if (_listo) return;
    try {
      _fs = FirebaseFirestore.instance;
      // Persistencia offline: en Android suele venir activada; aseguramos cola de escrituras.
      _fs!.settings = const Settings(persistenceEnabled: true, cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED);
    } catch (e) {
      debugPrint('Sync: no se pudo configurar Firestore: $e');
      estado.value = SyncEstado.error;
      return;
    }
    _listo = true;
    estado.value = SyncEstado.sincronizando;
    await _conectar();
  }

  /// Primero empareja el inventario local con el remoto (solo la primera vez) y despues escucha
  /// cambios. Sin conexion reintenta cada 30 s.
  static Future<void> _conectar() async {
    final fs = _fs;
    if (fs == null || !_listo || _escuchando) return;
    _reintento?.cancel();
    if (!await _reconciliar()) {
      estado.value = SyncEstado.sinConexion;
      _reintento = Timer(const Duration(seconds: 30), _conectar);
      return;
    }
    _escuchando = true;
    final raiz = fs.collection(_raiz).doc(_id);
    // Escuchas en tiempo real: los cambios de otros dispositivos se aplican al instante.
    _subs.add(raiz.collection(_tCategorias).snapshots().listen(
          (s) => _aplicarSnapshot(_tCategorias, s),
          onError: _falloEscucha,
        ));
    _subs.add(raiz.collection(_tProductos).snapshots().listen(
          (s) => _aplicarSnapshot(_tProductos, s),
          onError: _falloEscucha,
        ));
    _subs.add(raiz.collection(_tLapidas).snapshots().listen(
          (s) => _aplicarLapidas(s),
          onError: _falloEscucha,
        ));
    for (final t in _tablasExtra) {
      _subs.add(raiz.collection(t.nombre).snapshots().listen(
            (s) => _aplicarSnapshotExtra(t, s),
            onError: _falloEscucha,
          ));
    }
    _subs.add(raiz.collection(_tImagenes).snapshots().listen(
          (s) => _aplicarImagenes(s),
          onError: _falloEscucha,
        ));

    // Cambios locales -> subir (con un pequeno retraso para agrupar rafagas).
    Db.version.addListener(_alCambiarLocal);

    await empujar(); // subida inicial
  }

  /// La primera vez empareja los productos locales con los del servidor por tienda + nombre, para que
  /// un celular nuevo (con los productos iniciales de fabrica) no los duplique al sincronizar.
  /// Devuelve false si no hay conexion (se reintenta luego).
  static Future<bool> _reconciliar() async {
    if (await Db.getConfig('sync_reconciliado') == '1') return true;
    final fs = _fs;
    if (fs == null) return false;
    try {
      final raiz = fs.collection(_raiz).doc(_id);
      const servidor = GetOptions(source: Source.server);
      final remotos = await raiz.collection(_tProductos).get(servidor);
      final db = await Db.get();
      final idsRemotos = {for (final d in remotos.docs) d.id};
      final locales = await db.query(_tProductos, where: 'servicio = 0');
      final idsLocales = {for (final l in locales) l['sync_id'] as String?};
      final adoptados = <Object?>{};
      var algo = false;
      for (final d in remotos.docs) {
        final data = d.data();
        if (data['deleted'] == true) continue;
        final syncId = (data['sync_id'] as String?) ?? d.id;
        if (idsLocales.contains(syncId)) continue;
        final nombre = ((data['nombre'] as String?) ?? '').trim().toLowerCase();
        final tienda = (data['tienda'] as String?) ?? 'licoreria';
        for (final l in locales) {
          if (adoptados.contains(l['id']) || idsRemotos.contains(l['sync_id'])) continue;
          if (l['tienda'] != tienda || ((l['nombre'] as String?) ?? '').trim().toLowerCase() != nombre) continue;
          await db.update(_tProductos, {'sync_id': syncId, 'updated_at': 1}, where: 'id = ?', whereArgs: [l['id']]);
          adoptados.add(l['id']);
          algo = true;
          break;
        }
      }
      // Instalación nueva: lo que el servidor ya tiene manda. Los productos de fábrica que no
      // existen allá (porque se borraron o se renombraron) se quitan en vez de volver a subirlos
      // y "resucitar" en los demás celulares. Solo si el servidor tiene productos.
      if (await Db.getConfig('base_nueva') == '1' && remotos.docs.any((d) => d.data()['deleted'] != true)) {
        for (final l in locales) {
          if (adoptados.contains(l['id']) || idsRemotos.contains(l['sync_id'])) continue;
          await db.delete(_tProductos, where: 'id = ?', whereArgs: [l['id']]);
          algo = true;
        }
      }
      await Db.setConfig('base_nueva', '0');
      await Db.setConfig('sync_reconciliado', '1');
      if (algo) Db.notificarCambio();
      return true;
    } catch (e) {
      debugPrint('Sync: no se pudo reconciliar: $e');
      return false;
    }
  }

  static Future<void> detener() async {
    _programado?.cancel();
    _reintento?.cancel();
    _escuchando = false;
    _pendiente = false;
    _reconectando = false;
    _listo = false;
    Db.version.removeListener(_alCambiarLocal);
    // Se vacía la lista ANTES de esperar: si se inicia sesión otra vez enseguida, las escuchas
    // nuevas no se pierden por culpa de este cierre.
    final subs = List<StreamSubscription<dynamic>>.of(_subs);
    _subs.clear();
    for (final s in subs) {
      await s.cancel();
    }
    estado.value = SyncEstado.sinConfigurar;
  }

  /// Sincroniza ya: si no estaba activa la inicia; si lo está, vuelve a subir todo (solo escribe
  /// lo que el servidor no tenga igual o más nuevo) y reengancha las escuchas si alguna murió.
  static Future<void> sincronizarAhora() async {
    if (!_listo) {
      await iniciar();
      return;
    }
    await Db.setConfig('sync_ultimo_push', '0');
    if (!_escuchando && !_reconectando) await _conectar();
    await empujar();
  }

  // ---------- Disparadores ----------
  static void _alCambiarLocal() {
    if (!_listo || _aplicando) return; // lo que viene de otro equipo no se vuelve a subir
    _programado?.cancel();
    _programado = Timer(const Duration(milliseconds: 500), empujar);
  }

  static void _fallo(Object e) {
    debugPrint('Sync: error de Firestore: $e');
    ultimoError.value = _legible(e);
    estado.value = _sinPermiso(e) ? SyncEstado.error : SyncEstado.sinConexion;
  }

  static bool _sinPermiso(Object e) =>
      e is FirebaseException && (e.code == 'permission-denied' || e.code == 'unauthenticated');

  static String _legible(Object e) => e is FirebaseException ? '${e.code}: ${e.message ?? ''}' : '$e';

  /// Cuando una escucha en tiempo real falla Firestore la CIERRA para siempre; antes la app seguía
  /// creyendo que escuchaba y el inventario dejaba de llegar hasta reiniciarla. Ahora se vuelven
  /// a crear todas las escuchas a los pocos segundos.
  static void _falloEscucha(Object e) {
    _fallo(e);
    _reconectar();
  }

  static void _reconectar() {
    if (!_listo || _reconectando) return;
    _reconectando = true;
    _programado?.cancel();
    _reintento?.cancel();
    Db.version.removeListener(_alCambiarLocal);
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _escuchando = false;
    _reintento = Timer(const Duration(seconds: 10), () {
      _reconectando = false;
      _conectar();
    });
  }

  // ---------- Subida (push) ----------
  /// Sube todo el inventario y las categorias locales + las lapidas. Seguro llamarlo a mano.
  static Future<void> empujar() async {
    final fs = _fs;
    if (fs == null || !_listo) return;
    if (_empujando) {
      // Antes este cambio se perdía hasta la siguiente modificación: ahora se sube al terminar el lote actual.
      _pendiente = true;
      return;
    }
    if (!_escuchando) {
      await _conectar(); // al terminar vuelve a llamar a empujar()
      return;
    }
    _empujando = true;
    if (estado.value != SyncEstado.sincronizando) estado.value = SyncEstado.sincronizando;
    try {
      final db = await Db.get();
      final raiz = fs.collection(_raiz).doc(_id);
      // Solo se sube lo modificado desde la ultima subida, y cada documento se escribe solo si el
      // remoto no es igual o mas nuevo (un equipo desactualizado no pisa cambios recientes).
      final desde = int.tryParse(await Db.getConfig('sync_ultimo_push') ?? '') ?? 0;
      final inicio = Db.ahoraMs();

      // Categorias primero (los productos apuntan a ellas).
      final cats = await db.query(_tCategorias);
      final catSync = <int, String>{for (final c in cats) (c['id'] as int): (c['sync_id'] as String?) ?? ''};
      await _subirDocs(fs, <_Doc>[
        for (final c in cats)
          if (((c['sync_id'] as String?) ?? '').isNotEmpty && ((c['updated_at'] as num?)?.toInt() ?? 0) >= desde)
            (raiz.collection(_tCategorias).doc(c['sync_id'] as String), _categoriaAJson(c)),
      ]);

      // Productos.
      String? catDe(Map<String, Object?> p) {
        final catId = (p['categoria_id'] as num?)?.toInt();
        return catId == null ? null : catSync[catId];
      }

      final prods = await db.query(_tProductos, where: 'updated_at >= ?', whereArgs: [desde]);
      await _subirDocs(fs, <_Doc>[
        for (final p in prods)
          if (((p['sync_id'] as String?) ?? '').isNotEmpty)
            (raiz.collection(_tProductos).doc(p['sync_id'] as String), _productoAJson(p, catDe(p))),
      ]);

      // Fotos: sube las de los productos modificados (y, una sola vez, todas las que ya existian).
      final todasImg = await Db.getConfig('sync_imagenes_subidas') != '1';
      final conFoto = todasImg
          ? await db.query(_tProductos, columns: ['imagen'], where: "imagen <> ''")
          : prods;
      await _subirImagenes(raiz, [for (final p in conFoto) (p['imagen'] as String?) ?? '']);
      if (todasImg) await Db.setConfig('sync_imagenes_subidas', '1');

      // Lapidas (borrados).
      final lapidas = await db.query('sync_tombstones', where: 'updated_at >= ?', whereArgs: [desde]);
      final docsLapidas = <_Doc>[];
      for (final t in lapidas) {
        final syncId = t['sync_id'] as String;
        final updated = (t['updated_at'] as num?)?.toInt() ?? 0;
        // La marca de borrado va a la colección de su propia tabla (antes todo lo que no era
        // categoría caía en 'productos' y el documento real seguía vivo en Firestore).
        final nombreTabla = (t['tabla'] as String?) ?? '';
        final col = _tablasConocidas.contains(nombreTabla) ? nombreTabla : _tProductos;
        // Documento marcado como borrado en su coleccion + lapida generica.
        docsLapidas.add((raiz.collection(col).doc(syncId), {'deleted': true, 'updated_at': updated, 'sync_id': syncId}));
        docsLapidas.add((raiz.collection(_tLapidas).doc('${t['tabla']}__$syncId'),
            {'tabla': t['tabla'], 'sync_id': syncId, 'updated_at': updated}));
      }
      await _subirDocs(fs, docsLapidas);

      // El resto de tablas sincronizadas (historial, reinversiones, retiros de ganancias).
      for (final t in _tablasExtra) {
        await _subirTablaExtra(fs, raiz, t, desde);
      }

      await Db.setConfig('sync_ultimo_push', '$inicio');
      ultima.value = DateTime.now();
      ultimoError.value = null;
      estado.value = SyncEstado.alDia;
    } catch (e) {
      debugPrint('Sync: no se pudo subir: $e');
      _fallo(e);
      _reintento?.cancel();
      _reintento = Timer(const Duration(seconds: 30), empujar); // se reintenta solo
    } finally {
      _empujando = false;
    }
    if (_pendiente && _listo) {
      _pendiente = false;
      unawaited(empujar());
    }
  }

  /// Sube documentos en transacciones de [_tanda]: cada uno se escribe solo si no existe en el servidor
  /// o su `updated_at` remoto es menor (asi nunca se pisa un cambio mas nuevo, ni un borrado reciente).
  static Future<void> _subirDocs(FirebaseFirestore fs, List<_Doc> docs) async {
    for (var i = 0; i < docs.length; i += _tanda) {
      final tanda = docs.sublist(i, min(i + _tanda, docs.length));
      await fs.runTransaction((tx) async {
        final remotos = <Map<String, dynamic>?>[];
        for (final d in tanda) {
          remotos.add((await tx.get(d.$1)).data());
        }
        for (var k = 0; k < tanda.length; k++) {
          final local = tanda[k].$2;
          final remoto = remotos[k];
          if (remoto != null) {
            final ru = (remoto['updated_at'] as num?)?.toInt() ?? 0;
            final lu = (local['updated_at'] as num?)?.toInt() ?? 0;
            if (ru >= lu) continue; // el remoto ya es igual o mas nuevo
          }
          tx.set(tanda[k].$1, local);
        }
      });
    }
  }

  // ---------- Fotos ----------
  /// Sube las fotos indicadas que existan en este equipo y aun no esten en el servidor.
  static Future<void> _subirImagenes(DocumentReference<Map<String, dynamic>> raiz, List<String> nombres) async {
    for (final n in nombres.toSet()) {
      if (n.isEmpty || !Fotos.nombreValido(n)) continue;
      final bytes = await Fotos.leerBytes(n);
      if (bytes == null || bytes.length > 700 * 1024) continue; // tope de Firestore: 1 MB por documento
      final ref = raiz.collection(_tImagenes).doc(n);
      if ((await ref.get()).exists) continue;
      await ref.set({'nombre': n, 'data': base64Encode(bytes), 'updated_at': Db.ahoraMs()});
    }
  }

  /// Guarda en este equipo las fotos que llegan de otro (si aun no las tiene) y refresca la pantalla.
  static Future<void> _aplicarImagenes(QuerySnapshot<Map<String, dynamic>> snap) async {
    if (!_listo) return;
    var algo = false;
    for (final c in snap.docChanges) {
      if (c.type == DocumentChangeType.removed) continue;
      final data = c.doc.data();
      final nombre = (data?['nombre'] as String?) ?? c.doc.id;
      final b64 = data?['data'] as String?;
      if (b64 == null || b64.isEmpty || !Fotos.nombreValido(nombre)) continue;
      try {
        if (await Fotos.existe(nombre)) continue;
        await Fotos.guardarRemota(nombre, base64Decode(b64));
        algo = true;
      } catch (e) {
        debugPrint('Sync: no se pudo guardar la foto $nombre: $e');
      }
    }
    if (algo) {
      Fotos.version.value++; // las tarjetas que mostraban el ícono vuelven a intentar cargar la foto
      Db.notificarCambio();
    }
  }

  // ---------- Bajada (pull) ----------
  static Future<void> _aplicarSnapshot(String tabla, QuerySnapshot<Map<String, dynamic>> snap) async {
    if (!_listo) return;
    // Solo los documentos que cambiaron (no toda la coleccion en cada evento).
    final cambios = <DocumentSnapshot<Map<String, dynamic>>>[
      for (final c in snap.docChanges)
        if (c.type != DocumentChangeType.removed) c.doc,
    ];
    if (cambios.isEmpty) return;
    _aplicandoN++;
    try {
      final db = await Db.get();
      var algo = false;
      if (tabla == _tCategorias) {
        for (final d in cambios) {
          if (await _aplicarCategoria(db, d)) algo = true;
        }
      } else {
        for (final d in cambios) {
          if (await _aplicarProducto(db, d)) algo = true;
        }
        // Un producto nuevo puede ser el que esperaban ventas o reinversiones llegadas antes.
        if (await _reintentarHuerfanas(db)) algo = true;
      }
      if (algo) {
        ultima.value = DateTime.now();
        estado.value = SyncEstado.alDia;
        Db.notificarCambio();
      }
    } catch (e) {
      debugPrint('Sync: no se pudo aplicar cambio remoto: $e');
      _fallo(e);
    } finally {
      _aplicandoN--;
    }
  }

  static Future<void> _aplicarLapidas(QuerySnapshot<Map<String, dynamic>> snap) async {
    if (!_listo || snap.docChanges.isEmpty) return;
    _aplicandoN++;
    try {
      final db = await Db.get();
      var algo = false;
      for (final d in [
        for (final c in snap.docChanges)
          if (c.type != DocumentChangeType.removed) c.doc,
      ]) {
        final data = d.data();
        if (data == null) continue;
        final tabla = data['tabla'] as String? ?? '';
        final syncId = data['sync_id'] as String? ?? '';
        final updated = (data['updated_at'] as num?)?.toInt() ?? 0;
        Db.verReloj(updated);
        if (!_tablasConocidas.contains(tabla)) continue;
        final table = tabla;
        // Se recuerda la lápida también en este equipo: así un documento viejo que llegue después
        // (p. ej. al reinstalar o reabrir) no vuelve a insertar una fila ya borrada.
        await db.insert('sync_tombstones', {'tabla': table, 'sync_id': syncId, 'updated_at': updated},
            conflictAlgorithm: ConflictAlgorithm.ignore);
        final local = await db.query(table, columns: ['id', 'updated_at'], where: 'sync_id = ?', whereArgs: [syncId]);
        if (local.isEmpty) continue;
        final localUpdated = (local.first['updated_at'] as num?)?.toInt() ?? 0;
        if (updated < localUpdated) continue; // hay un cambio local mas reciente
        await db.delete(table, where: 'sync_id = ?', whereArgs: [syncId]);
        algo = true;
      }
      if (algo) Db.notificarCambio();
    } catch (e) {
      debugPrint('Sync: no se pudo aplicar borrado remoto: $e');
      _fallo(e);
    } finally {
      _aplicandoN--;
    }
  }

  // ---------- Fila <-> JSON ----------
  static Map<String, dynamic> _categoriaAJson(Map<String, Object?> c) => {
        'sync_id': c['sync_id'],
        'nombre': c['nombre'] ?? '',
        'tienda': c['tienda'] ?? 'licoreria',
        'updated_at': (c['updated_at'] as num?)?.toInt() ?? 0,
        'deleted': false,
      };

  static Map<String, dynamic> _productoAJson(Map<String, Object?> p, String? categoriaSyncId) => {
        'sync_id': p['sync_id'],
        'nombre': p['nombre'] ?? '',
        'imagen': p['imagen'] ?? '',
        'stock': (p['stock'] as num?)?.toInt() ?? 0,
        'precio_venta': (p['precio_venta'] as num?)?.toDouble() ?? 0,
        'precio_capital': (p['precio_capital'] as num?)?.toDouble() ?? 0,
        'tienda': p['tienda'] ?? 'licoreria',
        'servicio': (p['servicio'] as num?)?.toInt() ?? 0,
        'categoria_id': (p['categoria_id'] as num?)?.toInt(),
        'categoria_sync_id': categoriaSyncId,
        'fecha': p['fecha'] ?? '',
        'updated_at': (p['updated_at'] as num?)?.toInt() ?? 0,
        'deleted': false,
      };

  static Future<bool> _aplicarCategoria(Database db, DocumentSnapshot<Map<String, dynamic>> d) async {
    final data = d.data();
    if (data == null) return false;
    if (data['deleted'] == true) return false; // los borrados se manejan por lapida
    final syncId = (data['sync_id'] as String?) ?? d.id;
    if (syncId.isEmpty) return false;
    final updated = (data['updated_at'] as num?)?.toInt() ?? 0;
    Db.verReloj(updated);
    final local = await db.query(_tCategorias, where: 'sync_id = ?', whereArgs: [syncId]);
    final valores = <String, Object?>{
      'nombre': data['nombre'] ?? '',
      'tienda': data['tienda'] ?? 'licoreria',
      'sync_id': syncId,
      'updated_at': updated,
    };
    if (local.isEmpty) {
      // No chocar con una categoria local del mismo nombre y tienda.
      final choque = await db.query(_tCategorias,
          where: 'nombre = ? AND tienda = ?', whereArgs: [valores['nombre'], valores['tienda']]);
      if (choque.isNotEmpty) {
        // Fusionar: conservar la local, apuntar su sync_id al remoto si es mas vieja.
        final l = choque.first;
        final localUpdated = (l['updated_at'] as num?)?.toInt() ?? 0;
        if (updated >= localUpdated) {
          await db.update(_tCategorias, valores, where: 'id = ?', whereArgs: [l['id']]);
          await _religarCategoria(db, syncId);
          return true;
        }
        return false;
      }
      await db.insert(_tCategorias, valores);
      await _religarCategoria(db, syncId);
      return true;
    }
    final localUpdated = (local.first['updated_at'] as num?)?.toInt() ?? 0;
    if (updated <= localUpdated) return false;
    await db.update(_tCategorias, valores, where: 'id = ?', whereArgs: [local.first['id']]);
    await _religarCategoria(db, syncId);
    return true;
  }

  /// Re-apunta productos a esta categoría si llegaron antes que ella.
  static Future<void> _religarCategoria(Database db, String syncId) async {
    final r = await db.query(_tCategorias, columns: ['id'], where: 'sync_id = ?', whereArgs: [syncId]);
    if (r.isEmpty) return;
    await db.update(_tProductos, {'categoria_id': r.first['id']}, where: 'categoria_sync_id = ?', whereArgs: [syncId]);
  }

  static Future<bool> _aplicarProducto(Database db, DocumentSnapshot<Map<String, dynamic>> d) async {
    final data = d.data();
    if (data == null) return false;
    if (data['deleted'] == true) return false; // los borrados se manejan por lapida
    final syncId = (data['sync_id'] as String?) ?? d.id;
    if (syncId.isEmpty) return false;
    final updated = (data['updated_at'] as num?)?.toInt() ?? 0;
    Db.verReloj(updated);
    final local = await db.query(_tProductos, where: 'sync_id = ?', whereArgs: [syncId]);

    // Resolver categoria por sync_id; si no existe localmente, sin categoria (se re-vincula al llegar).
    int? categoriaId;
    final catSync = data['categoria_sync_id'] as String?;
    if (catSync != null && catSync.isNotEmpty) {
      final c = await db.query(_tCategorias, columns: ['id'], where: 'sync_id = ?', whereArgs: [catSync]);
      if (c.isNotEmpty) categoriaId = (c.first['id'] as num?)?.toInt();
    }

    final valores = <String, Object?>{
      'nombre': data['nombre'] ?? '',
      'imagen': data['imagen'] ?? '',
      'stock': (data['stock'] as num?)?.toInt() ?? 0,
      'precio_venta': (data['precio_venta'] as num?)?.toDouble() ?? 0,
      'precio_capital': (data['precio_capital'] as num?)?.toDouble() ?? 0,
      'tienda': data['tienda'] ?? 'licoreria',
      'servicio': (data['servicio'] as num?)?.toInt() ?? 0,
      'categoria_id': categoriaId,
      'categoria_sync_id': catSync,
      'sync_id': syncId,
      'updated_at': updated,
      if (data['fecha'] != null) 'fecha': data['fecha'],
    };

    if (local.isEmpty) {
      await db.insert(_tProductos, valores);
      return true;
    }
    final localUpdated = (local.first['updated_at'] as num?)?.toInt() ?? 0;
    if (updated <= localUpdated) return false;
    // Un equipo que nunca tuvo foto sube el producto con imagen vacia (p. ej. tras una venta): eso no
    // debe borrar la foto que este equipo ya tiene.
    if (((valores['imagen'] as String?) ?? '').isEmpty) {
      final fotoLocal = (local.first['imagen'] as String?) ?? '';
      if (fotoLocal.isNotEmpty) valores['imagen'] = fotoLocal;
    }
    await db.update(_tProductos, valores, where: 'id = ?', whereArgs: [local.first['id']]);
    return true;
  }

  // ---------- Resto de tablas (historial, reinversiones, retiros) ----------
  /// Sube lo que cambió de una tabla "extra" desde [desde] (ms); cada fila ya trae sus columnas
  /// *_sync_id propias, así que no hace falta ningún join para armar el documento.
  static Future<void> _subirTablaExtra(FirebaseFirestore fs, DocumentReference<Map<String, dynamic>> raiz,
      _TablaExtra t, int desde) async {
    final db = await Db.get();
    final filas = await db.query(t.nombre, where: 'updated_at >= ?', whereArgs: [desde]);
    final docs = <_Doc>[
      for (final f in filas)
        if (((f['sync_id'] as String?) ?? '').isNotEmpty)
          (raiz.collection(t.nombre).doc(f['sync_id'] as String), {
            'sync_id': f['sync_id'],
            'updated_at': (f['updated_at'] as num?)?.toInt() ?? 0,
            'deleted': false,
            for (final c in t.campos) c: f[c],
          }),
    ];
    await _subirDocs(fs, docs);
  }

  static Future<void> _aplicarSnapshotExtra(_TablaExtra t, QuerySnapshot<Map<String, dynamic>> snap) async {
    if (!_listo) return;
    final cambios = <DocumentSnapshot<Map<String, dynamic>>>[
      for (final c in snap.docChanges)
        if (c.type != DocumentChangeType.removed) c.doc,
    ];
    if (cambios.isEmpty) return;
    _aplicandoN++;
    try {
      final db = await Db.get();
      var algo = false;
      for (final d in cambios) {
        final data = d.data();
        if (data == null) continue;
        if (data['deleted'] == true) {
          _huerfanas.remove('${t.nombre}/${data['sync_id']}');
          if (await _borrarFilaExtra(db, t, data)) algo = true;
          continue;
        }
        if (await _aplicarFilaExtra(db, t, data)) algo = true;
      }
      // Filas que esperaban a su producto o reinversión (llegaron antes) y ahora ya pueden entrar.
      if (await _reintentarHuerfanas(db)) algo = true;
      if (algo) {
        ultima.value = DateTime.now();
        estado.value = SyncEstado.alDia;
        Db.notificarCambio();
      }
    } catch (e) {
      debugPrint('Sync: no se pudo aplicar cambio remoto (${t.nombre}): $e');
      _fallo(e);
    } finally {
      _aplicandoN--;
    }
  }

  /// Borra la fila local de una tabla "extra" cuando llega su documento marcado como borrado,
  /// salvo que el cambio local sea más reciente.
  static Future<bool> _borrarFilaExtra(Database db, _TablaExtra t, Map<String, dynamic> data) async {
    final syncId = data['sync_id'] as String?;
    if (syncId == null || syncId.isEmpty) return false;
    final updated = (data['updated_at'] as num?)?.toInt() ?? 0;
    Db.verReloj(updated);
    final local = await db.query(t.nombre, columns: ['id', 'updated_at'], where: 'sync_id = ?', whereArgs: [syncId]);
    if (local.isEmpty) return false;
    if (updated < ((local.first['updated_at'] as num?)?.toInt() ?? 0)) return false;
    await db.delete(t.nombre, where: 'sync_id = ?', whereArgs: [syncId]);
    return true;
  }

  /// Filas de tablas "extra" que llegaron antes que el producto o la reinversión a la que apuntan.
  /// Antes se descartaban para siempre: en un celular nuevo, ventas y reinversiones podrían llegar
  /// antes que sus productos y no entrar nunca (historial incompleto, ganancia neta distinta).
  static final Map<String, (_TablaExtra, Map<String, dynamic>)> _huerfanas = {};

  static Future<bool> _reintentarHuerfanas(Database db) async {
    if (_huerfanas.isEmpty) return false;
    var algo = false;
    for (final e in List.of(_huerfanas.values)) {
      if (await _aplicarFilaExtra(db, e.$1, e.$2)) algo = true;
    }
    return algo;
  }

  /// Aplica un documento remoto de una tabla "extra": resuelve sus referencias (fks) al id local
  /// correspondiente por sync_id. Si alguna referencia aún no llegó a este equipo, queda en espera
  /// ([_huerfanas]) y se reintenta cuando llegue el producto o la reinversión.
  static Future<bool> _aplicarFilaExtra(Database db, _TablaExtra t, Map<String, dynamic> data) async {
    final syncId = data['sync_id'] as String?;
    if (syncId == null || syncId.isEmpty) return false;
    final clave = '${t.nombre}/$syncId';
    final updated = (data['updated_at'] as num?)?.toInt() ?? 0;
    Db.verReloj(updated);
    final local = await db.query(t.nombre, where: 'sync_id = ?', whereArgs: [syncId]);
    if (local.isEmpty) {
      // Si esta fila ya se borró aquí (lápida igual o más nueva), no se vuelve a insertar.
      final lapida = await db.query('sync_tombstones',
          columns: ['updated_at'], where: 'tabla = ? AND sync_id = ?', whereArgs: [t.nombre, syncId]);
      if (lapida.isNotEmpty && ((lapida.first['updated_at'] as num?)?.toInt() ?? 0) >= updated) {
        _huerfanas.remove(clave);
        return false;
      }
    }
    if (local.isNotEmpty) {
      final localUpdated = (local.first['updated_at'] as num?)?.toInt() ?? 0;
      if (updated <= localUpdated) {
        _huerfanas.remove(clave);
        return false;
      }
    }
    final valores = <String, Object?>{
      for (final c in t.campos) c: data[c],
      'sync_id': syncId,
      'updated_at': updated,
    };
    for (final fk in t.fks) {
      final (localCol, syncCol, destino) = fk;
      final destSync = data[syncCol] as String?;
      if (destSync == null || destSync.isEmpty) return false; // referencia obligatoria que nunca va a llegar
      final d = await db.query(destino, columns: ['id'], where: 'sync_id = ?', whereArgs: [destSync]);
      if (d.isEmpty) {
        _huerfanas[clave] = (t, data); // el producto o la reinversión aún no llegó: se reintenta luego
        return false;
      }
      valores[localCol] = d.first['id'] as int;
    }
    _huerfanas.remove(clave);
    if (local.isEmpty) {
      await db.insert(t.nombre, valores);
    } else {
      await db.update(t.nombre, valores, where: 'id = ?', whereArgs: [local.first['id']]);
    }
    return true;
  }
}

/// Referencia de una columna local (id) a otra tabla, resuelta por su sync_id al bajar un cambio.
typedef _FK = (String localCol, String syncCol, String tablaDestino);

/// Declara una tabla sincronizada "genérica" (fuera de productos/categorias, que tienen su propio
/// código por las categorías enlazadas). [campos] son las columnas que se copian tal cual (incluye
/// las *_sync_id denormalizadas); [fks] son las referencias a resolver al aplicar un cambio remoto.
class _TablaExtra {
  final String nombre; // igual en sqlite y en la colección de Firestore
  final List<String> campos;
  final List<_FK> fks;
  const _TablaExtra(this.nombre, this.campos, [this.fks = const []]);
}
