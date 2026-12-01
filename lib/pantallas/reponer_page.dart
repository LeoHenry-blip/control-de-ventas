import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../db.dart';
import '../estilos.dart';
import '../toast.dart';
import '../fotos.dart';
import '../recarga.dart';
import '../tiendas.dart';
import 'productos_page.dart' show Filtro;

/// Una línea de la reposición en curso.
class _Linea {
  final int id;
  final String nombre;
  final int cantidad;
  final double total; // costo total pagado por todas las unidades
  final double venta; // nuevo precio de venta que se aplicará
  _Linea(this.id, this.nombre, this.cantidad, this.total, this.venta);

  double get precio => total / cantidad; // por unidad
  double get subtotal => total;
}

/// Estado de un producto (stock, costo y precio de venta) tras aplicar las líneas ya añadidas.
class _Est {
  final int stock;
  final double costo;
  final double venta;
  const _Est(this.stock, this.costo, this.venta);
}

/// Reponer inventario: se compran productos a un precio nuevo y se recalcula el costo
/// con el promedio ponderado:
///   costo nuevo = (stock × costo actual + cantidad × precio pagado) / (stock + cantidad)
/// El precio de venta se sugiere manteniendo el margen y se puede editar.
class ReponerPage extends StatefulWidget {
  /// Tienda cuyos productos se reponen (licorería o librería).
  final Tienda tienda;

  /// false mientras la sección está oculta: no se recarga hasta que se vuelva a mostrar.
  final bool activa;
  const ReponerPage({super.key, required this.tienda, this.activa = true});
  @override
  State<ReponerPage> createState() => _ReponerPageState();
}

class _ReponerPageState extends State<ReponerPage> with RecargaVisible<ReponerPage> {
  List<Map<String, Object?>> _productos = [];
  List<Map<String, Object?>> _usuarios = [];
  List<Map<String, Object?>> _categorias = [];
  int? _cat; // categoría elegida en la lista de productos (null = todas)
  Filtro _filtro = Filtro.todos;
  bool _verTodo = false; // lista de productos añadidos: false = últimos 3, true = completa
  final _buscar = TextEditingController();
  final _cant = TextEditingController(text: '1');
  final _total = TextEditingController();
  final _venta = TextEditingController();
  final _obs = TextEditingController();
  final List<_Linea> _carrito = [];

  Map<String, Object?>? _sel;
  int? _usuario;
  bool _ventaEditada = false; // si el usuario tocó el precio de venta, ya no se sobrescribe
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    iniciarRecarga();
  }

  @override
  void didUpdateWidget(ReponerPage anterior) {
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
    _cant.dispose();
    _total.dispose();
    _venta.dispose();
    _obs.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final p = await Db.productos(widget.tienda.id);
    final u = await Db.vendedores();
    List<Map<String, Object?>> cs;
    try {
      cs = await Db.categorias(widget.tienda.id);
    } catch (_) {
      cs = []; // si las categorías fallan, la lista igual funciona
    }
    if (!mounted) return;
    setState(() {
      _productos = p;
      _categorias = cs;
      _usuarios = u;
      _usuario ??= u.isNotEmpty ? u.last['id'] as int : null;
      if (_sel != null) {
        final nuevo = p.where((e) => e['id'] == _sel!['id']);
        _sel = nuevo.isEmpty ? null : nuevo.first;
      }
    });
  }

  // ---------- Cálculos ----------
  Map<String, Object?>? _prod(int id) {
    for (final p in _productos) {
      if (p['id'] == id) return p;
    }
    return null;
  }

  /// Stock, costo y precio de venta de un producto después de las líneas ya añadidas.
  _Est _estadoDe(int id) {
    final p = _prod(id);
    var s = (p?['stock'] as num?)?.toInt() ?? 0;
    var c = (p?['precio_capital'] as num?)?.toDouble() ?? 0;
    var v = (p?['precio_venta'] as num?)?.toDouble() ?? 0;
    for (final l in _carrito.where((l) => l.id == id)) {
      c = Db.costoPromedio(s, c, l.cantidad, l.precio);
      s += l.cantidad;
      v = l.venta;
    }
    return _Est(s, c, v);
  }

  int get _cantNum => int.tryParse(_cant.text) ?? 0;
  /// Costo total que se pagó por todas las unidades (lo que escribe el usuario).
  double? get _totalNum => double.tryParse(_total.text.replaceAll(',', '.'));

  /// Precio por unidad = costo total ÷ unidades (se calcula solo).
  double? get _precioUnidad {
    final t = _totalNum;
    return (t == null || t <= 0 || _cantNum < 1) ? null : t / _cantNum;
  }

  double? get _ventaNum => double.tryParse(_venta.text.replaceAll(',', '.'));
  _Est? get _est => _sel == null ? null : _estadoDe(_sel!['id'] as int);

  /// Costo promedio que tendría el producto con la compra que está en la calculadora.
  double get _costoNuevo {
    final e = _est;
    if (e == null) return 0;
    final p = _precioUnidad;
    if (p == null) return e.costo;
    return Db.costoPromedio(e.stock, e.costo, _cantNum, p);
  }

  /// Precio de venta sugerido: mantiene el margen que ya tenías sobre el costo.
  double? get _sugerido {
    final e = _est;
    if (e == null) return null;
    var v = e.venta;
    if (e.costo > 0) v = e.venta * _costoNuevo / e.costo;
    v = (v * 2).round() / 2; // al 0.50 más cercano
    return v < _costoNuevo ? _costoNuevo : v;
  }

  double get _subtotalActual => _totalNum ?? 0;
  double get _gananciaUnidad => (_ventaNum ?? 0) - _costoNuevo;
  double get _totalCarrito => _carrito.fold(0.0, (s, l) => s + l.subtotal);
  double get _totalConActual => _totalCarrito + (_sel != null ? _subtotalActual : 0);

  void _recalc() {
    if (_ventaEditada || _sel == null) return;
    final s = _sugerido;
    if (s != null) _venta.text = s.toStringAsFixed(2);
  }

  void _msg(String t, {bool error = false}) {
    Toast.mostrar(context, t, error: error);
  }

  // ---------- Acciones ----------
  void _elegir(Map<String, Object?> p) {
    setState(() {
      _sel = p;
      _ventaEditada = false;
      _cant.text = '1';
      _total.clear();
      _recalc();
    });
  }

  void _cambiarCant(int d) {
    final n = (_cantNum + d).clamp(1, 99999);
    setState(() {
      _cant.text = '$n';
      _recalc();
    });
  }

  Future<void> _abrirSelector() async {
    _buscar.clear();
    _cat = null;
    _filtro = Filtro.todos;
    final p = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.lowest,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final q = _buscar.text.toLowerCase().trim();
        int st(Map<String, Object?> p) => (p['stock'] as num?)?.toInt() ?? 0;
        final nBajo = _productos.where((p) => st(p) > 0 && st(p) <= 3).length;
        final nSin = _productos.where((p) => st(p) == 0).length;
        final l = _productos.where((p) {
          if (q.isNotEmpty && !(p['nombre'] as String).toLowerCase().contains(q)) return false;
          if (_cat != null && p['categoria_id'] != _cat) return false;
          switch (_filtro) {
            case Filtro.todos:
              return true;
            case Filtro.bajo:
              return st(p) > 0 && st(p) <= 3;
            case Filtro.sin:
              return st(p) == 0;
          }
        }).toList();
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SizedBox(
            // La hoja completa (lista + teclado) llega como máximo al 90 % de la pantalla.
            height: MediaQuery.of(ctx).size.height * .90 - MediaQuery.of(ctx).viewInsets.bottom,
            child: Column(children: [
              // Botón centrado para ocultar la lista.
              SizedBox(
                height: 40,
                width: double.infinity,
                child: IconButton(
                  tooltip: 'Ocultar lista',
                  onPressed: () => Navigator.pop(ctx),
                  icon: Icon(Icons.keyboard_arrow_down, size: 30, color: C.onSurfaceVar),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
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
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(children: [
                  _chip('Todos (${_productos.length})', _filtro == Filtro.todos && _cat == null,
                      () => setS(() {
                            _filtro = Filtro.todos;
                            _cat = null;
                          })),
                  for (final c in _categorias)
                    _chip('${c['nombre']}', _cat == c['id'],
                        () => setS(() {
                              _filtro = Filtro.todos;
                              _cat = c['id'] as int;
                            })),
                  _chip('Bajo stock ($nBajo)', _filtro == Filtro.bajo,
                      () => setS(() {
                            _filtro = Filtro.bajo;
                            _cat = null;
                          }),
                      punto: true),
                  _chip('Sin stock ($nSin)', _filtro == Filtro.sin,
                      () => setS(() {
                            _filtro = Filtro.sin;
                            _cat = null;
                          })),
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
                          final e = _estadoDe(p['id'] as int);
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: FotoProducto(
                                imagen: p['imagen'] as String?,
                                size: 48,
                                icono: widget.tienda.iconoProducto,
                                fit: BoxFit.contain),
                            title: Text(p['nombre'] as String,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: hanken(14, w: FontWeight.w600)),
                            subtitle: Text('${e.stock} uds · costo ${bs(e.costo)}',
                                style: hanken(12, color: C.onSurfaceVar)),
                            trailing: Text(bs(e.venta), style: mono(12)),
                            onTap: () => Navigator.pop(ctx, p),
                          );
                        },
                      ),
              ),
            ]),
          ),
        );
      }),
    );
    if (p != null) _elegir(p);
  }

  /// Pasa la compra de la calculadora a la lista. Devuelve false si algo no es válido.
  bool _agregarActual() {
    final p = _sel;
    final tot = _totalNum;
    final ven = _ventaNum;
    if (p == null) {
      _msg('Elige un producto', error: true);
      return false;
    }
    if (_cantNum < 1) {
      _msg('La cantidad debe ser al menos 1', error: true);
      return false;
    }
    if (tot == null || tot <= 0) {
      _msg('Escribe el costo total de la compra', error: true);
      return false;
    }
    if (ven == null || ven <= 0) {
      _msg('Revisa el precio de venta', error: true);
      return false;
    }
    setState(() {
      _carrito.add(_Linea(p['id'] as int, p['nombre'] as String, _cantNum, tot, ven));
      _sel = null;
      _cant.text = '1';
      _total.clear();
      _venta.clear();
      _ventaEditada = false;
    });
    return true;
  }

  /// Sin producto elegido abre la lista; con producto lo agrega y abre la lista para el siguiente.
  void _anadir() {
    if (_sel == null) {
      _abrirSelector();
      return;
    }
    if (_agregarActual()) _abrirSelector();
  }

  Future<void> _registrar() async {
    if (_sel != null && !_agregarActual()) return;
    if (_carrito.isEmpty) return _msg('Añade al menos un producto', error: true);
    if (_usuario == null) return _msg('Elige quién registra', error: true);

    setState(() => _guardando = true);
    final total = _totalCarrito;
    final n = _carrito.length;
    try {
      await Db.registrarReinversion(
        idUsuario: _usuario!,
        tienda: widget.tienda.id,
        observacion: _obs.text.trim(),
        lineas: [
          for (final l in _carrito)
            {
              'producto_id': l.id,
              'cantidad': l.cantidad,
              'costo_total': l.total,
              'precio_venta': l.venta,
            }
        ],
      );
      if (!mounted) return;
      setState(() {
        _carrito.clear();
        _obs.clear();
      });
      _msg('Reposición registrada: $n producto${n == 1 ? '' : 's'} (${bs(total)})');
    } catch (e) {
      if (mounted) _msg(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  // ---------- UI ----------
  BoxDecoration get _caja =>
      BoxDecoration(color: C.lowest, borderRadius: BorderRadius.circular(12), boxShadow: sombraSm);

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), children: [
          _pantalla(),
          const SizedBox(height: 12),
          _listaCompra(),
          if (_sel != null) ...[
            const SizedBox(height: 12),
            _productoElegido(),
          ],
          const SizedBox(height: 12),
          _controles(),
          if (_carrito.isNotEmpty || _sel != null) ...[
            const SizedBox(height: 12),
            _selectorUsuario(),
          ],
        ]),
      ),
      _barraInferior(),
    ]);
  }

  Widget _chip(String texto, bool on, VoidCallback elegir, {bool punto = false}) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: elegir,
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

  /// Cuadro negro: solo el total a invertir.
  Widget _pantalla() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Text('Total a invertir', style: hanken(14, color: Colors.white70)),
        const Spacer(),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(bs(_totalConActual), style: mono(28, color: Colors.white)),
        ),
      ]),
    );
  }

  /// Tarjeta con los productos añadidos (nombre / costo / total): muestra los últimos 3 y,
  /// al tocarla, la lista completa.
  Widget _listaCompra() {
    final pendiente = _sel != null;
    final n = _carrito.length + (pendiente ? 1 : 0);
    const maxVisibles = 3;
    final hayMas = n > maxVisibles;
    final inicio = (!_verTodo && hayMas) ? n - maxVisibles : 0;

    Widget fila(String nombre, String detalle, double total, {VoidCallback? quitar, bool tenue = false}) =>
        Opacity(
          opacity: tenue ? .55 : 1,
          child: Row(children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: hanken(14, w: FontWeight.w600)),
                  Text(detalle, style: hanken(12, color: C.onSurfaceVar)),
                ]),
              ),
            ),
            Text(bs(total), style: mono(14, w: FontWeight.w700)),
            SizedBox(
              width: 40,
              height: 40,
              child: quitar == null
                  ? null
                  : IconButton(
                      tooltip: 'Quitar',
                      icon: Icon(Icons.close, size: 18, color: C.outline),
                      onPressed: quitar,
                    ),
            ),
          ]),
        );

    final filas = <Widget>[];
    for (var i = inicio; i < n; i++) {
      if (i < _carrito.length) {
        final l = _carrito[i];
        filas.add(fila(l.nombre, '${l.cantidad} × ${bs(l.precio)}', l.total,
            quitar: () => setState(() => _carrito.removeAt(i))));
      } else {
        filas.add(fila(_sel!['nombre'] as String, '$_cantNum × ${bs(_precioUnidad)} · sin añadir', _subtotalActual,
            tenue: true));
      }
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
      decoration: _caja,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: hayMas ? () => setState(() => _verTodo = !_verTodo) : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(right: 10, bottom: 2),
              child: Row(children: [
                Text('Productos ($n)', style: hanken(12, w: FontWeight.w700, color: C.onSurfaceVar, spacing: .6)),
                const Spacer(),
                if (hayMas) ...[
                  Text(_verTodo ? 'Ver menos' : 'Ver todos',
                      style: hanken(12, w: FontWeight.w600, color: C.secondary)),
                  Icon(_verTodo ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                      size: 18, color: C.secondary),
                ],
              ]),
            ),
            if (n == 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('Pulsa Añadir para elegir productos', style: hanken(13, color: C.outline)),
              )
            else
              ...filas,
          ]),
        ),
      ]),
    );
  }

  /// Recuadro pequeño: producto, stock y costo actual; a la derecha costo nuevo y ganancia por unidad.
  Widget _productoElegido() {
    final e = _est!;
    return Material(
      color: C.lowest,
      borderRadius: BorderRadius.circular(12),
      elevation: 0.5,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _abrirSelector,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_sel!['nombre'] as String,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: hanken(15, w: FontWeight.w600)),
                Text('${e.stock} uds · costo ${bs(e.costo)}', style: hanken(12, color: C.onSurfaceVar)),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('Costo ${bs(_costoNuevo)}', style: mono(14)),
              Text('Ganancia/u ${bs(_gananciaUnidad)}',
                  style: hanken(12, color: _gananciaUnidad < 0 ? C.error : C.onSurfaceVar)),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _controles() {
    final activo = _sel != null;
    final sug = _sugerido;
    final pu = _precioUnidad;

    Widget boton(IconData i, VoidCallback f) => Material(
          color: C.containerLow,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: f,
            child: SizedBox(width: 48, height: 48, child: Icon(i, color: C.secondary)),
          ),
        );

    return Opacity(
      opacity: activo ? 1 : .5,
      child: IgnorePointer(
        ignoring: !activo,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: _caja,
          child: Column(children: [
            Row(children: [
              Text('Unidades', style: hanken(14, w: FontWeight.w500)),
              const Spacer(),
              boton(Icons.remove, () => _cambiarCant(-1)),
              SizedBox(
                width: 80,
                child: TextField(
                  controller: _cant,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: mono(20),
                  decoration: const InputDecoration(border: InputBorder.none, isDense: true),
                  onChanged: (_) => setState(_recalc),
                ),
              ),
              boton(Icons.add, () => _cambiarCant(1)),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _total,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Costo total de la compra (Bs)', border: OutlineInputBorder()),
              onChanged: (_) => setState(_recalc),
            ),
            const SizedBox(height: 10),
            // Operación automática: costo total ÷ unidades = precio por unidad.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                Expanded(
                  child: Text(
                    pu == null ? 'Costo total ÷ unidades' : '${bs(_totalNum)} ÷ $_cantNum uds',
                    style: hanken(13, color: C.onSurfaceVar),
                  ),
                ),
                Text(pu == null ? '= —' : '= ${bs(pu)} c/u', style: mono(15, color: C.secondary)),
              ]),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _venta,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Nuevo precio de venta (Bs)',
                helperText: sug == null ? null : 'Sugerido ${bs(sug)} (mantiene tu margen)',
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() => _ventaEditada = true),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _selectorUsuario() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: _caja,
        child: DropdownButtonHideUnderline(
          child: DropdownButton<int>(
            isExpanded: true,
            value: _usuario,
            hint: const Text('¿Quién registra?'),
            style: hanken(14),
            icon: const Icon(Icons.person_outline, size: 20),
            items: [
              for (final u in _usuarios)
                DropdownMenuItem(value: u['id'] as int, child: Text('Registra: ${u['nombre']}')),
            ],
            onChanged: (v) => setState(() => _usuario = v),
          ),
        ),
      );

  Widget _barraInferior() {
    final hayAlgo = _carrito.isNotEmpty || _sel != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: C.lowest,
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, -2))],
      ),
      child: Row(children: [
        if (hayAlgo) ...[
          Expanded(
            flex: 1,
            child: SizedBox(
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: C.secondary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _guardando ? null : _registrar,
                child: _guardando
                    ? const SizedBox(
                        width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : FittedBox(
                        child: Text('Reponer · ${bs(_totalConActual)}',
                            style: hanken(15, w: FontWeight.w600, color: Colors.white)),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          flex: 1,
          child: SizedBox(
            height: 52,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: C.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _guardando ? null : _anadir,
              icon: const Icon(Icons.add_shopping_cart),
              label: Text('Añadir', style: hanken(15, w: FontWeight.w600, color: Colors.white)),
            ),
          ),
        ),
      ]),
    );
  }
}
