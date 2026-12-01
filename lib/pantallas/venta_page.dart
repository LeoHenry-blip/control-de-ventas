import 'dart:async';
import 'package:flutter/material.dart';
import '../carrito.dart';
import '../db.dart';
import '../estilos.dart';
import '../toast.dart';
import '../fotos.dart';
import '../recarga.dart';
import '../tiendas.dart';
import '../widgets_venta.dart';

/// Venta de la licorería, la forma tradicional: producto, cantidad y precio, registro por registro.
/// Arriba se busca y se añade un producto (o se toca el + del inventario); cada producto de la venta
/// tiene su contador − / +. Se elige la forma de pago (efectivo o QR) y se cobra: se registra todo
/// junto y se descuenta el stock. Tocar el precio de una línea permite cambiarlo (descuento).
class RegistrarVentaPage extends StatefulWidget {
  final Tienda tienda;
  final Carrito carrito;
  /// Si se da, "Buscar y añadir producto" lleva a esta acción (el Inventario) en vez de abrir la lista.
  final VoidCallback? onAnadir;

  /// false mientras la sección está oculta: no se recarga hasta que se vuelva a mostrar.
  final bool activa;
  const RegistrarVentaPage(
      {super.key, required this.tienda, required this.carrito, this.onAnadir, this.activa = true});
  @override
  State<RegistrarVentaPage> createState() => _RegistrarVentaPageState();
}

class _RegistrarVentaPageState extends State<RegistrarVentaPage> with RecargaVisible<RegistrarVentaPage> {
  List<Map<String, Object?>> _productos = [];
  List<Map<String, Object?>> _vendedores = [];
  final _buscar = TextEditingController();
  int? _vendedor;
  String _pago = 'efectivo'; // 'efectivo' o 'qr'
  bool _guardando = false;
  // Librería: monto libre de "Imp/fotocopias" (no hay un cálculo exacto, se anota el total).
  final _impCtrl = TextEditingController();

  Carrito get _c => widget.carrito;

  bool get _conImp => widget.tienda == Tienda.libreria;
  double get _imp => _conImp ? (double.tryParse(_impCtrl.text.replaceAll(',', '.').trim()) ?? 0) : 0;

  /// Total de la venta: productos + lo anotado en Imp/fotocopias.
  double get _total => _c.total + (_imp > 0 ? _imp : 0);
  bool get _hayVenta => !_c.vacio || _imp > 0;

  @override
  void initState() {
    super.initState();
    iniciarRecarga();
  }

  @override
  void didUpdateWidget(RegistrarVentaPage anterior) {
    super.didUpdateWidget(anterior);
    revisarActiva(anterior.activa);
  }

  @override
  bool get activa => widget.activa;

  @override
  Future<void> cargar() => _cargar();

  @override
  void dispose() {
    detenerRecarga();
    _buscar.dispose();
    _impCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final p = await Db.productos(widget.tienda.id);
    final v = await Db.vendedores();
    if (!mounted) return;
    setState(() {
      _productos = p;
      _vendedores = v;
      _vendedor ??= v.isNotEmpty ? v.last['id'] as int : null;
    });
  }

  Map<String, Object?>? _prod(int id) {
    for (final p in _productos) {
      if (p['id'] == id) return p;
    }
    return null;
  }

  /// Unidades que aún se pueden añadir de un producto (stock menos lo que ya está en la venta).
  int _dispDe(Map<String, Object?> p) => (p['stock'] as int) - _c.cantidadDe(p['id'] as int);

  void _msg(String t, {bool error = false}) {
    Toast.mostrar(context, t, error: error);
  }

  // ---------- Añadir productos ----------
  /// Hoja con la lista de productos: cada toque añade una unidad y la hoja sigue abierta
  /// para añadir varios seguidos.
  Future<void> _abrirSelector() async {
    _buscar.clear();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.lowest,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final q = _buscar.text.toLowerCase().trim();
        final l = _productos.where((p) => q.isEmpty || (p['nombre'] as String).toLowerCase().contains(q)).toList();
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * .75,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
                child: Row(children: [
                  Expanded(
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [
                        Icon(Icons.search, size: 20, color: C.outline),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _buscar,
                            autofocus: true,
                            onChanged: (_) => setS(() {}),
                            style: hanken(14),
                            decoration: InputDecoration(
                              hintText: 'buscar producto',
                              hintStyle: hanken(14, color: C.outline),
                              border: InputBorder.none,
                              isCollapsed: true,
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Listo')),
                ]),
              ),
              Expanded(
                child: l.isEmpty
                    ? Center(child: Text('Sin resultados', style: hanken(14, color: C.outline)))
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        itemCount: l.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final p = l[i];
                          final d = _dispDe(p);
                          final enVenta = _c.cantidadDe(p['id'] as int);
                          return ListTile(
                            enabled: d > 0,
                            contentPadding: EdgeInsets.zero,
                            leading: FotoProducto(
                                imagen: p['imagen'] as String?,
                                size: 44,
                                icono: widget.tienda.iconoProducto,
                                fit: BoxFit.contain),
                            title: Text(p['nombre'] as String,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: hanken(14, w: FontWeight.w600)),
                            subtitle: Text(d > 0 ? '$d uds disponibles' : 'Sin stock',
                                style: hanken(12, color: d > 0 ? C.onSurfaceVar : C.error)),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              if (enVenta > 0) ...[
                                Text('×$enVenta', style: mono(12, color: C.secondary)),
                                const SizedBox(width: 8),
                              ],
                              Text(bs(p['precio_venta'] as num), style: mono(12)),
                            ]),
                            onTap: () {
                              _c.agregar(
                                p['id'] as int,
                                p['nombre'] as String,
                                ((p['precio_capital'] as num?) ?? 0).toDouble(),
                                ((p['precio_venta'] as num?) ?? 0).toDouble(),
                                1,
                              );
                              setS(() {});
                            },
                          );
                        },
                      ),
              ),
            ]),
          ),
        );
      }),
    );
  }

  Future<void> _editarPrecio(int i) async {
    final l = _c.lineas[i];
    final texto = TextEditingController(text: '${l.precio}');
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.lowest,
        title: Text(l.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: hanken(16, w: FontWeight.w600)),
        content: TextField(
          controller: texto,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Precio unitario (Bs)', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.primary),
            onPressed: () => Navigator.pop(ctx, double.tryParse(texto.text.replaceAll(',', '.'))),
            child: const Text('Listo'),
          ),
        ],
      ),
    );
    texto.dispose();
    if (v != null && v >= 0 && i < _c.lineas.length) {
      _c.cambiarPrecio(i, v);
      if (v < l.capital) {
        _msg('Ojo: ${bs(v)} está por debajo del costo (${bs(l.capital)}); esta venta restará ganancia', error: true);
      }
    }
  }

  // ---------- Cobrar ----------
  Future<void> _cobrar() async {
    if (!_hayVenta) return _msg('Añade al menos un producto', error: true);
    if (_vendedor == null) return _msg('Elige un vendedor', error: true);
    if (_pago == 'qr') {
      final ok = await _modalQr();
      if (ok != true) return;
    }
    await _registrar();
  }

  /// Cobro con QR: se muestra el total y el QR subido en Ajustes (la ventana ocupa el 95 % de la
  /// pantalla) y se confirma a mano cuando llega la transferencia. Si no hay QR subido, solo se ve el monto.
  Future<bool?> _modalQr() async {
    final qr = await QrCobro.archivo();
    if (!mounted) return null;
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
                  child: FittedBox(child: Text('Total ${bs(_total)}', style: mono(30, color: C.secondary))),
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

  Future<void> _registrar() async {
    setState(() => _guardando = true);
    final total = _total;
    final imp = _imp;
    final n = _c.lineas.length + (imp > 0 ? 1 : 0);
    try {
      final servicioId = imp > 0 ? await Db.servicioId(widget.tienda.id) : null;
      await Db.registrarVentas(
        idVendedor: _vendedor!,
        tienda: widget.tienda.id,
        pago: _pago,
        lineas: [
          for (final l in _c.lineas) {'id_producto': l.id, 'cantidad': l.cantidad, 'precio_unitario': l.precio},
          if (servicioId != null) {'id_producto': servicioId, 'cantidad': 1, 'precio_unitario': imp},
        ],
      );
      if (!mounted) return;
      _c.limpiar();
      _impCtrl.clear();
      setState(() => _pago = 'efectivo');
      _msg('Venta registrada: $n producto${n == 1 ? '' : 's'} (${bs(total)})');
    } catch (e) {
      if (mounted) _msg(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  // ---------- UI ----------
  BoxDecoration get _caja =>
      BoxDecoration(color: C.lowest, borderRadius: BorderRadius.circular(16), boxShadow: sombraSm);

  @override
  Widget build(BuildContext context) {
    // La venta en curso también se llena desde el inventario (botón +): se redibuja al cambiar.
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => Scaffold(
        backgroundColor: C.surface,
        body: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), children: [
              _pildoraBuscar(),
              if (_conImp) ...[
                const SizedBox(height: 12),
                _filaImp(),
              ],
              const SizedBox(height: 12),
              if (_c.vacio && _imp <= 0)
                _vacio()
              else
                for (var i = 0; i < _c.lineas.length; i++) ...[
                  _fila(i),
                  const SizedBox(height: 8),
                ],
              const SizedBox(height: 4),
              _formaPago(),
              const SizedBox(height: 12),
              _resumen(),
              if (_vendedores.length > 1) ...[
                const SizedBox(height: 12),
                _selectorVendedor(),
              ],
            ]),
          ),
          _barraInferior(),
        ]),
      ),
    );
  }

  Widget _pildoraBuscar() {
    return Material(
      color: C.lowest,
      shape: StadiumBorder(side: BorderSide(color: const Color(0xFF2E9E5B).withValues(alpha: .4), width: 1.5)),
      elevation: .5,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: widget.onAnadir ?? _abrirSelector,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: [
            Icon(Icons.search, size: 20, color: C.onSurfaceVar),
            const SizedBox(width: 8),
            Expanded(child: Text('Buscar y añadir producto...', style: hanken(14, color: C.outline))),
            Icon(Icons.add_circle_outline, size: 22, color: C.secondary),
          ]),
        ),
      ),
    );
  }

  Widget _vacio() => Container(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
        decoration: _caja,
        child: Column(children: [
          Icon(Icons.shopping_basket_outlined, size: 36, color: C.outline),
          const SizedBox(height: 8),
          Text('La venta está vacía', style: hanken(14, w: FontWeight.w600)),
          const SizedBox(height: 2),
          Text('Busca un producto arriba o usa el + del inventario',
              textAlign: TextAlign.center, style: hanken(12, color: C.onSurfaceVar)),
        ]),
      );

  /// Fila anclada de la librería: se anota el total de impresiones y fotocopias (no hay cálculo exacto).
  Widget _filaImp() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: _caja,
      child: Row(children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(12)),
          child: Icon(Icons.print_outlined, size: 26, color: C.secondary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Imp / fotocopias', style: hanken(14, w: FontWeight.w600)),
            Text('Anota el total', style: hanken(12, color: C.onSurfaceVar)),
          ]),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 110,
          child: TextField(
            controller: _impCtrl,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textAlign: TextAlign.right,
            style: mono(16, w: FontWeight.w700),
            decoration: InputDecoration(
              hintText: '0.00',
              prefixText: 'Bs ',
              isDense: true,
              filled: true,
              fillColor: C.containerLow,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
        ),
      ]),
    );
  }

  /// Un producto de la venta: foto, nombre, precio (tocar para cambiarlo), stock y contador.
  Widget _fila(int i) {
    final l = _c.lineas[i];
    final p = _prod(l.id);
    final stock = (p?['stock'] as int?) ?? 0;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: _caja,
      child: Row(children: [
        FotoProducto(
            imagen: p?['imagen'] as String?,
            size: 52,
            icono: widget.tienda.iconoProducto,
            fit: BoxFit.contain),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: hanken(14, w: FontWeight.w600)),
            const SizedBox(height: 3),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 2, children: [
              GestureDetector(
                onTap: () => _editarPrecio(i),
                child: Text('${bs(l.precio)} / unid', style: mono(13, w: FontWeight.w700)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: C.container, borderRadius: BorderRadius.circular(999)),
                child: Text('Stock: $stock', style: hanken(10, w: FontWeight.w600, color: C.secondary)),
              ),
            ]),
          ]),
        ),
        const SizedBox(width: 6),
        PildoraCantidad(
          valor: l.cantidad,
          onMenos: () => _c.sumar(l.id, l.nombre, l.capital, l.precio, -1),
          onMas: l.cantidad < stock ? () => _c.sumar(l.id, l.nombre, l.capital, l.precio, 1) : null,
        ),
      ]),
    );
  }

  Widget _formaPago() {
    Widget opcion(String id, String texto, IconData icono) {
      final on = _pago == id;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _pago = id),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: on ? C.container : C.lowest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: on ? C.primary : Colors.transparent, width: 2),
              boxShadow: sombraSm,
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icono, size: 20, color: C.secondary),
              const SizedBox(width: 8),
              Text(texto, style: hanken(13, w: on ? FontWeight.w700 : FontWeight.w600)),
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('FORMA DE PAGO', style: hanken(11, w: FontWeight.w600, color: C.onSurfaceVar, spacing: .6)),
        const SizedBox(height: 8),
        Row(children: [
          opcion('efectivo', 'Efectivo', Icons.payments_outlined),
          const SizedBox(width: 8),
          opcion('qr', 'QR Simple', Icons.qr_code_2),
        ]),
      ]),
    );
  }

  Widget _resumen() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _caja,
      child: Column(children: [
        Row(children: [
          Text('Artículos en canasta', style: hanken(13, color: C.onSurfaceVar)),
          const Spacer(),
          Text('${_c.unidades} ${_c.unidades == 1 ? 'unidad' : 'unidades'}',
              style: hanken(13, w: FontWeight.w600)),
        ]),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('Total a pagar', style: hanken(16, w: FontWeight.w600)),
          const Spacer(),
          FittedBox(fit: BoxFit.scaleDown, child: Text(bs(_total), style: mono(26, color: C.secondary))),
        ]),
      ]),
    );
  }

  /// Solo aparece si hay más de un vendedor registrado.
  Widget _selectorVendedor() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: _caja,
        child: DropdownButtonHideUnderline(
          child: DropdownButton<int>(
            isExpanded: true,
            value: _vendedor,
            hint: const Text('Elige un vendedor'),
            style: hanken(14),
            icon: const Icon(Icons.person_outline, size: 20),
            items: [
              for (final v in _vendedores)
                DropdownMenuItem(value: v['id'] as int, child: Text('Vendedor: ${v['nombre']}')),
            ],
            onChanged: (v) => setState(() => _vendedor = v),
          ),
        ),
      );

  Widget _barraInferior() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: C.lowest,
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, -2))],
      ),
      child: Row(children: [
        if (_hayVenta) ...[
          SizedBox(
            width: 56,
            height: 56,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                side: BorderSide(color: C.error, width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: _guardando
                  ? null
                  : () {
                      _c.limpiar();
                      setState(_impCtrl.clear);
                    },
              child: Icon(Icons.delete_outline, size: 24, color: C.onSurfaceVar),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: BotonCobro(
            icono: Icons.verified_outlined,
            texto: _pago == 'qr' ? 'Cobrar con QR' : 'Cobrar Mostrador',
            monto: bs(_total),
            onPressed: !_hayVenta ? null : _cobrar,
            cargando: _guardando,
          ),
        ),
      ]),
    );
  }
}
