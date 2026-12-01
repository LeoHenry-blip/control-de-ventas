import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../carrito.dart';
import '../db.dart';
import '../estilos.dart';
import '../toast.dart';
import '../fotos.dart';
import '../tiendas.dart';
import '../widgets_venta.dart';

/// Venta de la librería: en vez de registrar venta por venta, se hace un conteo de lo vendido
/// durante el día. Cada producto tiene un contador (− / +, mantener pulsado salta de 5 en 5,
/// o toca el número para escribirlo) y al final se guarda todo junto: se descuenta el stock y
/// queda como ventas del día. El botón + del inventario suma al mismo conteo.
class ConteoDiaPage extends StatefulWidget {
  final Tienda tienda;
  final Carrito carrito;
  const ConteoDiaPage({super.key, required this.tienda, required this.carrito});
  @override
  State<ConteoDiaPage> createState() => _ConteoDiaPageState();
}

class _ConteoDiaPageState extends State<ConteoDiaPage> {
  List<Map<String, Object?>> _productos = [];
  List<Map<String, Object?>> _vendedores = [];
  Map<int, int> _hoy = {}; // unidades ya guardadas hoy por producto
  double _vendidoHoy = 0; // Bs ya guardados hoy
  final _buscar = TextEditingController();
  int? _vendedor;
  bool _guardando = false;

  Carrito get _c => widget.carrito;

  @override
  void initState() {
    super.initState();
    Db.version.addListener(_cargar);
    _cargar();
  }

  @override
  void dispose() {
    Db.version.removeListener(_cargar);
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final p = await Db.productos(widget.tienda.id);
    final v = await Db.vendedores();
    final h = await Db.vendidoHoy(widget.tienda.id);
    final r = await Db.resumen(widget.tienda.id);
    if (!mounted) return;
    setState(() {
      _productos = p;
      _vendedores = v;
      _hoy = h;
      _vendidoHoy = r['ventasHoy'] ?? 0.0;
      _vendedor ??= v.isNotEmpty ? v.last['id'] as int : null;
    });
  }

  void _msg(String t, {bool error = false}) {
    Toast.mostrar(context, t, error: error);
  }

  // ---------- Contador de un producto ----------
  void _cambiar(Map<String, Object?> p, int delta) {
    _c.sumar(
      p['id'] as int,
      p['nombre'] as String,
      ((p['precio_capital'] as num?) ?? 0).toDouble(),
      ((p['precio_venta'] as num?) ?? 0).toDouble(),
      delta,
    );
  }

  /// Escribir la cantidad directamente (útil cuando se vendieron muchas).
  Future<void> _escribir(Map<String, Object?> p) async {
    final id = p['id'] as int;
    final stock = p['stock'] as int;
    final actual = _c.cantidadDe(id);
    final texto = TextEditingController(text: actual == 0 ? '' : '$actual');
    final n = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.lowest,
        title: Text(p['nombre'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: hanken(16, w: FontWeight.w600)),
        content: TextField(
          controller: texto,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: 'Unidades vendidas hoy',
            helperText: 'Hay $stock en stock',
            border: const OutlineInputBorder(),
          ),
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
    if (n == null) return;
    final nuevo = n.clamp(0, stock);
    if (n > stock) _msg('Solo hay $stock en stock', error: true);
    if (nuevo != actual) _cambiar(p, nuevo - actual);
  }

  // ---------- Guardar ----------
  Future<void> _guardar() async {
    if (_c.vacio) return _msg('Aún no hay nada en el conteo', error: true);
    if (_vendedor == null) return _msg('Elige un vendedor', error: true);

    setState(() => _guardando = true);
    final total = _c.total;
    final unidades = _c.unidades;
    try {
      await Db.registrarVentas(
        idVendedor: _vendedor!,
        tienda: widget.tienda.id,
        lineas: [
          for (final l in _c.lineas) {'id_producto': l.id, 'cantidad': l.cantidad, 'precio_unitario': l.precio}
        ],
      );
      if (!mounted) return;
      _c.limpiar();
      _msg('Conteo guardado: $unidades ${unidades == 1 ? 'unidad' : 'unidades'} (${bs(total)})');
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
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final q = _buscar.text.toLowerCase().trim();
        // Se listan los que tienen stock o ya están en el conteo.
        final lista = _productos.where((p) {
          if (q.isNotEmpty && !(p['nombre'] as String).toLowerCase().contains(q)) return false;
          return (p['stock'] as int) > 0 || _c.cantidadDe(p['id'] as int) > 0;
        }).toList()
          ..sort((a, b) => (a['nombre'] as String).toLowerCase().compareTo((b['nombre'] as String).toLowerCase()));

        return Scaffold(
          backgroundColor: C.surface,
          body: Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), children: [
                _encabezado(),
                const SizedBox(height: 12),
                _estadisticas(),
                const SizedBox(height: 12),
                _busqueda(),
                const SizedBox(height: 12),
                if (lista.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(
                      child: Text(
                        _productos.isEmpty ? 'Aún no hay productos en la librería' : 'Sin resultados',
                        style: hanken(14, color: C.outline),
                      ),
                    ),
                  )
                else
                  for (final p in lista) ...[
                    _fila(p),
                    const SizedBox(height: 8),
                  ],
                if (!_c.vacio && _vendedores.length > 1) ...[
                  const SizedBox(height: 4),
                  _selectorVendedor(),
                ],
              ]),
            ),
            _barraInferior(),
          ]),
        );
      },
    );
  }

  /// Tarjeta de contexto: qué es esta pantalla, la fecha y lo que ya se guardó hoy.
  Widget _encabezado() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: C.container, shape: BoxShape.circle),
          child: Icon(Icons.assignment_turned_in_outlined, size: 20, color: C.onSurface),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Conteo rápido de cierre', style: hanken(14, w: FontWeight.w600)),
            Text('Ya guardado hoy: ${bs(_vendidoHoy)}', style: hanken(12, color: C.onSurfaceVar)),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: C.container, borderRadius: BorderRadius.circular(999)),
          child: Text(fechaCorta(DateTime.now()), style: hanken(11, w: FontWeight.w600, color: C.secondary)),
        ),
      ]),
    );
  }

  /// Dos cuadros: unidades contadas y total estimado del conteo en curso.
  Widget _estadisticas() {
    Widget caja(String titulo, String valor, {Color? color, String? sufijo}) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: _caja,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: hanken(10, w: FontWeight.w600, color: C.onSurfaceVar, spacing: .5)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(valor, style: mono(24, w: FontWeight.w700, color: color)),
                  if (sufijo != null) ...[
                    const SizedBox(width: 4),
                    Text(sufijo, style: hanken(11, w: FontWeight.w600, color: C.secondary)),
                  ],
                ]),
              ),
            ]),
          ),
        );

    return Row(children: [
      caja('UNIDADES CONTADAS', '${_c.unidades}', sufijo: _c.unidades == 1 ? 'artículo' : 'artículos'),
      const SizedBox(width: 8),
      caja('TOTAL ESTIMADO', bs(_c.total), color: C.secondary),
    ]);
  }

  Widget _busqueda() {
    return Container(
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
              hintText: 'Buscar producto para contar...',
              hintStyle: hanken(14, color: C.outline),
              border: InputBorder.none,
              isCollapsed: true,
            ),
          ),
        ),
        if (_buscar.text.isNotEmpty)
          GestureDetector(
            onTap: () => setState(_buscar.clear),
            child: Icon(Icons.close, size: 18, color: C.outline),
          ),
      ]),
    );
  }

  Widget _fila(Map<String, Object?> p) {
    final id = p['id'] as int;
    final stock = p['stock'] as int;
    final n = _c.cantidadDe(id);
    final yaHoy = _hoy[id] ?? 0;
    final precio = ((p['precio_venta'] as num?) ?? 0).toDouble();

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: _caja,
      child: Row(children: [
        FotoProducto(
            imagen: p['imagen'] as String?,
            size: 48,
            icono: widget.tienda.iconoProducto,
            fit: BoxFit.contain),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p['nombre'] as String,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: hanken(14, w: FontWeight.w600)),
            Text(
              '${bs(precio)} / unid · $stock en stock${yaHoy > 0 ? ' · hoy $yaHoy' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: hanken(12, color: C.onSurfaceVar),
            ),
            if (n > 0)
              Text('Subtotal: ${bs(precio * n)}', style: hanken(12, w: FontWeight.w600, color: C.secondary)),
          ]),
        ),
        const SizedBox(width: 6),
        PildoraCantidad(
          valor: n,
          onMenos: n > 0 ? () => _cambiar(p, -1) : null,
          onMas: n < stock ? () => _cambiar(p, 1) : null,
          onMenosLargo: n > 0 ? () => _cambiar(p, -(n >= 5 ? 5 : n)) : null,
          onMasLargo: n < stock ? () => _cambiar(p, (stock - n >= 5) ? 5 : (stock - n)) : null,
          onTapValor: () => _escribir(p),
        ),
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
    final hay = !_c.vacio;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: C.lowest,
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, -2))],
      ),
      child: Row(children: [
        if (hay) ...[
          SizedBox(
            height: 56,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: _guardando ? null : _c.limpiar,
              child: const Text('Vaciar'),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: BotonCobro(
            icono: Icons.inventory_2_outlined,
            texto: 'Guardar conteo del día',
            monto: bs(_c.total),
            onPressed: hay ? _guardar : null,
            cargando: _guardando,
          ),
        ),
      ]),
    );
  }
}
