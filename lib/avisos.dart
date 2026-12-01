import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'db.dart';
import 'estilos.dart';

/// Un aviso que se muestra en la campana de la barra superior.
class Aviso {
  final IconData icono;
  final String titulo;
  final String detalle;
  final bool critico;
  const Aviso(this.icono, this.titulo, this.detalle, {this.critico = false});
}

/// Revisa el inventario y las ventas, llena la campana y manda notificaciones al celular.
///  - Stock bajo: producto con 1 a [umbralStock] unidades (0 = agotado).
///  - Sin ventas: más de [diasSinVentas] días desde la última venta registrada.
class Avisos {
  static const umbralStock = 3;
  static const diasSinVentas = 5;
  static const _idSinVentas = 1000000;

  static final _plugin = FlutterLocalNotificationsPlugin();

  /// Avisos actuales (la campana escucha esta lista).
  static final ValueNotifier<List<Aviso>> lista = ValueNotifier(const []);

  static bool _notificaciones = false;
  static bool _revisando = false;
  static Timer? _timer;

  static bool get _soportaNotificaciones =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> iniciar() async {
    if (_soportaNotificaciones) {
      try {
        const init = InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        );
        await _plugin.initialize(init);
        await _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
        _notificaciones = true;
      } catch (e) {
        debugPrint('No se pudieron activar las notificaciones: $e');
      }
    }
    // Se revisa al abrir, tras cada cambio en la base de datos y cada 30 min mientras la app esté abierta.
    Db.version.addListener(revisar);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 30), (_) => revisar());
    await revisar();
  }

  static String _hoy() => DateTime.now().toString().substring(0, 10);

  static Future<void> revisar() async {
    if (_revisando) return;
    _revisando = true;
    try {
      final avisos = <Aviso>[];
      final nuevos = <({int id, String titulo, String cuerpo})>[];

      // ---- Stock bajo ----
      final productos = await Db.productos();
      final registrados = await Db.avisosGuardados('stock_');
      for (final p in productos) {
        // La pensión no controla stock: sus productos nunca generan avisos de stock bajo o agotado.
        if (p['tienda'] == 'pension') continue;
        final id = p['id'] as int;
        // Con varias tiendas, el aviso dice de cuál es el producto (la licorería va sin etiqueta).
        final tienda = p['tienda'] as String? ?? 'licoreria';
        final etiqueta = tienda == 'libreria' ? ' (Librería)' : (tienda == 'pension' ? ' (Pensión)' : '');
        final nombre = '${p['nombre']}$etiqueta';
        final stock = p['stock'] as int;
        final clave = 'stock_$id';
        if (stock <= umbralStock) {
          final agotado = stock == 0;
          avisos.add(Aviso(
            agotado ? Icons.remove_shopping_cart_outlined : Icons.warning_amber_rounded,
            agotado ? 'Agotado: $nombre' : 'Stock bajo: $nombre',
            agotado ? 'No quedan unidades.' : 'Quedan $stock ${stock == 1 ? 'unidad' : 'unidades'}.',
            critico: agotado,
          ));
          final anterior = registrados[clave];
          // Avisa la primera vez o cuando el stock baja todavía más.
          if (anterior == null || stock < int.parse(anterior)) {
            nuevos.add((
              id: id,
              titulo: agotado ? 'Producto agotado' : 'Stock bajo',
              cuerpo: agotado
                  ? '$nombre se agotó.'
                  : '$nombre: quedan $stock ${stock == 1 ? 'unidad' : 'unidades'}.',
            ));
            await Db.guardarAviso(clave, '$stock');
          }
        } else if (registrados.containsKey(clave)) {
          await Db.borrarAviso(clave); // ya se repuso: podrá avisar otra vez si vuelve a bajar
        }
      }

      // ---- Días sin vender ----
      final dias = await Db.diasSinVender();
      if (dias != null && dias > diasSinVentas) {
        avisos.add(Aviso(Icons.trending_down, 'Sin ventas hace $dias días',
            'No se registra ninguna venta desde hace más de $diasSinVentas días.',
            critico: true));
        final ultimo = (await Db.avisosGuardados('sin_ventas'))['sin_ventas'];
        if (ultimo != _hoy()) {
          nuevos.add((
            id: _idSinVentas,
            titulo: 'Llevas $dias días sin vender',
            cuerpo: 'No se registran ventas desde hace más de $diasSinVentas días.',
          ));
          await Db.guardarAviso('sin_ventas', _hoy()); // máximo un aviso por día
        }
      } else {
        await Db.borrarAviso('sin_ventas');
      }

      lista.value = avisos;

      // ---- Notificaciones al celular ----
      if (_notificaciones && nuevos.isNotEmpty) {
        if (nuevos.length > 3) {
          await _mostrar(_idSinVentas + 1, 'Tienes ${nuevos.length} avisos nuevos',
              nuevos.map((n) => n.cuerpo).join('\n'));
        } else {
          for (final n in nuevos) {
            await _mostrar(n.id, n.titulo, n.cuerpo);
          }
        }
      }
    } catch (e) {
      debugPrint('Error revisando avisos: $e');
    } finally {
      _revisando = false;
    }
  }

  static Future<void> _mostrar(int id, String titulo, String cuerpo) {
    return _plugin.show(
      id,
      titulo,
      cuerpo,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'avisos_licoreria',
          'Avisos de la licorería',
          channelDescription: 'Stock bajo y días sin ventas',
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(''),
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  /// Panel que se abre al tocar la campana.
  static void mostrarPanel(BuildContext context) {
    final items = lista.value;
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .7),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Notificaciones', style: Theme.of(ctx).textTheme.titleMedium),
              ),
            ),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Todo en orden: sin avisos por ahora.'),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final a = items[i];
                    return ListTile(
                      leading: Icon(a.icono, color: a.critico ? C.error : const Color(0xFFB26A00)),
                      title: Text(a.titulo),
                      subtitle: Text(a.detalle),
                    );
                  },
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
