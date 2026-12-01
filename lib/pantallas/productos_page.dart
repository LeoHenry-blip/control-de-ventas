import 'package:flutter/material.dart';
import '../carrito.dart';
import '../db.dart';
import '../estilos.dart';
import '../fotos.dart';
import '../toast.dart';
import '../tiendas.dart';
import '../recarga.dart';
import '../widgets_venta.dart';
import 'nuevo_producto_page.dart';

enum Filtro { todos, bajo, sin }

enum Orden { stock, nombre }

const _nombresOrden = {
  Orden.stock: 'Ordenar por stock',
  Orden.nombre: 'Ordenar de A-Z',
};

/// Inventario + búsqueda de una tienda, en cuadrícula de dos columnas.
/// En licorería y librería cada tarjeta tiene un botón + que añade el producto a la venta en curso
/// y abajo aparece la barra flotante para ir a cobrar.
class ProductosPage extends StatefulWidget {
  final Tienda tienda;
  final Carrito carrito;
  final VoidCallback onCobrar;

  /// false mientras la sección está oculta: no se recarga hasta que se vuelva a mostrar.
  final bool activa;
  const ProductosPage(
      {super.key, required this.tienda, required this.carrito, required this.onCobrar, this.activa = true});
  @override
  State<ProductosPage> createState() => ProductosPageState();
}

class ProductosPageState extends State<ProductosPage> with RecargaVisible<ProductosPage> {
  List<Map<String, Object?>> _todos = [];
  final _buscar = TextEditingController();
  Filtro _filtro = Filtro.todos;
  int? _cat; // categoría elegida en los chips (null = todas)
  List<Map<String, Object?>> _categorias = [];
  List<Map<String, Object?>> _combos = []; // combos guardados desde Estadísticas
  Orden _orden = Orden.stock;
  bool _habiaVenta = false; // para detectar cuando la venta en curso se vacía (se registró)
  bool _vistaLista = false; // false = cuadrícula de tarjetas, true = listado como en ventas de librería
  bool _guardando = false; // true mientras se registra el cobro
  static const _altoLista = 112.0; // alto máximo de las filas de productos en la venta actual (sin la cabecera)
  static const _verdeSel = Color(0xFF2E9E5B); // marco de los productos seleccionados en la venta

  @override
  void initState() {
    super.initState();
    widget.carrito.addListener(_alCambiarVenta);
    _cargarVista();
    iniciarRecarga();
  }

  @override
  void didUpdateWidget(ProductosPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    revisarActiva(oldWidget.activa);
  }

  @override
  bool get activa => widget.activa;

  @override
  Future<void> cargar() => _cargar();

  /// La forma de ver los productos (cuadrícula o listado) se recuerda por tienda entre sesiones.
  String get _claveVista => 'vista_lista_${widget.tienda.id}';

  Future<void> _cargarVista() async {
    final v = await Db.getConfig(_claveVista);
    if (mounted && v != null) setState(() => _vistaLista = v == '1');
  }

  void _cambiarVista() {
    setState(() => _vistaLista = !_vistaLista);
    Db.setConfig(_claveVista, _vistaLista ? '1' : '0');
  }

  @override
  void dispose() {
    detenerRecarga();
    widget.carrito.removeListener(_alCambiarVenta);
    _buscar.dispose();
    super.dispose();
  }

  /// Al terminar una venta (la venta en curso pasa de tener productos a quedar vacía) se borra lo buscado.
  void _alCambiarVenta() {
    final vacio = widget.carrito.vacio;
    if (_habiaVenta && vacio && _buscar.text.isNotEmpty && mounted) {
      setState(_buscar.clear);
    }
    _habiaVenta = !vacio;
  }

  Future<void> _cargar() async {
    final r = await Db.productos(widget.tienda.id);
    List<Map<String, Object?>> cs;
    try {
      cs = await Db.categorias(widget.tienda.id);
    } catch (_) {
      cs = []; // si las categorías fallan, el inventario igual se muestra
    }
    final combos = await Db.combos(widget.tienda.id);
    if (mounted) {
      setState(() {
        _todos = r;
        _categorias = cs;
        _combos = combos;
      });
    }
  }

  int _stock(Map<String, Object?> p) => p['stock'] as int;
  /// La pensión no controla stock: no tiene "bajo stock" ni "sin stock".
  bool get _controlaStock => widget.tienda != Tienda.pension;
  int get _nBajo => _todos.where((p) => _stock(p) > 0 && _stock(p) <= 3).length;
  int get _nSin => _todos.where((p) => _stock(p) == 0).length;

  // Caché de la lista filtrada y ordenada. El orden solo depende de QUÉ productos están en la venta
  // (los elegidos suben arriba), no de cuántas unidades hay de cada uno. Así, al sumar o restar unidades
  // de un producto ya elegido no se vuelve a filtrar ni a ordenar todo el inventario.
  List<Map<String, Object?>>? _listaCache;
  Object? _cacheTodos;
  String _cacheClave = '';

  List<Map<String, Object?>> get _lista {
    final enVenta = <int>{
      for (final ln in widget.carrito.lineas)
        if (ln.cantidad > 0) ln.id,
    };
    final clave = '${_buscar.text}|$_cat|${_filtro.index}|${_orden.index}|${(enVenta.toList()..sort()).join(',')}';
    final guardada = _listaCache;
    if (guardada != null && identical(_cacheTodos, _todos) && _cacheClave == clave) return guardada;

    final q = _buscar.text.toLowerCase().trim();
    final l = _todos.where((p) {
      if (q.isNotEmpty && !(p['nombre'] as String).toLowerCase().contains(q)) return false;
      if (_cat != null && p['categoria_id'] != _cat) return false;
      switch (_filtro) {
        case Filtro.todos:
          return true;
        case Filtro.bajo:
          return _stock(p) > 0 && _stock(p) <= 3;
        case Filtro.sin:
          return _stock(p) == 0;
      }
    }).toList();
    int cmp(Map<String, Object?> a, Map<String, Object?> b) {
      // Los productos ya seleccionados en la venta actual van siempre arriba.
      final sa = enVenta.contains(a['id'] as int) ? 0 : 1;
      final sb = enVenta.contains(b['id'] as int) ? 0 : 1;
      if (sa != sb) return sa.compareTo(sb);
      // Los agotados (stock 0) van siempre al final (la pensión no controla stock).
      if (_controlaStock) {
        final ga = _stock(a) == 0 ? 1 : 0;
        final gb = _stock(b) == 0 ? 1 : 0;
        if (ga != gb) return ga.compareTo(gb);
      }
      // La pensión no tiene stock: siempre se ordena por nombre.
      switch (_controlaStock ? _orden : Orden.nombre) {
        case Orden.stock:
          return _stock(a).compareTo(_stock(b));
        case Orden.nombre:
          return (a['nombre'] as String).toLowerCase().compareTo((b['nombre'] as String).toLowerCase());
      }
    }

    // Siempre ascendente: stock de menor a mayor, nombre de A a Z.
    l.sort(cmp);
    _listaCache = l;
    _cacheTodos = _todos;
    _cacheClave = clave;
    return l;
  }

  void _msg(String t, {bool error = false}) {
    Toast.mostrar(context, t, error: error);
  }

  // ---------- Venta rápida (botón +) ----------
  void _agregar(Map<String, Object?> p) {
    final id = p['id'] as int;
    final stock = _stock(p);
    if (_controlaStock && stock - widget.carrito.cantidadDe(id) <= 0) {
      _msg(stock == 0 ? 'Este producto no tiene stock' : 'Ya añadiste todo el stock disponible');
      return;
    }
    final nombre = p['nombre'] as String;
    final capital = ((p['precio_capital'] as num?) ?? 0).toDouble();
    final precio = ((p['precio_venta'] as num?) ?? 0).toDouble();
    widget.carrito.agregar(id, nombre, capital, precio, 1);
  }

  // ---------- Combos ----------
  /// Productos que forman un combo (se guardan por nombre) y, si no se puede vender, el motivo.
  /// Solo está disponible si todos sus productos existen y queda al menos una unidad libre de cada uno.
  ({List<Map<String, Object?>> productos, String? falta}) _revisarCombo(Map<String, Object?> combo) {
    final productos = <Map<String, Object?>>[];
    for (final nombre in (combo['items'] as List?) ?? const []) {
      final i = _todos.indexWhere((p) => p['nombre'] == nombre);
      if (i < 0) return (productos: productos, falta: 'Ya no existe: $nombre');
      final p = _todos[i];
      if (_controlaStock && _stock(p) - widget.carrito.cantidadDe(p['id'] as int) <= 0) {
        return (productos: productos, falta: 'Sin stock: $nombre');
      }
      productos.add(p);
    }
    return (productos: productos, falta: productos.isEmpty ? 'Combo sin productos' : null);
  }

  /// Añade a la venta una unidad de cada producto del combo. El precio del combo se reparte en
  /// proporción al precio normal de cada uno; el último absorbe el redondeo para que la suma sea exacta.
  void _agregarCombo(Map<String, Object?> combo) {
    final r = _revisarCombo(combo);
    if (r.falta != null) {
      _msg(r.falta!, error: true);
      return;
    }
    double valor(Object? v) => (v as num?)?.toDouble() ?? 0;
    final precio = valor(combo['precio']);
    final normal = r.productos.fold(0.0, (s, p) => s + valor(p['precio_venta']));
    var resto = (precio * 100).round(); // en centavos
    for (var i = 0; i < r.productos.length; i++) {
      final p = r.productos[i];
      final parte = i == r.productos.length - 1
          ? resto
          : (precio * 100 * (normal > 0 ? valor(p['precio_venta']) / normal : 1 / r.productos.length)).floor();
      resto -= parte;
      widget.carrito.agregar(p['id'] as int, p['nombre'] as String, valor(p['precio_capital']), parte / 100, 1);
    }
  }

  /// Listado de combos encima de los productos (solo en la vista "Todos"; la búsqueda también los filtra).
  Widget _seccionCombos() {
    if (_filtro != Filtro.todos || _cat != null) return const SizedBox.shrink();
    final q = _buscar.text.toLowerCase().trim();
    final visibles = _combos
        .where((c) => q.isEmpty || '${c['nombre']} ${(c['items'] as List?)?.join(' ')}'.toLowerCase().contains(q))
        .toList();
    if (visibles.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('COMBOS', style: hanken(11, w: FontWeight.w700, color: C.onSurfaceVar, spacing: .6)),
        const SizedBox(height: 6),
        for (final c in visibles)
          Builder(builder: (_) {
            final falta = _revisarCombo(c).falta;
            final disponible = falta == null;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: C.lowest,
                borderRadius: BorderRadius.circular(16),
                elevation: 0.5,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: disponible ? () => _agregarCombo(c) : null,
                  child: Opacity(
                    opacity: disponible ? 1 : .5,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(children: [
                        Icon(Icons.redeem_outlined, color: C.secondary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${c['nombre']}',
                                maxLines: 2, overflow: TextOverflow.ellipsis, style: hanken(14, w: FontWeight.w600)),
                            Text((c['items'] as List?)?.join(' + ') ?? '',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: hanken(12, color: C.onSurfaceVar)),
                            if (falta != null) Text(falta, style: hanken(12, w: FontWeight.w700, color: C.error)),
                          ]),
                        ),
                        const SizedBox(width: 8),
                        Text(bs((c['precio'] as num?) ?? 0), style: hanken(14.4, w: FontWeight.w700)),
                        const SizedBox(width: 8),
                        Icon(disponible ? Icons.add_circle : Icons.block,
                            size: 28, color: disponible ? C.secondary : C.outline),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          }),
      ]),
    );
  }

  // ---------- Cobro directo (licorería): sin pasar por la ventana de Ventas ----------
  /// En la licorería se cobra desde aquí mismo. Las demás tiendas siguen yendo a su apartado Ventas.
  bool get _cobroDirecto => widget.tienda == Tienda.licoreria;

  Future<void> _cobrar() async {
    if (!_cobroDirecto) return widget.onCobrar();
    if (widget.carrito.vacio || _guardando) return;
    final pago = await _elegirPago();
    if (pago == null || !mounted) return;
    if (pago == 'qr') {
      final ok = await _modalQr();
      if (ok != true || !mounted) return;
    }
    await _registrar(pago);
  }

  /// Pregunta cómo pagó el cliente: efectivo o QR. Devuelve 'efectivo', 'qr' o null si se cancela.
  Future<String?> _elegirPago() {
    Widget opcion(BuildContext ctx, String id, String texto, IconData icono) => Expanded(
          child: Material(
            color: C.container,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Navigator.pop(ctx, id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 22),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icono, size: 34, color: C.secondary),
                  const SizedBox(height: 8),
                  Text(texto, style: hanken(15, w: FontWeight.w700)),
                ]),
              ),
            ),
          ),
        );
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.lowest,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Total ${bs(widget.carrito.total)}',
                textAlign: TextAlign.center, style: mono(26, color: C.secondary)),
            const SizedBox(height: 4),
            Text('¿Cómo pagó el cliente?',
                textAlign: TextAlign.center, style: hanken(13, color: C.onSurfaceVar)),
            const SizedBox(height: 16),
            Row(children: [
              opcion(ctx, 'efectivo', 'Efectivo', Icons.payments_outlined),
              const SizedBox(width: 12),
              opcion(ctx, 'qr', 'QR Simple', Icons.qr_code_2),
            ]),
            const SizedBox(height: 8),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ]),
        ),
      ),
    );
  }

  /// Cobro con QR: muestra el total y el QR subido en Ajustes; se confirma a mano al llegar la transferencia.
  Future<bool?> _modalQr() async {
    final qr = await QrCobro.archivo();
    if (!mounted) return null;
    final total = widget.carrito.total;
    final r = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.lowest,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SizedBox(
        height: qr == null ? null : MediaQuery.of(ctx).size.height * .95,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(qr == null ? 20 : 8, 20, qr == null ? 20 : 8, 12),
            child: Column(
              mainAxisSize: qr == null ? MainAxisSize.min : MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.qr_code_2, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Cobro con QR Simple', style: hanken(18, w: FontWeight.w600))),
                ]),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(16)),
                  child: FittedBox(child: Text('Total ${bs(total)}', style: mono(30, color: C.secondary))),
                ),
                if (qr != null) ...[
                  const SizedBox(height: 12),
                  // Fondo blanco fijo: así el QR se lee igual en modo oscuro.
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                      child: Image.file(
                        qr,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) =>
                            Icon(Icons.broken_image_outlined, size: 48, color: C.outline),
                      ),
                    ),
                  ),
                ],
                if (qr == null) ...[
                  const SizedBox(height: 12),
                  Text('Muestra tu QR del banco al cliente y confirma cuando veas llegar la transferencia.',
                      textAlign: TextAlign.center, style: hanken(13, color: C.onSurfaceVar)),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: C.secondary,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.verified_outlined),
                    label: Text('Pago recibido · Registrar',
                        style: hanken(15, w: FontWeight.w600, color: Colors.white)),
                  ),
                ),
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
              ],
            ),
          ),
        ),
      ),
    );
    return r;
  }

  /// Registra la venta (todas las líneas juntas), descuenta el stock y vacía la venta actual.
  Future<void> _registrar(String pago) async {
    final c = widget.carrito;
    setState(() => _guardando = true);
    final total = c.total;
    final n = c.lineas.length;
    try {
      final v = await Db.vendedores();
      if (v.isEmpty) throw Exception('No hay un vendedor registrado');
      await Db.registrarVentas(
        idVendedor: v.last['id'] as int,
        tienda: widget.tienda.id,
        pago: pago,
        lineas: [
          for (final l in c.lineas) {'id_producto': l.id, 'cantidad': l.cantidad, 'precio_unitario': l.precio},
        ],
      );
      if (!mounted) return;
      c.limpiar();
      _msg('Venta registrada ($n producto${n == 1 ? '' : 's'}, ${bs(total)}) · ${pago == 'qr' ? 'QR' : 'Efectivo'}');
    } catch (e) {
      if (mounted) _msg(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  // ---------- Formulario (crear / editar) ----------
  /// Sin producto abre la pantalla de "Nuevo producto"; con producto, el formulario simple de edición.
  Future<void> editar([Map<String, Object?>? producto]) async {
    if (producto == null) return _nuevo();
    final p = producto;
    final nombre = TextEditingController(text: p['nombre'] as String);
    final capital = TextEditingController(text: '${p['precio_capital']}');
    final venta = TextEditingController(text: '${p['precio_venta']}');
    final stock = TextEditingController(text: '${p['stock']}');
    String? error;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: C.lowest,
          title: Text('Editar producto', style: hanken(18, w: FontWeight.w600)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: nombre, decoration: const InputDecoration(labelText: 'Nombre')),
              TextField(
                  controller: capital,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Precio capital (Bs)')),
              TextField(
                  controller: venta,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Precio venta (Bs)')),
              TextField(
                  controller: stock,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Stock')),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(error!, style: hanken(13, color: C.error)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: C.primary),
              onPressed: () async {
                final c = double.tryParse(capital.text.replaceAll(',', '.'));
                final v = double.tryParse(venta.text.replaceAll(',', '.'));
                final s = int.tryParse(stock.text);
                if (nombre.text.trim().isEmpty || c == null || v == null || s == null || c < 0 || v < 0 || s < 0) {
                  setD(() => error = 'Revisa nombre, precios y stock');
                  return;
                }
                await Db.guardarProducto({
                  'nombre': nombre.text.trim(),
                  'precio_capital': c,
                  'precio_venta': v,
                  'stock': s,
                }, id: p['id'] as int);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    _cargar();
  }

  Future<void> _nuevo() async {
    final r = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => NuevoProductoPage(tienda: widget.tienda)),
    );
    await _cargar();
    if (!mounted || r == null) return;
    _msg(r == 'ok' ? 'Producto guardado' : r);
  }

  Future<void> _eliminar(Map<String, Object?> p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.lowest,
        title: const Text('Eliminar producto'),
        content: Text('¿Eliminar "${p['nombre']}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: C.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Eliminar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Db.eliminarProducto(p['id'] as int);
      Fotos.borrar(p['imagen'] as String?);
      _cargar();
    } catch (_) {
      if (mounted) _msg('No se puede eliminar: tiene ventas o reinversiones registradas', error: true);
    }
  }

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    // La barra flotante y los contadores de las tarjetas escuchan la venta en curso.
    return ListenableBuilder(
      listenable: widget.carrito,
      builder: (context, _) {
        final lista = _lista;
        final hayBarra = widget.tienda.vendeProductos && !widget.carrito.vacio;
        final ancho = (MediaQuery.sizeOf(context).width - 32 - 12) / 2;
        return Scaffold(
          backgroundColor: C.surface,
          body: Stack(children: [
            CustomScrollView(slivers: [
              SliverToBoxAdapter(child: _busqueda()),
              SliverToBoxAdapter(child: _chips()),
              SliverToBoxAdapter(child: _seccionCombos()),
              SliverToBoxAdapter(child: _filaConteo(lista.length)),
              if (lista.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        _todos.isEmpty
                            ? 'Aún no hay productos en ${widget.tienda.nombre}.\nAgrega el primero con el botón +'
                            : 'Sin resultados',
                        textAlign: TextAlign.center,
                        style: hanken(14, color: C.outline),
                      ),
                    ),
                  ),
                )
              else if (_vistaLista)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, hayBarra ? 230 : 24),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      childCount: lista.length,
                      (_, i) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _fila(lista[i]),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, hayBarra ? 230 : 24),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      childCount: (lista.length + 1) ~/ 2,
                      // Dos tarjetas por fila; la fila toma la altura de la más alta, sin espacio sobrante.
                      (_, f) {
                        final a = lista[f * 2];
                        final b = f * 2 + 1 < lista.length ? lista[f * 2 + 1] : null;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: IntrinsicHeight(
                            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Expanded(child: RepaintBoundary(child: _tarjeta(a, ancho))),
                              const SizedBox(width: 12),
                              Expanded(child: b == null ? const SizedBox.shrink() : RepaintBoundary(child: _tarjeta(b, ancho))),
                            ]),
                          ),
                        );
                      },
                    ),
                  ),
                ),
            ]),
            if (hayBarra) Positioned(left: 16, right: 16, bottom: 12, child: _barraVenta()),
          ]),
        );
      },
    );
  }

  Widget _busqueda() {
    Widget boton(IconData icono, String tip, VoidCallback f, {bool verde = false}) => Material(
          color: C.lowest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: verde ? BorderSide(color: const Color(0xFF2E9E5B).withValues(alpha: .6), width: 1.5) : BorderSide.none,
          ),
          elevation: 0.5,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: f,
            child: Tooltip(
              message: tip,
              child: SizedBox(width: 48, height: 48, child: Icon(icono, size: 22, color: C.onSurfaceVar)),
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(children: [
        Expanded(
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: C.lowest, borderRadius: BorderRadius.circular(999), boxShadow: sombraSm),
            child: Row(children: [
              Icon(Icons.search, size: 20, color: C.outline),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _buscar,
                  onChanged: (_) => setState(() {}),
                  style: hanken(14),
                  decoration: InputDecoration(
                    hintText: 'Buscar en ${widget.tienda.nombre.split(' ').first.toLowerCase()}...',
                    hintStyle: hanken(14, color: C.outline),
                    border: InputBorder.none,
                    isCollapsed: true,
                  ),
                ),
              ),
              if (_buscar.text.isNotEmpty)
                GestureDetector(
                  onTap: () => setState(_buscar.clear),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(color: C.container, shape: BoxShape.circle),
                    child: Icon(Icons.close, size: 14, color: C.onSurfaceVar),
                  ),
                ),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        boton(Icons.add_box_outlined, 'Nuevo producto', _nuevo, verde: true),
        const SizedBox(width: 8),
        boton(
          _vistaLista ? Icons.grid_view_rounded : Icons.view_list_rounded,
          _vistaLista ? 'Ver en cuadrícula' : 'Ver listado',
          () => _cambiarVista(),
        ),
      ]),
    );
  }

  Widget _chips() {
    Widget chip(String texto, bool on, VoidCallback elegir, {bool punto = false}) {
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: GestureDetector(
          onTap: () => setState(elegir),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: on ? C.primary : C.containerLow,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(children: [
              if (punto) ...[
                Container(width: 8, height: 8, decoration: BoxDecoration(color: C.secondary, shape: BoxShape.circle)),
                const SizedBox(width: 6),
              ],
              Text(texto, style: hanken(12, w: FontWeight.w600, color: on ? Colors.white : C.onSurfaceVar)),
            ]),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(children: [
        chip('Todos (${_todos.length})', _filtro == Filtro.todos && _cat == null, () {
          _filtro = Filtro.todos;
          _cat = null;
        }),
        for (final c in _categorias)
          chip('${c['nombre']}', _cat == c['id'], () {
            _filtro = Filtro.todos;
            _cat = c['id'] as int;
          }),
        if (_controlaStock) ...[
          chip('Bajo stock ($_nBajo)', _filtro == Filtro.bajo, () {
            _filtro = Filtro.bajo;
            _cat = null;
          }, punto: true),
          chip('Sin stock ($_nSin)', _filtro == Filtro.sin, () {
            _filtro = Filtro.sin;
            _cat = null;
          }),
        ],
      ]),
    );
  }

  /// "Mostrando N productos" a la izquierda; a la derecha, el orden (se toca para invertirlo).
  Widget _filaConteo(int n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 16, 8),
      child: Row(children: [
        Text('Mostrando $n producto${n == 1 ? '' : 's'}', style: hanken(11, w: FontWeight.w500, color: C.onSurfaceVar)),
        const Spacer(),
        if (_controlaStock)
        GestureDetector(
          // Un toque alterna entre ordenar por stock (menor a mayor) y por nombre (A-Z).
          onTap: () => setState(() => _orden = Orden.values[(_orden.index + 1) % Orden.values.length]),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(_nombresOrden[_orden]!, style: hanken(12, w: FontWeight.w600, color: C.secondary)),
            const SizedBox(width: 4),
            Icon(Icons.arrow_upward, size: 14, color: C.secondary),
          ]),
        ),
      ]),
    );
  }

  /// Fila del listado (mismo estilo que el conteo de ventas de la librería).
  Widget _fila(Map<String, Object?> p) {
    final id = p['id'] as int;
    final stock = _stock(p);
    final n = widget.carrito.cantidadDe(id);
    final agotado = _controlaStock && stock == 0;
    final bajo = _controlaStock && !agotado && stock <= 3;
    final vende = widget.tienda.vendeProductos;
    final precio = ((p['precio_venta'] as num?) ?? 0).toDouble();
    final colorEstado = agotado ? C.error : (bajo ? const Color(0xFFB26A00) : C.secondary);
    final estado = agotado ? 'Agotado' : (bajo ? 'Bajo' : 'Disp.');

    return Material(
      color: C.lowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: n > 0 ? const BorderSide(color: _verdeSel, width: 2) : BorderSide.none,
      ),
      elevation: 0.5,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onLongPress: () => _eliminar(p),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            Opacity(
              opacity: agotado ? .55 : 1,
              child: FotoProducto(
                  imagen: p['imagen'] as String?,
                  size: 48,
                  icono: widget.tienda.iconoProducto,
                  fit: BoxFit.contain),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p['nombre'] as String,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: hanken(14, w: FontWeight.w600)),
                if (_controlaStock)
                  Text('$stock en stock',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: hanken(12, color: C.onSurfaceVar)),
                if (_controlaStock) Text(estado, style: hanken(12, w: FontWeight.w700, color: colorEstado)),
              ]),
            ),
            // Precio entre el nombre y el contador: 20% más grande y en negrilla.
            const SizedBox(width: 8),
            Text(bs(precio), style: hanken(14.4, w: FontWeight.w700)),
            if (vende) ...[
              const SizedBox(width: 6),
              PildoraCantidad(
                valor: n,
                onMenos: n > 0
                    ? () => widget.carrito.sumar(id, p['nombre'] as String,
                        ((p['precio_capital'] as num?) ?? 0).toDouble(), precio, -1)
                    : null,
                onMas: (!_controlaStock || stock - n > 0) ? () => _agregar(p) : null,
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _tarjeta(Map<String, Object?> p, double ancho) {
    final id = p['id'] as int;
    final stock = _stock(p);
    final enVenta = widget.carrito.cantidadDe(id);
    final disp = _controlaStock ? stock - enVenta : 1; // la pensión no limita por stock
    final agotado = _controlaStock && stock == 0;
    final bajo = _controlaStock && !agotado && stock <= 3;
    final vende = widget.tienda.vendeProductos;
    final colorEstado = agotado ? C.error : (bajo ? const Color(0xFFB26A00) : C.secondary);

    return Material(
      color: C.lowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: enVenta > 0 ? const BorderSide(color: _verdeSel, width: 2) : BorderSide.none,
      ),
      elevation: 0.5,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onLongPress: () => _eliminar(p),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(children: [
                Positioned.fill(
                  child: Opacity(
                    opacity: agotado ? .55 : 1,
                    child: FotoProducto(
                      imagen: p['imagen'] as String?,
                      size: ancho - 16, // ancho de la tarjeta menos su relleno
                      icono: widget.tienda.iconoProducto,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                if (enVenta > 0)
                  Positioned(
                    right: 6,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11.5, vertical: 2.9),
                      decoration: BoxDecoration(color: C.secondary, borderRadius: BorderRadius.circular(999)),
                      child: Text('×$enVenta', style: mono(17.3, color: Colors.white)),
                    ),
                  ),
                if (vende && enVenta > 0)
                  Positioned(
                    left: 4,
                    bottom: 4,
                    child: Material(
                      color: C.lowest,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => widget.carrito.sumar(id, p['nombre'] as String,
                            ((p['precio_capital'] as num?) ?? 0).toDouble(), ((p['precio_venta'] as num?) ?? 0).toDouble(), -1),
                        child: SizedBox(
                          width: 36,
                          height: 36,
                          child: Icon(Icons.remove, size: 20, color: C.onSurface),
                        ),
                      ),
                    ),
                  ),
                if (vende)
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: Material(
                      color: disp > 0 ? C.primary : C.outline.withValues(alpha: .5),
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _agregar(p),
                        child: const SizedBox(
                          width: 36,
                          height: 36,
                          child: Icon(Icons.add, size: 20, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text(bs(p['precio_venta'] as num?), style: mono(16.8, w: FontWeight.w700)),
              const SizedBox(width: 4),
              Text('unid', style: hanken(11, color: C.onSurfaceVar)),
            ]),
            const SizedBox(height: 2),
            Text(p['nombre'] as String,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: hanken(13, w: FontWeight.w600, height: 1.2)),
            if (_controlaStock) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text('Stock: $stock', style: hanken(11, color: C.onSurfaceVar)),
                Text(agotado ? 'Agotado' : (bajo ? 'Bajo' : 'Disp.'),
                    style: hanken(11, w: FontWeight.w700, color: colorEstado)),
              ]),
            ),
            ],
          ]),
        ),
      ),
    );
  }

  // ---------- Descuento / precio especial ----------
  /// Precio de lista (el de inventario) de un producto; si ya no está, null.
  double? _precioLista(int id) {
    for (final p in _todos) {
      if (p['id'] == id) return ((p['precio_venta'] as num?) ?? 0).toDouble();
    }
    return null;
  }

  /// Cambia el precio al que se vende una línea de la venta actual (descuento o recargo). Muestra el
  /// precio de lista y cómo queda la ganancia de esa línea (el capital no cambia).
  Future<void> _editarPrecioLinea(int i) async {
    final c = widget.carrito;
    if (i < 0 || i >= c.lineas.length) return;
    final l = c.lineas[i];
    final lista = _precioLista(l.id) ?? l.precio;
    final texto = TextEditingController(
        text: l.precio == l.precio.roundToDouble() ? l.precio.toStringAsFixed(0) : l.precio.toStringAsFixed(2));
    final nuevo = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final v = double.tryParse(texto.text.replaceAll(',', '.').trim());
        final dif = v == null ? null : v - lista;
        final ganancia = v == null ? null : (v - l.capital) * l.cantidad;
        return AlertDialog(
          backgroundColor: C.lowest,
          title: Text(l.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: hanken(16, w: FontWeight.w600)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Precio de lista: ${bs(lista)} · ${l.cantidad} ${l.cantidad == 1 ? 'unidad' : 'unidades'}',
                style: hanken(12, color: C.onSurfaceVar)),
            const SizedBox(height: 12),
            TextField(
              controller: texto,
              autofocus: true,
              onChanged: (_) => setD(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Precio al que lo vendiste (Bs por unidad)', border: OutlineInputBorder()),
            ),
            if (v != null && dif != null && ganancia != null) ...[
              const SizedBox(height: 12),
              Text(
                dif == 0
                    ? 'Sin descuento'
                    : dif < 0
                        ? 'Descuento de ${bs(-dif)} por unidad'
                        : 'Recargo de ${bs(dif)} por unidad',
                style: hanken(13, w: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text('Ganancia de esta línea: Bs ${ganancia.toStringAsFixed(2)}',
                  style: hanken(13, w: FontWeight.w700, color: ganancia < 0 ? C.error : C.secondary)),
            ],
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            if (l.precio != lista) TextButton(onPressed: () => Navigator.pop(ctx, lista), child: const Text('Precio de lista')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: C.primary),
              onPressed: (v == null || v < 0) ? null : () => Navigator.pop(ctx, v),
              child: const Text('Listo'),
            ),
          ],
        );
      }),
    );
    if (nuevo != null && i < c.lineas.length) c.cambiarPrecio(i, nuevo);
  }

  /// Fila de un producto en la barra de la venta actual; al tocarla se cambia su precio de venta.
  /// Si el precio es distinto al de lista se resalta en amarillo.
  Widget _filaLineaVenta(int i) {
    final l = widget.carrito.lineas[i];
    final lista = _precioLista(l.id);
    final cambiado = lista != null && l.precio != lista;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => _editarPrecioLinea(i),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: _filaDesglose(
          Text(l.nombre,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: hanken(13, w: FontWeight.w500, color: Colors.white, height: 1.1)),
          Text(l.precio.toStringAsFixed(2),
              style: mono(12, w: FontWeight.w700, color: cambiado ? const Color(0xFFFFC857) : Colors.white)),
          Text('${l.cantidad}', style: mono(12, w: FontWeight.w500, color: Colors.white)),
          Text(l.subtotal.toStringAsFixed(2), style: mono(12, w: FontWeight.w700, color: Colors.white)),
        ),
      ),
    );
  }

  /// Una fila del desglose de la venta actual: producto / precio / cantidad / total (mismo ancho que el historial).
  Widget _filaDesglose(Widget nombre, Widget precio, Widget cant, Widget total) => Row(children: [
        Expanded(child: nombre),
        SizedBox(width: 56, child: Align(alignment: Alignment.centerRight, child: precio)),
        SizedBox(width: 38, child: Align(alignment: Alignment.centerRight, child: cant)),
        SizedBox(width: 68, child: Align(alignment: Alignment.centerRight, child: total)),
      ]);

  /// Barra flotante oscura con la venta en curso: desglose por producto (producto / precio / cant. / total),
  /// el total y el botón Cobrar.
  Widget _barraVenta() {
    final c = widget.carrito;
    return Material(
      color: C.primary,
      borderRadius: BorderRadius.circular(16),
      elevation: 6,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('VENTA ACTUAL · TOCA UN PRODUCTO PARA CAMBIAR SU PRECIO',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: hanken(10, w: FontWeight.w700, color: Colors.white70, spacing: .8)),
          const SizedBox(height: 4),
          // Desglose igual que en el historial: Producto / Precio / Cant. / Total (mismos anchos de columna).
          _filaDesglose(
            Text('Producto', style: hanken(10, w: FontWeight.w600, color: Colors.white60)),
            Text('Precio', style: hanken(10, w: FontWeight.w600, color: Colors.white60)),
            Text('Cant.', style: hanken(10, w: FontWeight.w600, color: Colors.white60)),
            Text('Total', style: hanken(10, w: FontWeight.w600, color: Colors.white60)),
          ),
          const Divider(height: 8, color: Colors.white24),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _altoLista),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                for (var i = 0; i < c.lineas.length; i++) _filaLineaVenta(i),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(children: [
            Text('TOTAL', style: hanken(10, w: FontWeight.w700, color: Colors.white70, spacing: .8)),
            const SizedBox(width: 8),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(bs(c.total), style: mono(18, w: FontWeight.w700, color: Colors.white)),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: C.secondary,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _guardando ? null : _cobrar,
              child: _guardando
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('Cobrar', style: hanken(13, w: FontWeight.w600, color: Colors.white)),
                      const SizedBox(width: 6),
                      const Icon(Icons.arrow_forward, size: 18, color: Colors.white),
                    ]),
            ),
          ]),
        ]),
      ),
    );
  }
}
