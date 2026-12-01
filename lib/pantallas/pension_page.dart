import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../carrito.dart';
import '../db.dart';
import '../estilos.dart';
import '../toast.dart';
import '../fotos.dart';
import '../recarga.dart';
import '../tiendas.dart';
import '../widgets_venta.dart';

/// Venta de la pensión, igual que la de la licorería y la librería: todo es un artículo del
/// inventario (el almuerzo también). Se añade con el + de las tarjetas o buscando aquí, cada
/// línea tiene su contador − / + y su precio editable (descuento), se elige la forma de pago
/// (efectivo o QR) y se cobra: se registra todo junto.
/// La pensión no controla stock: registrar una venta no descuenta nada.
class PensionPage extends StatefulWidget {
  /// Venta en curso de la pensión: se comparte con el inventario (botón + de cada tarjeta).
  final Carrito carrito;

  /// false mientras la sección está oculta: no se recarga hasta que se vuelva a mostrar.
  final bool activa;
  const PensionPage({super.key, required this.carrito, this.activa = true});
  @override
  State<PensionPage> createState() => _PensionPageState();
}

class _PensionPageState extends State<PensionPage> with RecargaVisible<PensionPage> {
  List<Map<String, Object?>> _productos = [];
  final _buscar = TextEditingController();
  String _pago = 'efectivo'; // 'efectivo' o 'qr'
  bool _guardando = false;

  Carrito get _c => widget.carrito;

  @override
  void initState() {
    super.initState();
    iniciarRecarga();
  }

  @override
  void didUpdateWidget(PensionPage anterior) {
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
    super.dispose();
  }

  Future<void> _cargar() async {
    final p = await Db.productos(Tienda.pension.id);
    if (!mounted) return;
    setState(() => _productos = p);
    // Si se borró un producto, se quita de la venta en curso.
    for (var i = _c.lineas.length - 1; i >= 0; i--) {
      if (!p.any((e) => e['id'] == _c.lineas[i].id)) _c.quitarEn(i);
    }
  }

  // ---------- Cálculos ----------
  double _precioDe(Map<String, Object?> p) => ((p['precio_venta'] as num?) ?? 0).toDouble();
  double _capitalDe(Map<String, Object?> p) => ((p['precio_capital'] as num?) ?? 0).toDouble();

  Map<String, Object?>? _prod(int id) {
    for (final p in _productos) {
      if (p['id'] == id) return p;
    }
    return null;
  }

  double get _total => _c.total;
  bool get _hayVenta => !_c.vacio;

  void _msg(String t, {bool error = false}) {
    Toast.mostrar(context, t, error: error);
  }

  /// Deja un producto con [n] unidades en la venta en curso (la misma que llena el + del inventario).
  void _fijar(int id, String nombre, double capital, double precio, int n) {
    final v = n.clamp(0, 9999);
    final actual = _c.cantidadDe(id);
    if (v == actual) return;
    _c.sumar(id, nombre, capital, precio, v - actual);
  }

  // ---------- Añadir artículos ----------
  /// Hoja con la lista de productos de la pensión: cada toque añade una unidad y la hoja sigue
  /// abierta para añadir varios seguidos.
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
                          final id = p['id'] as int;
                          final enVenta = _c.cantidadDe(id);
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: FotoProducto(
                                imagen: p['imagen'] as String?,
                                size: 44,
                                icono: Tienda.pension.iconoProducto,
                                fit: BoxFit.contain),
                            title: Text(p['nombre'] as String,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: hanken(14, w: FontWeight.w600)),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              if (enVenta > 0) ...[
                                Text('×$enVenta', style: mono(12, color: C.secondary)),
                                const SizedBox(width: 8),
                              ],
                              Text(bs(_precioDe(p)), style: mono(12)),
                            ]),
                            onTap: () {
                              _fijar(id, p['nombre'] as String, _capitalDe(p), _precioDe(p), enVenta + 1);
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
    if (v != null && v >= 0 && i < _c.lineas.length) _c.cambiarPrecio(i, v);
  }

  /// Escribir la cantidad directamente.
  Future<void> _escribir(String titulo, int actual, ValueChanged<int> alCambiar) async {
    final texto = TextEditingController(text: actual == 0 ? '' : '$actual');
    final n = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.lowest,
        title: Text(titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: hanken(16, w: FontWeight.w600)),
        content: TextField(
          controller: texto,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: 'Cantidad', border: OutlineInputBorder()),
          onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v) ?? 0),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: C.primary),
            onPressed: () => Navigator.pop(ctx, int.tryParse(texto.text) ?? 0),
            child: const Text('Listo'),
          ),
        ],
      ),
    );
    texto.dispose();
    if (n != null) alCambiar(n);
  }

  // ---------- Cobrar ----------
  Future<void> _cobrar() async {
    if (!_hayVenta) return _msg('Añade al menos un producto', error: true);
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
    final n = _c.lineas.length;
    final extras = <Map<String, Object?>>[
      for (final l in _c.lineas)
        {'nombre': l.nombre, 'cantidad': l.cantidad, 'precio': l.precio, 'capital': l.capital},
    ];
    try {
      await Db.registrarPension(almuerzos: 0, precioAlmuerzo: 0, pago: _pago, extras: extras);
      if (!mounted) return;
      _c.limpiar();
      setState(() => _pago = 'efectivo');
      _msg('Venta registrada: $n producto${n == 1 ? '' : 's'} (${bs(total)})');
    } catch (e) {
      if (mounted) _msg('No se pudo registrar: $e', error: true);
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
              const SizedBox(height: 12),
              if (_c.vacio)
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
        onTap: _abrirSelector,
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

  /// Un producto de la venta: foto, nombre, precio (tocar para cambiarlo) y contador.
  /// Mantener pulsado − / + salta de 5 en 5 y tocar el número permite escribirlo.
  Widget _fila(int i) {
    final l = _c.lineas[i];
    final p = _prod(l.id);
    final n = l.cantidad;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: _caja,
      child: Row(children: [
        FotoProducto(
            imagen: p?['imagen'] as String?,
            size: 52,
            icono: Tienda.pension.iconoProducto,
            fit: BoxFit.contain),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: hanken(14, w: FontWeight.w600)),
            const SizedBox(height: 3),
            GestureDetector(
              onTap: () => _editarPrecio(i),
              child: Text('${bs(l.precio)} / unid', style: mono(13, w: FontWeight.w700)),
            ),
          ]),
        ),
        const SizedBox(width: 6),
        PildoraCantidad(
          valor: n,
          onMenos: n > 0 ? () => _fijar(l.id, l.nombre, l.capital, l.precio, n - 1) : null,
          onMas: () => _fijar(l.id, l.nombre, l.capital, l.precio, n + 1),
          onMenosLargo: n > 0 ? () => _fijar(l.id, l.nombre, l.capital, l.precio, n - 5) : null,
          onMasLargo: () => _fijar(l.id, l.nombre, l.capital, l.precio, n + 5),
          onTapValor: () => _escribir(l.nombre, n, (v) => _fijar(l.id, l.nombre, l.capital, l.precio, v)),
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
              onPressed: _guardando ? null : _c.limpiar,
              child: Icon(Icons.delete_outline, size: 24, color: C.onSurfaceVar),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: BotonCobro(
            icono: Icons.verified_outlined,
            texto: _pago == 'qr' ? 'Cobrar con QR' : 'Cobrar',
            monto: bs(_total),
            onPressed: !_hayVenta ? null : _cobrar,
            cargando: _guardando,
          ),
        ),
      ]),
    );
  }
}
