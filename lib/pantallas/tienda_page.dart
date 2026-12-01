// Las pantallas no son `const` a propósito: así se reconstruyen al cambiar de tema.
// ignore_for_file: prefer_const_constructors
import 'package:flutter/material.dart';
import '../carrito.dart';
import '../tiendas.dart';
import '../widgets/glass_dock.dart';
import 'compras_pension_page.dart';
import 'pension_page.dart';
import 'productos_page.dart';
import 'reponer_page.dart';
import 'tablas_page.dart';
import 'venta_page.dart';

class _Seccion {
  final String nombre;
  final IconData icono;

  /// Construye la pantalla. Recibe si la sección se está viendo: las ocultas no se recargan
  /// cuando cambian los datos, solo al volver a mostrarse.
  final Widget Function(bool activa) pantalla;
  const _Seccion(this.nombre, this.icono, this.pantalla);
}

/// Una tienda completa: sus apartados (inventario, ventas, reinversión, historial) con la barra
/// inferior. Cada tienda registra sus ventas a su manera:
///  - Licorería y Librería: producto + cantidad, venta por venta.
///  - Pensión: cantidad de almuerzos y de platos adicionales.
class TiendaPage extends StatefulWidget {
  final Tienda tienda;
  final Carrito carrito;

  /// false mientras otra tienda es la que se está viendo.
  final bool activa;
  const TiendaPage({super.key, required this.tienda, required this.carrito, this.activa = true});
  @override
  State<TiendaPage> createState() => _TiendaPageState();
}

class _TiendaPageState extends State<TiendaPage> with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  int _i = 0;
  // Secciones ya abiertas: las demás no se construyen hasta que se visitan por primera vez
  // (antes las 3-4 secciones de cada tienda se creaban y cargaban datos al abrir la app).
  final Set<int> _vistas = {0};
  bool _teclado = false; // true mientras el teclado está abierto

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final abierto = View.of(context).viewInsets.bottom > 0;
    if (abierto != _teclado) setState(() => _teclado = abierto);
  }

  // Mantiene viva la tienda al deslizar a otra, para no perder lo que se estaba haciendo.
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = widget.tienda;
    _vistas.add(_i); // la sección que se va a mostrar se construye desde ya (incluye el salto de "Cobrar")
    final secciones = <_Seccion>[
      _Seccion(
        'Inventario',
        Icons.inventory_2_outlined,
        (activa) => ProductosPage(
          tienda: t,
          carrito: widget.carrito,
          activa: activa,
          onCobrar: () => setState(() => _i = 1), // "Cobrar" lleva al apartado Ventas
        ),
      ),
      // En la licorería se cobra directo desde el Inventario (elige Efectivo o QR), sin apartado Ventas.
      if (t != Tienda.licoreria)
        _Seccion(
          'Ventas',
          Icons.point_of_sale,
          (activa) => switch (t) {
            Tienda.licoreria || Tienda.libreria => RegistrarVentaPage(
                tienda: t,
                carrito: widget.carrito,
                activa: activa,
                onAnadir: () => setState(() => _i = 0), // "Añadir producto" lleva al Inventario
              ),
            Tienda.pension => PensionPage(carrito: widget.carrito, activa: activa),
          },
        ),
      if (t.tieneReinversion)
        _Seccion(
          'Reinversión',
          Icons.trending_up,
          // Pensión: solo se anota qué se compró y a qué precio; las otras reponen inventario.
          (activa) => t == Tienda.pension ? ComprasPensionPage() : ReponerPage(tienda: t, activa: activa),
        ),
      _Seccion('Historial', Icons.history, (activa) => MovimientosPage(tienda: t, activa: activa)),
    ];

    return Column(children: [
      Expanded(
        child: IndexedStack(index: _i, children: [
          // Solo la sección que se está viendo (de la tienda que se está viendo) está "activa".
          // Las que nunca se abrieron quedan vacías (sin widgets ni datos en memoria).
          for (var k = 0; k < secciones.length; k++)
            _vistas.contains(k) ? secciones[k].pantalla(widget.activa && _i == k) : const SizedBox.shrink(),
        ]),
      ),
      // En Inventario y Reinversión, la barra de secciones se oculta mientras el teclado está abierto.
      if (!(_teclado && const {'Inventario', 'Reinversión'}.contains(secciones[_i].nombre))) _barra(secciones),
    ]);
  }

  /// Barra inferior con los apartados de la tienda.
  Widget _barra(List<_Seccion> secciones) {
    return GlassDock(
      items: [for (final s in secciones) GlassDockItem(s.icono, s.nombre)],
      actual: _i,
      onTap: (k) => setState(() => _i = k),
    );
  }
}
