import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

/// Base de datos local (SQLite dentro del teléfono/emulador).
/// La primera vez se crea con los datos de assets/seed.sql (migrados de inventario.sql).
///
/// Multitienda: `productos`, `ventas` y `reinversiones` tienen una columna `tienda`
/// ('licoreria', 'libreria' o 'pension'). Lo que ya existía queda como 'licoreria'.
/// La pensión guarda sus ventas (almuerzos y adicionales) en la tabla `pension_ventas`.
class Db {
  static Database? _db;
  static Future<void>? _prepCategoriasTienda;

  /// Se incrementa cada vez que cambian los datos; las pantallas lo escuchan para recargarse.
  static final ValueNotifier<int> version = ValueNotifier(0);
  static void _cambio() => version.value++;

  /// Avisa a las pantallas de que los datos cambiaron (p. ej. tras aplicar cambios que vienen
  /// sincronizados de otro dispositivo). La sincronización lo usa para refrescar la UI.
  static void notificarCambio() => _cambio();

  /// Momento de la última modificación, en milisegundos. Se usa para resolver conflictos
  /// entre dispositivos (gana el cambio más reciente).
  /// Reloj que nunca retrocede y que adelanta a cualquier cambio remoto ya visto: si la hora de este
  /// celular va atrasada respecto a la del otro, un cambio hecho aquí DESPUÉS de ver el del otro igual
  /// queda como más reciente (antes perdía la comparación y no se sincronizaba).
  static int _reloj = 0;
  static int ahoraMs() {
    final n = DateTime.now().millisecondsSinceEpoch;
    _reloj = n > _reloj ? n : _reloj + 1;
    return _reloj;
  }

  /// La sincronización avisa aquí de cada marca de tiempo que llega de otro dispositivo.
  static void verReloj(int ms) {
    if (ms > _reloj) _reloj = ms;
  }

  static final _azar = Random.secure();
  static const _hex = '0123456789abcdef';

  /// Identificador único (tipo UUID v4) para sincronizar filas entre dispositivos sin choques de id.
  static String uuid() {
    final b = List<int>.generate(16, (_) => _azar.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40; // versión 4
    b[8] = (b[8] & 0x3f) | 0x80; // variante
    final s = StringBuffer();
    for (var i = 0; i < 16; i++) {
      if (i == 4 || i == 6 || i == 8 || i == 10) s.write('-');
      s.write(_hex[b[i] >> 4]);
      s.write(_hex[b[i] & 0x0f]);
    }
    return s.toString();
  }

  static String _hoy() => DateTime.now().toString().substring(0, 10);
  static String _ahora() => DateTime.now().toString().substring(0, 19);

  /// Día siguiente (AAAA-MM-DD). Junto con [_hoy] forma el rango [hoy, mañana) para filtrar por fecha
  /// con `fecha >= ? AND fecha < ?`, que sí puede usar los índices (a diferencia de substr(fecha, 1, 10)).
  static String _manana() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + 1).toString().substring(0, 10);
  }

  static Future<Database> get() async {
    if (_db != null) return _db!;
    final ruta = join(await getDatabasesPath(), 'inventario.db');
    _db = await openDatabase(
      ruta,
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      // Se ejecuta siempre al abrir: crea lo que falte y añade la columna `tienda` a las tablas
      // existentes. Así funciona tanto con una base nueva como con la que ya tenías.
      onOpen: _migrar,
      onCreate: (db, _) async {
        final texto = await rootBundle.loadString('assets/seed.sql');
        final limpio = texto
            .split('\n')
            .where((l) => !l.trimLeft().startsWith('--'))
            .join('\n');
        for (final s in limpio.split(';')) {
          if (s.trim().isNotEmpty) await db.execute(s);
        }
        // El historial de ejemplo (ventas, reinversiones y retiros de enero-febrero) NO se carga en una
        // instalación nueva: ese historial ya vive en la nube y baja solo al iniciar sesión. Si cada
        // celular nuevo lo creara por su cuenta (con ids propios), se duplicaría en todos los equipos:
        // ventas dobles, reinversiones dobles y retiros repetidos que dejaban la ganancia neta en negativo.
        for (final t in ['reinversiones_detalle', 'reinversiones', 'ventas', 'ganancias_recogidas']) {
          await db.execute('DELETE FROM $t');
        }
        // Marca de "instalación nueva": la primera sincronización la usa para quitar los productos de
        // fábrica que ya no existen en la nube (en vez de volver a subirlos).
        await db.execute('CREATE TABLE IF NOT EXISTS config (clave TEXT PRIMARY KEY, valor TEXT)');
        await db.insert('config', {'clave': 'base_nueva', 'valor': '1'});
      },
    );
    return _db!;
  }

  static Future<void> _migrar(Database db) async {
    // Tabla auxiliar para recordar qué avisos ya se notificaron (no repetirlos).
    await db.execute('CREATE TABLE IF NOT EXISTS avisos_enviados (clave TEXT PRIMARY KEY, valor TEXT)');
    // Ajustes sencillos clave/valor (por ejemplo los precios de la pensión).
    await db.execute('CREATE TABLE IF NOT EXISTS config (clave TEXT PRIMARY KEY, valor TEXT)');

    for (final t in ['productos', 'ventas', 'reinversiones']) {
      final cols = await db.rawQuery('PRAGMA table_info($t)');
      if (!cols.any((c) => c['name'] == 'tienda')) {
        await db.execute("ALTER TABLE $t ADD COLUMN tienda TEXT NOT NULL DEFAULT 'licoreria'");
      }
    }

    await db.execute('''
      CREATE TABLE IF NOT EXISTS pension_ventas (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        fecha TEXT NOT NULL,
        almuerzos INTEGER NOT NULL DEFAULT 0,
        adicionales INTEGER NOT NULL DEFAULT 0,
        precio_almuerzo REAL NOT NULL,
        precio_adicional REAL NOT NULL,
        total REAL NOT NULL
      )''');

    // Reinversión de la pensión: solo se anota qué se compró y a qué precio (sin inventario ni stock).
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pension_compras (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        fecha TEXT NOT NULL,
        producto TEXT NOT NULL,
        precio REAL NOT NULL
      )''');

    // Retiros de ganancias: lo que se saca de caja (se resta de la ganancia neta disponible).
    // La tabla ya podía existir de una versión vieja (monto, fecha_inicio, fecha_fin, fecha_recogida,
    // todas NOT NULL, sin 'tienda'). Si no tiene 'tienda' se reconstruye a la forma nueva, copiando
    // lo que ya tenía: 'fecha' toma el valor de fecha_recogida y todo queda en 'licoreria'
    // (única tienda que existía entonces).
    await db.execute(
        'CREATE TABLE IF NOT EXISTS ganancias_recogidas (id INTEGER PRIMARY KEY AUTOINCREMENT, monto REAL NOT NULL)');
    final cgr = await db.rawQuery('PRAGMA table_info(ganancias_recogidas)');
    final nombresGr = {for (final c in cgr) c['name']};
    // También se reconstruye si ya tiene 'tienda' pero arrastra columnas viejas NOT NULL (fecha_inicio...)
    // o le falta 'fecha': en ese caso el INSERT nuevo fallaba con "NOT NULL constraint failed".
    final gaViejo = !nombresGr.contains('tienda') ||
        !nombresGr.contains('fecha') ||
        nombresGr.contains('fecha_inicio') ||
        nombresGr.contains('fecha_fin') ||
        nombresGr.contains('fecha_recogida');
    if (gaViejo) {
      await db.transaction((txn) async {
        await txn.execute('ALTER TABLE ganancias_recogidas RENAME TO ganancias_recogidas_vieja');
        await txn.execute('''
          CREATE TABLE ganancias_recogidas (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            tienda TEXT NOT NULL DEFAULT 'licoreria',
            fecha TEXT NOT NULL,
            monto REAL NOT NULL,
            nota TEXT
          )''');
        final viejas = await txn.rawQuery('PRAGMA table_info(ganancias_recogidas_vieja)');
        final nv = {for (final c in viejas) c['name']};
        final colTienda = nv.contains('tienda') ? "COALESCE(tienda, 'licoreria')" : "'licoreria'";
        final colFecha = nv.contains('fecha')
            ? 'fecha'
            : nv.contains('fecha_recogida')
                ? 'fecha_recogida'
                : "datetime('now')";
        final colNota = nv.contains('nota') ? 'nota' : 'NULL';
        await txn.execute('''
          INSERT INTO ganancias_recogidas (id, tienda, fecha, monto, nota)
          SELECT id, $colTienda, COALESCE($colFecha, datetime('now')), monto, $colNota
          FROM ganancias_recogidas_vieja
        ''');
        await txn.execute('DROP TABLE ganancias_recogidas_vieja');
      });
    } else if (!nombresGr.contains('nota')) {
      await db.execute('ALTER TABLE ganancias_recogidas ADD COLUMN nota TEXT');
    }

    // Forma de pago de cada venta ('efectivo' o 'qr') y detalle de los platos adicionales de la pensión.
    final cv = await db.rawQuery('PRAGMA table_info(ventas)');
    if (!cv.any((c) => c['name'] == 'pago')) {
      await db.execute("ALTER TABLE ventas ADD COLUMN pago TEXT NOT NULL DEFAULT 'efectivo'");
    }
    final cp = await db.rawQuery('PRAGMA table_info(pension_ventas)');
    if (!cp.any((c) => c['name'] == 'detalle')) {
      await db.execute('ALTER TABLE pension_ventas ADD COLUMN detalle TEXT');
    }
    // Forma de pago de cada venta de la pensión ('efectivo' o 'qr').
    if (!cp.any((c) => c['name'] == 'pago')) {
      await db.execute("ALTER TABLE pension_ventas ADD COLUMN pago TEXT NOT NULL DEFAULT 'efectivo'");
    }
    // Capital (costo) de lo vendido en cada registro de la pensión, para sacar la ganancia.
    if (!cp.any((c) => c['name'] == 'capital')) {
      await db.execute('ALTER TABLE pension_ventas ADD COLUMN capital REAL NOT NULL DEFAULT 0');
    }

    // Categorías de los productos (Lata, Caja, Vidrio...) y la categoría de cada producto.
    // Cada tienda tiene las suyas: el mismo nombre puede existir en dos tiendas distintas.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS categorias (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nombre TEXT NOT NULL COLLATE NOCASE,
        tienda TEXT NOT NULL DEFAULT 'licoreria',
        UNIQUE (nombre, tienda)
      )''');
    // Base anterior (categorías compartidas): se reconstruye la tabla y todas pasan a la licorería,
    // conservando sus ids para que los productos sigan con su categoría.
    final ccat = await db.rawQuery('PRAGMA table_info(categorias)');
    final reconstruir = !ccat.any((c) => c['name'] == 'tienda');
    if (reconstruir) {
      await db.transaction((txn) async {
        await txn.execute('ALTER TABLE categorias RENAME TO categorias_vieja');
        await txn.execute('''
          CREATE TABLE categorias (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            nombre TEXT NOT NULL COLLATE NOCASE,
            tienda TEXT NOT NULL DEFAULT 'licoreria',
            UNIQUE (nombre, tienda)
          )''');
        await txn.execute("INSERT INTO categorias (id, nombre, tienda) SELECT id, nombre, 'licoreria' FROM categorias_vieja");
        await txn.execute('DROP TABLE categorias_vieja');
      });
    }
    final cprod = await db.rawQuery('PRAGMA table_info(productos)');
    if (!cprod.any((c) => c['name'] == 'categoria_id')) {
      await db.execute('ALTER TABLE productos ADD COLUMN categoria_id INTEGER');
    }
    // Producto especial de servicio (p. ej. "Imp/fotocopias" de la librería): no se lista ni lleva stock.
    if (!cprod.any((c) => c['name'] == 'servicio')) {
      await db.execute('ALTER TABLE productos ADD COLUMN servicio INTEGER NOT NULL DEFAULT 0');
    }
    // Los productos de librería y pensión tenían categorías de la licorería: se quitan (elige las nuevas).
    if (reconstruir) {
      await db.execute("UPDATE productos SET categoria_id = NULL WHERE tienda <> 'licoreria'");
    }
    // Las categorías iniciales se crean una sola vez (si luego borras alguna, no vuelve a aparecer).
    final sembradas = await db.query('config', where: 'clave = ?', whereArgs: ['categorias_iniciales']);
    if (sembradas.isEmpty) {
      for (final n in ['Lata', 'Caja', 'Vidrio', 'Económico', 'Cigarrillo', 'Refrescos']) {
        // Sin sync_id / updated_at a propósito: en una base nueva esas columnas aún no existen en este
        // punto (se añaden más abajo, en la sección de sincronización, que también les asigna valores).
        await db.insert('categorias', {'nombre': n, 'tienda': 'licoreria'},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await db.insert('config', {'clave': 'categorias_iniciales', 'valor': '1'},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    // ---------- Sincronización entre dispositivos (Firestore) ----------
    // Tablas sincronizadas con id estable (sync_id) y fecha de modificación (updated_at, ms).
    // Las borradas dejan una "lápida" en sync_tombstones para borrarlas también en los demás equipos.
    await db.execute('CREATE TABLE IF NOT EXISTS sync_tombstones '
        '(tabla TEXT NOT NULL, sync_id TEXT NOT NULL, updated_at INTEGER NOT NULL, '
        'PRIMARY KEY (tabla, sync_id))');
    for (final t in ['productos', 'categorias']) {
      final cols = await db.rawQuery('PRAGMA table_info($t)');
      final nombres = {for (final c in cols) c['name']};
      if (!nombres.contains('sync_id')) await db.execute('ALTER TABLE $t ADD COLUMN sync_id TEXT');
      if (!nombres.contains('updated_at')) {
        await db.execute('ALTER TABLE $t ADD COLUMN updated_at INTEGER NOT NULL DEFAULT 0');
      }
      final filas = await db.query(t, columns: ['id', 'sync_id', 'updated_at']);
      for (final f in filas) {
        final sinId = (f['sync_id'] as String?)?.isNotEmpty != true;
        final sinFecha = ((f['updated_at'] as num?) ?? 0) == 0;
        if (sinId || sinFecha) {
          await db.update(t,
              {if (sinId) 'sync_id': uuid(), if (sinFecha) 'updated_at': ahoraMs()},
              where: 'id = ?', whereArgs: [f['id']]);
        }
      }
    }
    await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_productos_sync ON productos(sync_id)');
    await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_categorias_sync ON categorias(sync_id)');

    // Más tablas sincronizadas: historial (ventas, reinversiones y su detalle, lo de la pensión)
    // y los retiros de ganancias. Mismo esquema (sync_id + updated_at); casi todas son de solo
    // agregar (no se editan), salvo reinversiones y las compras de la pensión.
    for (final t in [
      'ventas', 'reinversiones', 'reinversiones_detalle', 'pension_ventas', 'pension_compras', 'ganancias_recogidas'
    ]) {
      final cols = await db.rawQuery('PRAGMA table_info($t)');
      final nombres = {for (final c in cols) c['name']};
      if (!nombres.contains('sync_id')) await db.execute('ALTER TABLE $t ADD COLUMN sync_id TEXT');
      if (!nombres.contains('updated_at')) {
        await db.execute('ALTER TABLE $t ADD COLUMN updated_at INTEGER NOT NULL DEFAULT 0');
      }
    }
    // producto_sync_id / reinversion_sync_id: referencia estable (no el id local, que no coincide
    // entre equipos) a un producto o a una reinversión, para re-vincular estos datos al llegar.
    final cvent = await db.rawQuery('PRAGMA table_info(ventas)');
    if (!cvent.any((c) => c['name'] == 'producto_sync_id')) {
      await db.execute('ALTER TABLE ventas ADD COLUMN producto_sync_id TEXT');
    }
    final cdet = await db.rawQuery('PRAGMA table_info(reinversiones_detalle)');
    if (!cdet.any((c) => c['name'] == 'producto_sync_id')) {
      await db.execute('ALTER TABLE reinversiones_detalle ADD COLUMN producto_sync_id TEXT');
    }
    if (!cdet.any((c) => c['name'] == 'reinversion_sync_id')) {
      await db.execute('ALTER TABLE reinversiones_detalle ADD COLUMN reinversion_sync_id TEXT');
    }
    // Rellena lo que falte en filas que ya existían.
    for (final t in ['ventas', 'reinversiones', 'pension_ventas', 'pension_compras', 'ganancias_recogidas']) {
      final filas = await db.query(t, columns: ['id', 'sync_id', 'updated_at']);
      for (final f in filas) {
        final sinId = (f['sync_id'] as String?)?.isNotEmpty != true;
        final sinFecha = ((f['updated_at'] as num?) ?? 0) == 0;
        if (sinId || sinFecha) {
          await db.update(t, {if (sinId) 'sync_id': uuid(), if (sinFecha) 'updated_at': ahoraMs()},
              where: 'id = ?', whereArgs: [f['id']]);
        }
      }
    }
    final ventasSinRef = await db.rawQuery(
        "SELECT v.id, p.sync_id AS psync FROM ventas v LEFT JOIN productos p ON p.id = v.id_producto "
        "WHERE v.producto_sync_id IS NULL OR v.producto_sync_id = ''");
    for (final f in ventasSinRef) {
      await db.update('ventas', {'producto_sync_id': f['psync']}, where: 'id = ?', whereArgs: [f['id']]);
    }
    final detFilas = await db.rawQuery(
        "SELECT d.id, d.sync_id, d.updated_at, d.producto_sync_id, d.reinversion_sync_id, "
        "p.sync_id AS psync, r.sync_id AS rsync "
        "FROM reinversiones_detalle d LEFT JOIN productos p ON p.id = d.producto_id "
        "LEFT JOIN reinversiones r ON r.id = d.reinversion_id");
    for (final f in detFilas) {
      final sinId = (f['sync_id'] as String?)?.isNotEmpty != true;
      final sinFecha = ((f['updated_at'] as num?) ?? 0) == 0;
      final sinProd = (f['producto_sync_id'] as String?)?.isNotEmpty != true;
      final sinRein = (f['reinversion_sync_id'] as String?)?.isNotEmpty != true;
      if (sinId || sinFecha || sinProd || sinRein) {
        await db.update('reinversiones_detalle', {
          if (sinId) 'sync_id': uuid(),
          if (sinFecha) 'updated_at': ahoraMs(),
          if (sinProd) 'producto_sync_id': f['psync'],
          if (sinRein) 'reinversion_sync_id': f['rsync'],
        }, where: 'id = ?', whereArgs: [f['id']]);
      }
    }
    for (final s in const [
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_ventas_sync ON ventas(sync_id)',
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_reinversiones_sync ON reinversiones(sync_id)',
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_reinv_det_sync ON reinversiones_detalle(sync_id)',
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_pension_ventas_sync ON pension_ventas(sync_id)',
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_pension_compras_sync ON pension_compras(sync_id)',
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_ganancias_sync ON ganancias_recogidas(sync_id)',
    ]) {
      await db.execute(s);
    }

    // Reinversión editable: recordar stock/costo antes de cada reposición para poder deshacerla al editar.
    final crein = await db.rawQuery('PRAGMA table_info(reinversiones_detalle)');
    // Categoría sincronizada por id estable (además del id local de la tabla `categorias`).
    final cprod2 = await db.rawQuery('PRAGMA table_info(productos)');
    if (!cprod2.any((c) => c['name'] == 'categoria_sync_id')) {
      await db.execute('ALTER TABLE productos ADD COLUMN categoria_sync_id TEXT');
    }

    final nrein = {for (final c in crein) c['name']};
    if (!nrein.contains('stock_antes')) await db.execute('ALTER TABLE reinversiones_detalle ADD COLUMN stock_antes INTEGER');
    if (!nrein.contains('capital_antes')) await db.execute('ALTER TABLE reinversiones_detalle ADD COLUMN capital_antes REAL');

    // Limpieza (una sola vez): líneas de reinversión que ya se habían borrado al editar pero que la
    // sincronización volvió a traer (por eso una reinversión aparecía con "dos productos"). Solo se quitan
    // las filas cuyo sync_id tiene lápida; no se toca el stock ni ningún otro dato.
    final limpiada = await db.query('config', where: 'clave = ?', whereArgs: ['limpieza_detalle_lapidas']);
    if (limpiada.isEmpty) {
      await db.execute("DELETE FROM reinversiones_detalle WHERE sync_id IN "
          "(SELECT sync_id FROM sync_tombstones WHERE tabla = 'reinversiones_detalle')");
      await db.insert('config', {'clave': 'limpieza_detalle_lapidas', 'valor': '1'},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    // Índices: aceleran las consultas por tienda y fecha (ventas del día, historial, resumen, avisos)
    // y el borrado de productos (con foreign_keys ON SQLite revisa ventas y reinversiones_detalle).
    for (final s in const [
      'CREATE INDEX IF NOT EXISTS idx_productos_tienda ON productos(tienda)',
      'CREATE INDEX IF NOT EXISTS idx_ventas_tienda_fecha ON ventas(tienda, fecha)',
      'CREATE INDEX IF NOT EXISTS idx_ventas_fecha ON ventas(fecha)',
      'CREATE INDEX IF NOT EXISTS idx_ventas_producto ON ventas(id_producto)',
      'CREATE INDEX IF NOT EXISTS idx_reinv_tienda_fecha ON reinversiones(tienda, fecha)',
      'CREATE INDEX IF NOT EXISTS idx_reinv_det_reinv ON reinversiones_detalle(reinversion_id)',
      'CREATE INDEX IF NOT EXISTS idx_reinv_det_prod ON reinversiones_detalle(producto_id)',
      'CREATE INDEX IF NOT EXISTS idx_pension_ventas_fecha ON pension_ventas(fecha)',
      'CREATE INDEX IF NOT EXISTS idx_pension_compras_fecha ON pension_compras(fecha)',
      'CREATE INDEX IF NOT EXISTS idx_retiros_tienda_fecha ON ganancias_recogidas(tienda, fecha)',
    ]) {
      await db.execute(s);
    }
  }

  // ---------- Ajustes (clave/valor) ----------
  static Future<String?> getConfig(String clave) async {
    final r = await (await get()).query('config', where: 'clave = ?', whereArgs: [clave]);
    return r.isEmpty ? null : r.first['valor'] as String?;
  }

  static Future<void> setConfig(String clave, String valor) async =>
      (await get()).insert('config', {'clave': clave, 'valor': valor},
          conflictAlgorithm: ConflictAlgorithm.replace);

  // ---------- Productos ----------
  /// Productos de una tienda. Sin [tienda] devuelve los de todas (lo usan los avisos).
  static Future<List<Map<String, Object?>>> productos([String? tienda]) async =>
      (await _conCategorias()).query('productos',
          where: tienda == null ? 'servicio = 0' : 'tienda = ? AND servicio = 0',
          whereArgs: tienda == null ? null : [tienda],
          orderBy: 'id');

  /// Id del producto de servicio de una tienda ("Imp/fotocopias"); lo crea la primera vez.
  /// Sirve para guardar en `ventas` un monto libre sin tocar el stock ni el inventario.
  static Future<int> servicioId(String tienda, {String nombre = 'Imp/fotocopias'}) async {
    final db = await _conCategorias();
    final r = await db.query('productos',
        columns: ['id'], where: 'tienda = ? AND servicio = 1 AND nombre = ?', whereArgs: [tienda, nombre]);
    if (r.isNotEmpty) return r.first['id'] as int;
    return db.insert('productos', {
      'nombre': nombre,
      'imagen': '',
      'stock': 0,
      'precio_venta': 0.0,
      'precio_capital': 0.0,
      'tienda': tienda,
      'servicio': 1,
      'sync_id': uuid(),
      'updated_at': ahoraMs(),
    });
  }

  /// Crea (o actualiza si se da [id]) un producto y devuelve su id.
  /// Al crear, el producto queda en la [tienda] indicada.
  static Future<int> guardarProducto(Map<String, Object?> p, {int? id, String tienda = 'licoreria'}) async {
    final db = await get();
    final int res;
    final ahora = ahoraMs();
    if (id == null) {
      res = await db.insert('productos', {
        ...p, 'imagen': '', 'tienda': tienda, 'sync_id': uuid(), 'updated_at': ahora,
      });
    } else {
      await db.update('productos', {...p, 'updated_at': ahora}, where: 'id = ?', whereArgs: [id]);
      res = id;
    }
    _cambio();
    return res;
  }

  /// Guarda el nombre del archivo de la foto ('' = sin foto).
  static Future<void> guardarImagen(int id, String nombre) async {
    await (await get()).update('productos', {'imagen': nombre, 'updated_at': ahoraMs()},
        where: 'id = ?', whereArgs: [id]);
    _cambio();
  }

  static Future<void> eliminarProducto(int id) async {
    final db = await get();
    await db.transaction((txn) async {
      final r = await txn.query('productos', columns: ['sync_id'], where: 'id = ?', whereArgs: [id]);
      if (r.isNotEmpty) {
        final syncId = r.first['sync_id'] as String?;
        if (syncId != null && syncId.isNotEmpty) {
          await txn.insert('sync_tombstones', {'tabla': 'productos', 'sync_id': syncId, 'updated_at': ahoraMs()},
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      await txn.delete('productos', where: 'id = ?', whereArgs: [id]);
    });
    _cambio();
  }

  // ---------- Categorías ----------
  /// Base lista para usar categorías. Con la base ya abierta (p. ej. tras un hot reload) onOpen no se
  /// vuelve a ejecutar, así que aquí se asegura una sola vez que la tabla y la columna existan.
  static Future<Database> _conCategorias() async {
    final db = await get();
    try {
      await (_prepCategoriasTienda ??= _migrar(db));
    } catch (_) {
      _prepCategoriasTienda = null; // si falla, se reintenta la próxima vez
      rethrow;
    }
    return db;
  }

  /// Categorías de una tienda (cada tienda tiene las suyas). Sin [tienda] devuelve las de todas.
  static Future<List<Map<String, Object?>>> categorias([String? tienda]) async =>
      (await _conCategorias()).query('categorias',
          where: tienda == null ? null : 'tienda = ?',
          whereArgs: tienda == null ? null : [tienda],
          orderBy: 'id');

  /// Crea una categoría en una tienda. Lanza [Exception] si el nombre está vacío o ya existe en ella.
  static Future<void> agregarCategoria(String nombre, String tienda) async {
    final n = nombre.trim();
    if (n.isEmpty) throw Exception('Escribe el nombre de la categoría');
    final db = await _conCategorias();
    final ya = await db.query('categorias', where: 'nombre = ? AND tienda = ?', whereArgs: [n, tienda]);
    if (ya.isNotEmpty) throw Exception('Esa categoría ya existe');
    await db.insert('categorias', {
      'nombre': n, 'tienda': tienda, 'sync_id': uuid(), 'updated_at': ahoraMs(),
    });
    _cambio();
  }

  // ---------- Ventas (licorería y librería) ----------
  static Future<List<Map<String, Object?>>> vendedores() async =>
      (await get()).query('usuarios',
          columns: ['id', 'nombre'], where: 'estado = 1', orderBy: 'id');

  /// Registra una venta de varios productos y descuenta el stock en una sola transacción.
  /// Cada línea: {id_producto, cantidad, precio_unitario}. Si algo falla no se guarda nada.
  /// Lanza [Exception] con un mensaje legible si no hay stock suficiente.
  /// La librería usa lo mismo para guardar su conteo del día (una línea por producto).
  static Future<void> registrarVentas({
    required int idVendedor,
    required List<Map<String, Object?>> lineas,
    String tienda = 'licoreria',
    String pago = 'efectivo',
  }) async {
    final db = await get();
    // Misma fecha/hora para todas las líneas: forman una sola venta.
    final fecha = _ahora();
    await db.transaction((txn) async {
      for (final l in lineas) {
        final id = l['id_producto'] as int;
        final cantidad = l['cantidad'] as int;
        final precio = (l['precio_unitario'] as num).toDouble();

        final r = await txn.query('productos',
            columns: ['nombre', 'stock', 'precio_capital', 'servicio', 'sync_id'], where: 'id = ?', whereArgs: [id]);
        if (r.isEmpty) throw Exception('Un producto de la venta ya no existe');
        final esServicio = ((r.first['servicio'] as num?) ?? 0) == 1; // sin stock que controlar
        final stock = (r.first['stock'] as num?)?.toInt() ?? 0;
        final capital = (r.first['precio_capital'] as num?)?.toDouble() ?? 0;
        if (!esServicio && cantidad > stock) {
          throw Exception('Stock insuficiente de "${r.first['nombre']}" (disponibles: $stock)');
        }

        await txn.insert('ventas', {
          'id_producto': id,
          'id_vendedor': idVendedor,
          'cantidad': cantidad,
          'precio_unitario': precio,
          'precio_capital_unitario': capital,
          'total': precio * cantidad,
          'ganancia': (precio - capital) * cantidad,
          'fecha': fecha,
          'tienda': tienda,
          'pago': pago,
          'sync_id': uuid(),
          'updated_at': ahoraMs(),
          'producto_sync_id': r.first['sync_id'],
        });
        if (!esServicio) {
          await txn.update('productos', {'stock': stock - cantidad, 'updated_at': ahoraMs()},
              where: 'id = ?', whereArgs: [id]);
        }
      }
    });
    _cambio();
  }

  /// Unidades vendidas hoy por producto (id → cantidad) en una tienda.
  static Future<Map<int, int>> vendidoHoy(String tienda) async {
    final r = await (await get()).rawQuery(
        '''SELECT id_producto, SUM(cantidad) AS n FROM ventas
           WHERE tienda = ? AND fecha >= ? AND fecha < ? GROUP BY id_producto''',
        [tienda, _hoy(), _manana()]);
    return {for (final f in r) f['id_producto'] as int: (f['n'] as num).toInt()};
  }

  // ---------- Pensión: almuerzos y platos adicionales ----------
  static const precioAlmuerzoInicial = 15.0;
  static const precioAdicionalInicial = 8.0;

  /// (precio del almuerzo, precio del plato adicional).
  static Future<(double, double)> pensionPrecios() async {
    final a = double.tryParse(await getConfig('pension_precio_almuerzo') ?? '') ?? precioAlmuerzoInicial;
    final b = double.tryParse(await getConfig('pension_precio_adicional') ?? '') ?? precioAdicionalInicial;
    return (a, b);
  }

  static Future<void> guardarPreciosPension(double almuerzo, double adicional) async {
    await setConfig('pension_precio_almuerzo', '$almuerzo');
    await setConfig('pension_precio_adicional', '$adicional');
  }

  static Future<void> guardarPrecioAlmuerzo(double almuerzo) async {
    await setConfig('pension_precio_almuerzo', '$almuerzo');
    _cambio(); // para que la pantalla de la pensión se actualice si se editó desde Ajustes
  }

  /// Capital (lo que cuesta preparar) de un almuerzo completo.
  static Future<double> pensionCapitalAlmuerzo() async =>
      double.tryParse(await getConfig('pension_capital_almuerzo') ?? '') ?? 0;

  static Future<void> guardarCapitalAlmuerzo(double capital) async {
    await setConfig('pension_capital_almuerzo', '$capital');
    _cambio();
  }

  /// Base lista para la pensión: la pensión tiene su propia tabla (`pension_ventas`) y si le faltan
  /// columnas (base abierta antes de añadirlas, p. ej. tras una recarga en caliente) se crean aquí.
  static Future<Database> _conPension() async {
    final db = await get();
    final cols = await db.rawQuery('PRAGMA table_info(pension_ventas)');
    final tiene = {for (final c in cols) c['name']};
    if (!tiene.contains('detalle')) {
      await db.execute('ALTER TABLE pension_ventas ADD COLUMN detalle TEXT');
    }
    if (!tiene.contains('pago')) {
      await db.execute("ALTER TABLE pension_ventas ADD COLUMN pago TEXT NOT NULL DEFAULT 'efectivo'");
    }
    if (!tiene.contains('capital')) {
      await db.execute('ALTER TABLE pension_ventas ADD COLUMN capital REAL NOT NULL DEFAULT 0');
    }
    return db;
  }

  /// Registra una venta de la pensión: almuerzos a precio fijo más platos adicionales y bebidas.
  /// Cada extra: {nombre, cantidad, precio}. El stock no se descuenta (la pensión no lo controla).
  static Future<void> registrarPension({
    required int almuerzos,
    required double precioAlmuerzo,
    double capitalAlmuerzo = 0,
    String pago = 'efectivo',
    List<Map<String, Object?>> extras = const [],
  }) async {
    final adicionales = extras.fold<int>(0, (s, e) => s + (e['cantidad'] as int));
    final totalExtras =
        extras.fold<double>(0, (s, e) => s + (e['cantidad'] as int) * (e['precio'] as num).toDouble());
    await (await _conPension()).insert('pension_ventas', {
      'fecha': _ahora(),
      'almuerzos': almuerzos,
      'adicionales': adicionales,
      'precio_almuerzo': precioAlmuerzo,
      'precio_adicional': adicionales == 0 ? 0.0 : totalExtras / adicionales, // promedio
      'total': almuerzos * precioAlmuerzo + totalExtras,
      'detalle': extras.isEmpty ? null : jsonEncode(extras),
      'pago': pago,
      // Capital total: almuerzos + cada plato extra (su 'capital' unitario por la cantidad).
      'capital': almuerzos * capitalAlmuerzo +
          extras.fold<double>(
              0, (s, e) => s + (e['cantidad'] as int) * ((e['capital'] as num?) ?? 0).toDouble()),
      'sync_id': uuid(),
      'updated_at': ahoraMs(),
    });
    _cambio();
  }

  /// Registros de la pensión de hoy (el más nuevo primero).
  static Future<List<Map<String, Object?>>> pensionDelDia() async => (await get()).query(
      'pension_ventas',
      where: 'fecha >= ? AND fecha < ?',
      whereArgs: [_hoy(), _manana()],
      orderBy: 'id DESC');

  static Future<void> eliminarPension(int id) async {
    final db = await get();
    await db.transaction((txn) async {
      final r = await txn.query('pension_ventas', columns: ['sync_id'], where: 'id = ?', whereArgs: [id]);
      if (r.isNotEmpty) {
        final syncId = r.first['sync_id'] as String?;
        if (syncId != null && syncId.isNotEmpty) {
          await txn.insert('sync_tombstones', {'tabla': 'pension_ventas', 'sync_id': syncId, 'updated_at': ahoraMs()},
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      await txn.delete('pension_ventas', where: 'id = ?', whereArgs: [id]);
    });
    _cambio();
  }

  // ---------- Pensión: reinversión (compras anotadas) ----------
  /// Anota lo que se compró (papa, cebolla...) y el precio al que se compró.
  static Future<void> anotarCompraPension(String producto, double precio) async {
    await (await get()).insert('pension_compras', {
      'fecha': _ahora(), 'producto': producto.trim(), 'precio': precio,
      'sync_id': uuid(), 'updated_at': ahoraMs(),
    });
    _cambio();
  }

  /// Registra de una vez las compras anotadas (con el mismo momento para todas) en una sola transacción.
  /// Cada compra: {producto, precio}.
  static Future<void> registrarComprasPension(List<Map<String, Object?>> compras) async {
    final db = await get();
    final fecha = _ahora();
    await db.transaction((txn) async {
      for (final c in compras) {
        await txn.insert('pension_compras', {
          'fecha': fecha,
          'producto': (c['producto'] as String).trim(),
          'precio': (c['precio'] as num).toDouble(),
          'sync_id': uuid(),
          'updated_at': ahoraMs(),
        });
      }
    });
    _cambio();
  }

  /// Las compras anotadas, la más nueva primero. Con [desde] (AAAA-MM-DD hh:mm:ss) solo las de esa fecha en adelante.
  static Future<List<Map<String, Object?>>> comprasPension([String? desde]) async =>
      (await get()).query('pension_compras',
          where: desde == null ? null : 'fecha >= ?',
          whereArgs: desde == null ? null : [desde],
          orderBy: 'fecha DESC, id DESC');

  static Future<void> eliminarCompraPension(int id) async {
    final db = await get();
    await db.transaction((txn) async {
      final r = await txn.query('pension_compras', columns: ['sync_id'], where: 'id = ?', whereArgs: [id]);
      if (r.isNotEmpty) {
        final syncId = r.first['sync_id'] as String?;
        if (syncId != null && syncId.isNotEmpty) {
          await txn.insert('sync_tombstones', {'tabla': 'pension_compras', 'sync_id': syncId, 'updated_at': ahoraMs()},
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      await txn.delete('pension_compras', where: 'id = ?', whereArgs: [id]);
    });
    _cambio();
  }

  // ---------- Reposición de inventario ----------
  /// Costo promedio ponderado: mezcla el stock que ya hay (a su costo) con lo que se compra.
  static double costoPromedio(int stock, double costo, int cantidad, double precio) {
    final c = (stock * costo + cantidad * precio) / (stock + cantidad);
    return (c * 100).round() / 100;
  }

  /// Registra una reposición (reinversión) en una sola transacción:
  /// guarda cabecera + detalle, sube el stock, recalcula `precio_capital` con el promedio
  /// ponderado y actualiza `precio_venta` (el precio del listado).
  /// Cada línea: {producto_id, cantidad, costo_total (lo pagado por todas las unidades), precio_venta (nuevo)}.
  /// El precio por unidad se calcula como costo_total ÷ cantidad.
  /// Si un producto aparece en varias líneas se procesan en orden, acumulando el promedio.
  static Future<void> registrarReinversion({
    required int idUsuario,
    required String observacion,
    required List<Map<String, Object?>> lineas,
    String tienda = 'licoreria',
  }) async {
    final db = await get();
    final fecha = _ahora();
    final monto = lineas.fold<double>(0, (s, l) => s + (l['costo_total'] as num).toDouble());

    final reinSyncId = uuid();
    await db.transaction((txn) async {
      final idRein = await txn.insert('reinversiones', {
        'monto': monto,
        'observacion': observacion,
        'id_usuario': idUsuario,
        'fecha': fecha,
        'tienda': tienda,
        'sync_id': reinSyncId,
        'updated_at': ahoraMs(),
      });
      for (final l in lineas) {
        final id = l['producto_id'] as int;
        final cantidad = l['cantidad'] as int;
        final total = (l['costo_total'] as num).toDouble();
        final precio = total / cantidad; // por unidad
        final venta = (l['precio_venta'] as num).toDouble();

        final r = await txn.query('productos',
            columns: ['stock', 'precio_capital', 'sync_id'], where: 'id = ?', whereArgs: [id]);
        if (r.isEmpty) throw Exception('Un producto de la reposición ya no existe');
        final stock = (r.first['stock'] as num?)?.toInt() ?? 0;
        final capital = (r.first['precio_capital'] as num?)?.toDouble() ?? 0;

        await txn.insert('reinversiones_detalle', {
          'reinversion_id': idRein,
          'producto_id': id,
          'cantidad': cantidad,
          'precio_unitario': precio,
          'subtotal': total,
          'stock_antes': stock, // stock y costo previos: permiten deshacer al editar la reinversión
          'capital_antes': capital,
          'sync_id': uuid(),
          'updated_at': ahoraMs(),
          'producto_sync_id': r.first['sync_id'],
          'reinversion_sync_id': reinSyncId,
        });
        await txn.update(
          'productos',
          {
            'stock': stock + cantidad,
            'precio_capital': costoPromedio(stock, capital, cantidad, precio),
            'precio_venta': venta,
            'updated_at': ahoraMs(),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    });
    _cambio();
  }

  // ---------- Avisos ----------
  /// Días completos desde la última venta (null si nunca hubo ventas).
  static Future<int?> diasSinVender() async {
    final r = await (await get()).rawQuery('SELECT MAX(fecha) AS f FROM ventas');
    final f = r.first['f'] as String?;
    if (f == null) return null;
    final ultima = DateTime.parse(f.replaceFirst(' ', 'T'));
    final hoy = DateTime.now();
    return DateTime(hoy.year, hoy.month, hoy.day)
        .difference(DateTime(ultima.year, ultima.month, ultima.day))
        .inDays;
  }

  static Future<Map<String, String>> avisosGuardados(String prefijo) async {
    final r = await (await get())
        .query('avisos_enviados', where: "clave LIKE ?", whereArgs: ['$prefijo%']);
    return {for (final f in r) f['clave'] as String: f['valor'] as String};
  }

  static Future<void> guardarAviso(String clave, String valor) async =>
      (await get()).insert('avisos_enviados', {'clave': clave, 'valor': valor},
          conflictAlgorithm: ConflictAlgorithm.replace);

  static Future<void> borrarAviso(String clave) async =>
      (await get()).delete('avisos_enviados', where: 'clave = ?', whereArgs: [clave]);

  // ---------- Borrar registros ----------
  /// Borra los registros elegidos (de todas las tiendas) y reinicia sus contadores de id.
  /// Los productos y los vendedores nunca se tocan (ni el stock).
  ///  - [ventas]: tabla `ventas` y las ventas de la pensión.
  ///  - [reinversiones]: `reinversiones` y su detalle.
  ///  - [movimientos]: `ganancias_recogidas`.
  static Future<void> borrarRegistros({
    bool ventas = false,
    bool reinversiones = false,
    bool movimientos = false,
  }) async {
    final tablas = [
      if (ventas) ...['ventas', 'pension_ventas'],
      if (reinversiones) ...['reinversiones_detalle', 'reinversiones', 'pension_compras'], // detalle primero
      if (movimientos) 'ganancias_recogidas',
    ];
    if (tablas.isEmpty) return;
    final db = await get();
    await db.transaction((txn) async {
      // Lápidas: así el borrado también se propaga a los demás equipos sincronizados.
      final momento = ahoraMs();
      for (final t in tablas) {
        final filas = await txn.query(t, columns: ['sync_id']);
        for (final f in filas) {
          final syncId = f['sync_id'] as String?;
          if (syncId != null && syncId.isNotEmpty) {
            await txn.insert('sync_tombstones', {'tabla': t, 'sync_id': syncId, 'updated_at': momento},
                conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
        await txn.delete(t);
      }
      final seq = await txn.rawQuery("SELECT name FROM sqlite_master WHERE name = 'sqlite_sequence'");
      if (seq.isNotEmpty) {
        await txn.delete('sqlite_sequence',
            where: 'name IN (${List.filled(tablas.length, '?').join(',')})', whereArgs: tablas);
      }
    });
    _cambio();
  }

  // ---------- Retiro de ganancias ----------
  /// Ganancia bruta generada por una tienda desde siempre (antes de restar lo ya retirado).
  /// Licorería/librería: suma de `ventas.ganancia`. Pensión: total vendido − capital de lo vendido.
  static Future<double> _gananciaGenerada(String tienda) async {
    final db = await get();
    if (tienda == 'pension') {
      await _conPension();
      final r = await db.rawQuery(
          'SELECT COALESCE(SUM(total), 0) AS vt, COALESCE(SUM(capital), 0) AS ct FROM pension_ventas');
      return ((r.first['vt'] as num?)?.toDouble() ?? 0) - ((r.first['ct'] as num?)?.toDouble() ?? 0);
    }
    final r = await db.rawQuery(
        'SELECT COALESCE(SUM(ganancia), 0) AS g FROM ventas WHERE tienda = ?', [tienda]);
    return (r.first['g'] as num?)?.toDouble() ?? 0;
  }

  /// Total ya retirado de una tienda (todo lo registrado en `ganancias_recogidas`).
  static Future<double> totalRetirado(String tienda) async {
    final r = await (await get()).rawQuery(
        'SELECT COALESCE(SUM(monto), 0) AS t FROM ganancias_recogidas WHERE tienda = ?', [tienda]);
    return (r.first['t'] as num?)?.toDouble() ?? 0;
  }

  /// Ganancia neta disponible de una tienda: toda la ganancia generada menos lo que ya se retiró.
  /// Es lo que se muestra en la tarjeta del Historial y el tope para un nuevo retiro.
  /// Nunca devuelve un número negativo (se muestra 0); el valor real, para diagnosticar, está en
  /// [diagnosticoHistorial].
  static Future<double> gananciaNetaDisponible(String tienda) async {
    final neta = (await _gananciaGenerada(tienda)) - (await totalRetirado(tienda));
    return neta < 0 ? 0 : neta;
  }

  /// DIAGNÓSTICO TEMPORAL (solo lectura): explica por qué la ganancia neta sale negativa y detecta
  /// líneas de reinversión repetidas. Se puede quitar cuando los dos errores estén resueltos.
  static Future<Map<String, Object?>> diagnosticoHistorial(String tienda) async {
    final db = await get();
    final generada = await _gananciaGenerada(tienda);
    final retirado = await totalRetirado(tienda);
    final v = await db.rawQuery(
        '''SELECT COUNT(*) AS n,
                  COALESCE(SUM(CASE WHEN ganancia < 0 THEN 1 ELSE 0 END), 0) AS neg,
                  COALESCE(SUM(CASE WHEN ganancia < 0 THEN ganancia ELSE 0 END), 0) AS negsum
           FROM ventas WHERE tienda = ?''',
        [tienda]);
    final retiros = await db.rawQuery('SELECT COUNT(*) AS n FROM ganancias_recogidas WHERE tienda = ?', [tienda]);
    final dup = await db.rawQuery(
        '''SELECT d.reinversion_id AS rid, COALESCE(p.nombre, 'Producto eliminado') AS producto, COUNT(*) AS n
           FROM reinversiones_detalle d
           JOIN reinversiones r ON r.id = d.reinversion_id
           LEFT JOIN productos p ON p.id = d.producto_id
           WHERE r.tienda = ?
           GROUP BY d.reinversion_id, d.producto_id HAVING COUNT(*) > 1''',
        [tienda]);
    final conLapida = await db.rawQuery(
        '''SELECT COUNT(*) AS n FROM reinversiones_detalle d
           JOIN reinversiones r ON r.id = d.reinversion_id
           JOIN sync_tombstones t ON t.tabla = 'reinversiones_detalle' AND t.sync_id = d.sync_id
           WHERE r.tienda = ?''',
        [tienda]);
    Future<int> repetidas(String sql) async =>
        ((await db.rawQuery(sql, [tienda])).first['d'] as num?)?.toInt() ?? 0;
    final dupVentas = await repetidas(
        '''SELECT COALESCE(SUM(n - 1), 0) AS d FROM (SELECT COUNT(*) AS n FROM ventas WHERE tienda = ?
           GROUP BY COALESCE(producto_sync_id, ''), fecha, cantidad, total HAVING COUNT(*) > 1)''');
    final dupRetiros = await repetidas(
        '''SELECT COALESCE(SUM(n - 1), 0) AS d FROM (SELECT COUNT(*) AS n FROM ganancias_recogidas WHERE tienda = ?
           GROUP BY fecha, monto, COALESCE(nota, '') HAVING COUNT(*) > 1)''');
    final dupReinv = await repetidas(
        '''SELECT COALESCE(SUM(n - 1), 0) AS d FROM (SELECT COUNT(*) AS n FROM reinversiones WHERE tienda = ?
           GROUP BY fecha, monto, COALESCE(observacion, '') HAVING COUNT(*) > 1)''');
    return {
      'dupVentas': dupVentas,
      'dupRetiros': dupRetiros,
      'dupReinversiones': dupReinv,
      'generada': generada,
      'retirado': retirado,
      'neta': generada - retirado,
      'ventas': (v.first['n'] as num?)?.toInt() ?? 0,
      'ventasNegativas': (v.first['neg'] as num?)?.toInt() ?? 0,
      'sumaNegativas': (v.first['negsum'] as num?)?.toDouble() ?? 0,
      'retiros': (retiros.first['n'] as num?)?.toInt() ?? 0,
      'repetidas': [for (final f in dup) 'Reinversión #${f['rid']}: ${f['producto']} ×${f['n']}'],
      'lineasConLapida': (conLapida.first['n'] as num?)?.toInt() ?? 0,
    };
  }

  /// Quita los registros repetidos de una tienda (misma fecha al segundo, mismo monto y mismo producto /
  /// nota), dejando el de menor sync_id: así todos los celulares conservan el mismo. Cada borrado deja
  /// lápida para que también se borre en los demás equipos. No toca el stock. Devuelve cuántos quitó.
  static Future<int> quitarDuplicados(String tienda) async {
    final db = await get();
    var n = 0;
    await db.transaction((txn) async {
      Future<void> lapida(String tabla, Object? syncId) async {
        if (syncId is String && syncId.isNotEmpty) {
          await txn.insert('sync_tombstones', {'tabla': tabla, 'sync_id': syncId, 'updated_at': ahoraMs()},
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }

      final ventas = await txn.rawQuery(
          '''SELECT v.id, v.sync_id FROM ventas v WHERE v.tienda = ? AND EXISTS (
               SELECT 1 FROM ventas w WHERE w.tienda = v.tienda AND w.fecha = v.fecha
                 AND w.cantidad = v.cantidad AND w.total = v.total
                 AND COALESCE(w.producto_sync_id, '') = COALESCE(v.producto_sync_id, '')
                 AND w.sync_id < v.sync_id)''',
          [tienda]);
      for (final f in ventas) {
        await lapida('ventas', f['sync_id']);
        await txn.delete('ventas', where: 'id = ?', whereArgs: [f['id']]);
        n++;
      }

      final retiros = await txn.rawQuery(
          '''SELECT g.id, g.sync_id FROM ganancias_recogidas g WHERE g.tienda = ? AND EXISTS (
               SELECT 1 FROM ganancias_recogidas w WHERE w.tienda = g.tienda AND w.fecha = g.fecha
                 AND w.monto = g.monto AND COALESCE(w.nota, '') = COALESCE(g.nota, '')
                 AND w.sync_id < g.sync_id)''',
          [tienda]);
      for (final f in retiros) {
        await lapida('ganancias_recogidas', f['sync_id']);
        await txn.delete('ganancias_recogidas', where: 'id = ?', whereArgs: [f['id']]);
        n++;
      }

      final reinv = await txn.rawQuery(
          '''SELECT r.id, r.sync_id FROM reinversiones r WHERE r.tienda = ? AND EXISTS (
               SELECT 1 FROM reinversiones w WHERE w.tienda = r.tienda AND w.fecha = r.fecha
                 AND w.monto = r.monto AND COALESCE(w.observacion, '') = COALESCE(r.observacion, '')
                 AND w.sync_id < r.sync_id)''',
          [tienda]);
      for (final f in reinv) {
        final detalle = await txn.query('reinversiones_detalle',
            columns: ['id', 'sync_id'], where: 'reinversion_id = ?', whereArgs: [f['id']]);
        for (final d in detalle) {
          await lapida('reinversiones_detalle', d['sync_id']);
        }
        await txn.delete('reinversiones_detalle', where: 'reinversion_id = ?', whereArgs: [f['id']]);
        await lapida('reinversiones', f['sync_id']);
        await txn.delete('reinversiones', where: 'id = ?', whereArgs: [f['id']]);
        n++;
      }
    });
    if (n > 0) _cambio();
    return n;
  }

  /// Registra un retiro de ganancias (se descuenta de [gananciaNetaDisponible]).
  static Future<void> registrarRetiroGanancia(String tienda, double monto, {String? nota}) async {
    await (await get()).insert('ganancias_recogidas', {
      'tienda': tienda,
      'fecha': _ahora(),
      'monto': monto,
      'nota': nota == null || nota.trim().isEmpty ? null : nota.trim(),
      'sync_id': uuid(),
      'updated_at': ahoraMs(),
    });
    _cambio();
  }

  /// Retiros de ganancias de una tienda, el más nuevo primero.
  /// Con [desde] (AAAA-MM-DD hh:mm:ss) solo los de esa fecha en adelante (los usa el historial).
  static Future<List<Map<String, Object?>>> retirosGanancia(String tienda, [String? desde]) async =>
      (await get()).query('ganancias_recogidas',
          where: desde == null ? 'tienda = ?' : 'tienda = ? AND fecha >= ?',
          whereArgs: desde == null ? [tienda] : [tienda, desde],
          orderBy: 'fecha DESC, id DESC');

  // ---------- Historial (solo lectura) ----------
  /// Tablas del historial. 'Ventas' filtra por [tienda]; 'Pension' es la tabla de la pensión.
  /// Con [desde] (AAAA-MM-DD hh:mm:ss) solo trae los registros de esa fecha en adelante.
  static Future<List<Map<String, Object?>>> tabla(String nombre,
      [String tienda = 'licoreria', String? desde]) async {
    final db = await get();
    switch (nombre) {
      case 'Pension':
        await _conPension(); // asegura las columnas nuevas (detalle)
        return db.rawQuery('''SELECT id, fecha, almuerzos, adicionales,
                                     precio_almuerzo, precio_adicional, total, detalle, pago
                              FROM pension_ventas
                              ${desde == null ? '' : 'WHERE fecha >= ?'}
                              ORDER BY fecha DESC, id DESC''', [if (desde != null) desde]);
      case 'Ventas':
      default:
        return db.rawQuery('''SELECT v.id, p.nombre AS producto, v.cantidad,
                                     v.precio_unitario, v.precio_capital_unitario, v.total, v.ganancia, v.pago, v.fecha
                              FROM ventas v
                              LEFT JOIN productos p ON p.id = v.id_producto
                              WHERE v.tienda = ?
                              ${desde == null ? '' : 'AND v.fecha >= ?'}
                              ORDER BY v.fecha DESC, v.id DESC''', [tienda, if (desde != null) desde]);
    }
  }

  /// true si la [tienda] tiene ventas o reinversiones anteriores a [desde] (AAAA-MM-DD hh:mm:ss).
  /// El historial lo usa para saber si debe ofrecer "Ver más".
  static Future<bool> hayRegistrosAntes(String tienda, String desde) async {
    final db = await get();
    final consultas = tienda == 'pension'
        ? [
            ('SELECT 1 FROM pension_ventas WHERE fecha < ? LIMIT 1', [desde]),
            ('SELECT 1 FROM pension_compras WHERE fecha < ? LIMIT 1', [desde]),
            ('SELECT 1 FROM ganancias_recogidas WHERE tienda = ? AND fecha < ? LIMIT 1', [tienda, desde]),
          ]
        : [
            ('SELECT 1 FROM ventas WHERE tienda = ? AND fecha < ? LIMIT 1', [tienda, desde]),
            ('SELECT 1 FROM reinversiones WHERE tienda = ? AND fecha < ? LIMIT 1', [tienda, desde]),
            ('SELECT 1 FROM ganancias_recogidas WHERE tienda = ? AND fecha < ? LIMIT 1', [tienda, desde]),
          ];
    for (final (sql, args) in consultas) {
      if ((await db.rawQuery(sql, args)).isNotEmpty) return true;
    }
    return false;
  }

  // ---------- Estadísticas ----------
  /// Todas las ventas de una tienda como líneas uniformes (una por producto vendido), para que la
  /// pantalla de estadísticas calcule todo igual en las tres tiendas. Claves de cada línea:
  /// fecha, venta (identifica el ticket), pid, producto, cantidad, total, ganancia, pago, servicio.
  /// En la pensión cada registro se separa en la línea "Almuerzo" y una línea por plato adicional.
  static Future<List<Map<String, Object?>>> lineasVenta(String tienda) async {
    final db = await get();
    if (tienda != 'pension') {
      return db.rawQuery('''SELECT v.fecha AS fecha, v.fecha AS venta, v.id_producto AS pid,
                                   COALESCE(p.nombre, 'Producto eliminado') AS producto,
                                   v.cantidad AS cantidad, v.total AS total, v.ganancia AS ganancia,
                                   v.pago AS pago, COALESCE(p.servicio, 0) AS servicio
                            FROM ventas v
                            LEFT JOIN productos p ON p.id = v.id_producto
                            WHERE v.tienda = ?
                            ORDER BY v.fecha''', [tienda]);
    }
    final filas = await (await _conPension()).query('pension_ventas', orderBy: 'fecha');
    final out = <Map<String, Object?>>[];
    for (final f in filas) {
      final fecha = f['fecha'] as String;
      final venta = 'p${f['id']}';
      final pago = (f['pago'] as String?) ?? 'efectivo';
      final alm = ((f['almuerzos'] as num?) ?? 0).toInt();
      final precioAlm = ((f['precio_almuerzo'] as num?) ?? 0).toDouble();
      final capTotal = ((f['capital'] as num?) ?? 0).toDouble();
      var capExtras = 0.0;
      final det = f['detalle'] as String?;
      if (det != null && det.isNotEmpty) {
        try {
          for (final e in jsonDecode(det) as List) {
            final m = Map<String, Object?>.from(e as Map);
            final nombre = '${m['nombre'] ?? 'Adicional'}';
            final cant = ((m['cantidad'] as num?) ?? 0).toInt();
            final precio = ((m['precio'] as num?) ?? 0).toDouble();
            final cap = ((m['capital'] as num?) ?? 0).toDouble() * cant;
            capExtras += cap;
            out.add({
              'fecha': fecha, 'venta': venta, 'pid': 'x:$nombre', 'producto': nombre,
              'cantidad': cant, 'total': precio * cant, 'ganancia': precio * cant - cap,
              'pago': pago, 'servicio': 0,
            });
          }
        } catch (_) {}
      }
      if (alm > 0) {
        out.add({
          'fecha': fecha, 'venta': venta, 'pid': 'x:Almuerzo', 'producto': 'Almuerzo',
          'cantidad': alm, 'total': alm * precioAlm, 'ganancia': alm * precioAlm - (capTotal - capExtras),
          'pago': pago, 'servicio': 0,
        });
      }
    }
    return out;
  }

  /// Historial de costos pagados (producto, precio por unidad, fecha), del más antiguo al más nuevo.
  /// Sirve para detectar subidas de precio en tus propias compras.
  static Future<List<Map<String, Object?>>> historialCostos(String tienda) async {
    final db = await get();
    if (tienda == 'pension') {
      return db.rawQuery('SELECT producto AS producto, precio AS precio, fecha AS fecha FROM pension_compras ORDER BY fecha, id');
    }
    return db.rawQuery('''SELECT COALESCE(p.nombre, 'Producto eliminado') AS producto,
                                 d.precio_unitario AS precio, r.fecha AS fecha
                          FROM reinversiones r
                          JOIN reinversiones_detalle d ON d.reinversion_id = r.id
                          LEFT JOIN productos p ON p.id = d.producto_id
                          WHERE r.tienda = ?
                          ORDER BY r.fecha, d.id''', [tienda]);
  }

  // ---------- Combos guardados ----------
  /// Combos de una tienda: cada uno {nombre, items (lista de nombres), precio}.
  static Future<List<Map<String, Object?>>> combos(String tienda) async {
    final v = await getConfig('combos_$tienda');
    if (v == null || v.isEmpty) return [];
    try {
      return [for (final e in jsonDecode(v) as List) Map<String, Object?>.from(e as Map)];
    } catch (_) {
      return [];
    }
  }

  static Future<void> guardarCombos(String tienda, List<Map<String, Object?>> lista) async {
    await setConfig('combos_$tienda', jsonEncode(lista));
    _cambio(); // para que el inventario muestre los combos al día
  }

  // ---------- Reinversiones (cabecera + detalle) ----------
  static Future<List<Map<String, Object?>>> reinversiones([String tienda = 'licoreria']) async =>
      (await get()).rawQuery(
          'SELECT id, monto, observacion, fecha FROM reinversiones WHERE tienda = ? ORDER BY fecha DESC, id DESC',
          [tienda]);

  static Future<List<Map<String, Object?>>> detalleReinversion(int id) async => (await get()).rawQuery(
      '''SELECT p.nombre AS producto, d.cantidad, d.precio_unitario, d.subtotal
         FROM reinversiones_detalle d
         LEFT JOIN productos p ON p.id = d.producto_id
         WHERE d.reinversion_id = ? ORDER BY d.id''',
      [id]);

  /// Cabecera de una reinversión (null si no existe).
  static Future<Map<String, Object?>?> reinversion(int id) async {
    final r = await (await get()).query('reinversiones', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  /// Líneas de una reinversión con id de producto (para editarla).
  static Future<List<Map<String, Object?>>> reinversionDetalle(int id) async => (await get()).rawQuery(
      '''SELECT d.id, d.producto_id, p.nombre AS producto, d.cantidad, d.precio_unitario, d.subtotal
         FROM reinversiones_detalle d LEFT JOIN productos p ON p.id = d.producto_id
         WHERE d.reinversion_id = ? ORDER BY d.id''', [id]);

  /// Edita una reinversión ya registrada (reposición): monto, observación, fecha y líneas.
  ///
  /// Revierte los efectos de la reinversión anterior sobre el inventario (stock, costo promedio
  /// y precio de venta) y aplica los nuevos. El stock se ajusta exactamente; el costo promedio
  /// se restaura a como estaba justo antes de esta reinversión y se recalcula. Cambios posteriores
  /// hechos después de esta reinversión no se vuelven a recalcular automáticamente.
  /// Cada línea: {producto_id, cantidad, costo_total, precio_venta}.
  static Future<void> editarReinversion(
    int id, {
    required double monto,
    required String observacion,
    required String fecha,
    required List<Map<String, Object?>> lineas,
  }) async {
    final db = await get();
    await db.transaction((txn) async {
      final cab = await txn.query('reinversiones', where: 'id = ?', whereArgs: [id]);
      if (cab.isEmpty) throw Exception('La reinversión ya no existe');
      final tienda = (cab.first['tienda'] as String?) ?? 'licoreria';

      final viejas = await txn.query('reinversiones_detalle', where: 'reinversion_id = ?', whereArgs: [id]);

      // Estado actual por producto (stock y costo).
      Future<({int stock, double capital, String? syncId})> estado(int pid) async {
        final r = await txn.query('productos', columns: ['stock', 'precio_capital', 'sync_id'], where: 'id = ?', whereArgs: [pid]);
        if (r.isEmpty) throw Exception('Un producto de la reinversión ya no existe');
        return (
          stock: (r.first['stock'] as num?)?.toInt() ?? 0,
          capital: (r.first['precio_capital'] as num?)?.toDouble() ?? 0,
          syncId: r.first['sync_id'] as String?,
        );
      }

      // 1) Revertir líneas viejas: quitar las unidades añadidas y restaurar el costo previo.
      final afectados = <int>{};
      // En orden inverso: si un producto tiene varias líneas, así queda el costo de antes de la primera.
      for (final v in viejas.reversed) {
        final pid = (v['producto_id'] as num?)?.toInt();
        if (pid == null) continue;
        final cant = (v['cantidad'] as num?)?.toInt() ?? 0;
        afectados.add(pid);
        final e = await estado(pid);
        final capitalAntes = (v['capital_antes'] as num?)?.toDouble();
        await txn.update('productos', {
          'stock': e.stock - cant,
          if (capitalAntes != null) 'precio_capital': capitalAntes,
          'updated_at': ahoraMs(),
        }, where: 'id = ?', whereArgs: [pid]);
      }

      // 2) Borrar líneas viejas (con lápida, para que el borrado también llegue a los demás equipos).
      for (final v in viejas) {
        final syncId = v['sync_id'] as String?;
        if (syncId != null && syncId.isNotEmpty) {
          await txn.insert('sync_tombstones', {'tabla': 'reinversiones_detalle', 'sync_id': syncId, 'updated_at': ahoraMs()},
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      await txn.delete('reinversiones_detalle', where: 'reinversion_id = ?', whereArgs: [id]);

      // 3) Aplicar líneas nuevas.
      for (final l in lineas) {
        final pid = (l['producto_id'] as num?)?.toInt();
        if (pid == null) throw Exception('Una línea no tiene producto');
        final cantidad = (l['cantidad'] as num?)?.toInt() ?? 0;
        if (cantidad < 1) throw Exception('La cantidad debe ser al menos 1');
        final total = (l['costo_total'] as num?)?.toDouble() ?? 0;
        final venta = (l['precio_venta'] as num?)?.toDouble() ?? 0;
        final precio = cantidad == 0 ? 0.0 : total / cantidad;
        final e = await estado(pid);
        // stock ya revertido arriba; sumamos la nueva cantidad
        final stockAntes = e.stock;
        final capitalAntes = e.capital;
        afectados.add(pid);
        await txn.insert('reinversiones_detalle', {
          'reinversion_id': id,
          'producto_id': pid,
          'cantidad': cantidad,
          'precio_unitario': precio,
          'subtotal': total,
          'stock_antes': stockAntes,
          'capital_antes': capitalAntes,
          'sync_id': uuid(),
          'updated_at': ahoraMs(),
          'producto_sync_id': e.syncId,
          'reinversion_sync_id': cab.first['sync_id'] as String?,
        });
        await txn.update('productos', {
          'stock': stockAntes + cantidad,
          'precio_capital': costoPromedio(stockAntes, capitalAntes, cantidad, precio),
          'precio_venta': venta,
          'updated_at': ahoraMs(),
        }, where: 'id = ?', whereArgs: [pid]);
      }

      // Si ya se vendieron unidades de esta reposición, el stock no puede quedar negativo.
      for (final pid in afectados) {
        final r = await txn.query('productos', columns: ['nombre', 'stock'], where: 'id = ?', whereArgs: [pid]);
        if (r.isNotEmpty && ((r.first['stock'] as num?)?.toInt() ?? 0) < 0) {
          throw Exception('El stock de "${r.first['nombre']}" quedaría negativo: ya se vendieron unidades de esta reposición');
        }
      }

      // 4) Cabecera (el monto se calcula desde las líneas para que siempre cuadre).
      await txn.update('reinversiones',
          {
            'monto': lineas.fold<double>(0, (s, l) => s + ((l['costo_total'] as num?)?.toDouble() ?? 0)),
            'observacion': observacion,
            'fecha': fecha,
            'tienda': tienda,
            'updated_at': ahoraMs(),
          },
          where: 'id = ?', whereArgs: [id]);
    });
    _cambio();
  }

  /// Edita una compra anotada de la reinversión de la pensión (no toca inventario ni stock).
  static Future<void> editarCompraPension(int id,
      {required String producto, required double precio, required String fecha}) async {
    await (await get()).update('pension_compras',
        {'producto': producto.trim(), 'precio': precio, 'fecha': fecha, 'updated_at': ahoraMs()},
        where: 'id = ?', whereArgs: [id]);
    _cambio();
  }

  /// Todas las líneas de reinversión de una tienda (producto, cantidad, precio y subtotal) con la fecha
  /// de su reinversión; las usa el historial para agruparlas por día.
  static Future<List<Map<String, Object?>>> reinversionesLineas([String tienda = 'licoreria', String? desde]) async =>
      (await get()).rawQuery(
          '''SELECT r.id AS reinversion_id, r.fecha, p.nombre AS producto, d.producto_id,
                    d.cantidad, d.precio_unitario, d.subtotal
             FROM reinversiones r
             JOIN reinversiones_detalle d ON d.reinversion_id = r.id
             LEFT JOIN productos p ON p.id = d.producto_id
             WHERE r.tienda = ?
             ${desde == null ? '' : 'AND r.fecha >= ?'}
             ORDER BY r.fecha DESC, r.id DESC, d.id''',
          [tienda, if (desde != null) desde]);

  /// Resumen de una tienda: lo vendido y lo reinvertido (hoy y en total). El neto es
  /// ventas − reinversión: lo que queda después de descontar lo que se vuelve a comprar.
  /// Claves: ventasHoy, gananciaHoy, reinvHoy, ventasTotal, reinvTotal.
  static Future<Map<String, double>> resumen(String tienda) async {
    final db = await get();
    final hoy = _hoy();
    final manana = _manana();
    double n(Object? v) => (v as num?)?.toDouble() ?? 0;

    if (tienda == 'pension') {
      await _conPension(); // asegura la columna capital
      final r = await db.rawQuery(
          '''SELECT COALESCE(SUM(CASE WHEN fecha >= ? AND fecha < ? THEN total END), 0) AS hoy,
                    COALESCE(SUM(CASE WHEN fecha >= ? AND fecha < ? THEN capital END), 0) AS caphoy,
                    COALESCE(SUM(total), 0) AS tot
             FROM pension_ventas''',
          [hoy, manana, hoy, manana]);
      final c = await db.rawQuery(
          '''SELECT COALESCE(SUM(CASE WHEN fecha >= ? AND fecha < ? THEN precio END), 0) AS hoy,
                    COALESCE(SUM(precio), 0) AS tot
             FROM pension_compras''',
          [hoy, manana]);
      return {
        'ventasHoy': n(r.first['hoy']),
        'gananciaHoy': n(r.first['hoy']) - n(r.first['caphoy']), // ventas − capital de lo vendido
        'reinvHoy': n(c.first['hoy']),
        'ventasTotal': n(r.first['tot']),
        'reinvTotal': n(c.first['tot']),
      };
    }

    final v = await db.rawQuery(
        '''SELECT COALESCE(SUM(CASE WHEN fecha >= ? AND fecha < ? THEN total END), 0) AS hoy,
                  COALESCE(SUM(CASE WHEN fecha >= ? AND fecha < ? THEN ganancia END), 0) AS gan,
                  COALESCE(SUM(total), 0) AS tot
           FROM ventas WHERE tienda = ?''',
        [hoy, manana, hoy, manana, tienda]);
    final r = await db.rawQuery(
        '''SELECT COALESCE(SUM(CASE WHEN fecha >= ? AND fecha < ? THEN monto END), 0) AS hoy,
                  COALESCE(SUM(monto), 0) AS tot
           FROM reinversiones WHERE tienda = ?''',
        [hoy, manana, tienda]);
    return {
      'ventasHoy': n(v.first['hoy']),
      'gananciaHoy': n(v.first['gan']),
      'reinvHoy': n(r.first['hoy']),
      'ventasTotal': n(v.first['tot']),
      'reinvTotal': n(r.first['tot']),
    };
  }
}
