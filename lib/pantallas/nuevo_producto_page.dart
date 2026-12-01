import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../db.dart';
import '../estilos.dart';
import '../toast.dart';
import '../fotos.dart';
import '../tiendas.dart';

/// Nuevo producto: igual que reponer, el costo se calcula solo
/// (costo total ÷ unidades = costo por unidad), tú defines el precio de venta
/// y puedes cargar la foto ahí mismo. El producto queda en la [tienda] indicada.
class NuevoProductoPage extends StatefulWidget {
  final Tienda tienda;
  const NuevoProductoPage({super.key, this.tienda = Tienda.licoreria});
  @override
  State<NuevoProductoPage> createState() => _NuevoProductoPageState();
}

class _NuevoProductoPageState extends State<NuevoProductoPage> {
  final _nombre = TextEditingController();
  final _cant = TextEditingController(text: '1');
  final _total = TextEditingController();
  final _venta = TextEditingController();
  final _capital = TextEditingController(); // pensión: costo de capital por plato
  XFile? _foto;
  bool _guardando = false;

  @override
  void dispose() {
    _nombre.dispose();
    _cant.dispose();
    _total.dispose();
    _venta.dispose();
    _capital.dispose();
    super.dispose();
  }

  // ---------- Cálculos ----------
  /// La pensión no controla stock: un plato no lleva unidades, solo su costo de capital (lo que cuesta prepararlo).
  bool get _pension => widget.tienda == Tienda.pension;
  double? get _capitalNum => double.tryParse(_capital.text.replaceAll(',', '.').trim());
  int get _cantNum => int.tryParse(_cant.text) ?? 0;
  double? get _totalNum => double.tryParse(_total.text.replaceAll(',', '.'));
  double? get _ventaNum => double.tryParse(_venta.text.replaceAll(',', '.'));

  /// Costo por unidad = costo total ÷ unidades (se calcula solo, a 2 decimales).
  double? get _costoUnidad {
    final t = _totalNum;
    if (t == null || t <= 0 || _cantNum < 1) return null;
    return (t / _cantNum * 100).round() / 100;
  }

  double? get _gananciaUnidad {
    final c = _pension ? _capitalNum : _costoUnidad, v = _ventaNum;
    return (c == null || v == null) ? null : v - c;
  }

  void _msg(String t, {bool error = false}) {
    Toast.mostrar(context, t, error: error);
  }

  void _cambiarCant(int d) => setState(() => _cant.text = '${(_cantNum + d).clamp(1, 99999)}');

  // ---------- Foto ----------
  Future<void> _elegirFoto() async {
    final accion = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.lowest,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 12),
          if (Fotos.hayCamara)
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Tomar foto'),
              onTap: () => Navigator.pop(ctx, 'camara'),
            ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Elegir de la galería'),
            onTap: () => Navigator.pop(ctx, 'galeria'),
          ),
          if (_foto != null)
            ListTile(
              leading: Icon(Icons.delete_outline, color: C.error),
              title: Text('Quitar foto', style: hanken(16, color: C.error)),
              onTap: () => Navigator.pop(ctx, 'quitar'),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (accion == null) return;
    if (accion == 'quitar') {
      setState(() => _foto = null);
      return;
    }
    try {
      final x = await Fotos.elegir(accion == 'camara' ? ImageSource.camera : ImageSource.gallery);
      if (x != null && mounted) setState(() => _foto = x);
    } catch (e) {
      if (mounted) _msg('No se pudo cargar la foto: $e', error: true);
    }
  }

  // ---------- Guardar ----------
  Future<void> _guardar() async {
    final nombre = _nombre.text.trim();
    final double? costo = _pension ? _capitalNum : _costoUnidad;
    final venta = _ventaNum;
    if (nombre.isEmpty) return _msg('Escribe el nombre del producto', error: true);
    if (!_pension && _cantNum < 1) return _msg('Las unidades deben ser al menos 1', error: true);
    if (costo == null || costo < 0) {
      return _msg(_pension ? 'Escribe el costo de capital del plato' : 'Escribe el costo total de la compra',
          error: true);
    }
    if (venta == null || venta <= 0) return _msg('Escribe el precio de venta', error: true);

    setState(() => _guardando = true);
    int? id;
    try {
      id = await Db.guardarProducto({
        'nombre': nombre,
        'precio_capital': costo,
        'precio_venta': venta,
        'stock': _pension ? 0 : _cantNum,
      }, tienda: widget.tienda.id);
    } catch (e) {
      if (mounted) {
        _msg(e.toString().replaceFirst('Exception: ', ''), error: true);
        setState(() => _guardando = false);
      }
      return;
    }
    // El producto ya está guardado; si la foto falla se puede cargar luego desde el engranaje.
    String? avisoFoto;
    if (_foto != null) {
      try {
        await Fotos.guardarDesde(id, _foto!.path, null);
      } catch (e) {
        avisoFoto = 'Producto guardado, pero la foto no se pudo guardar. Cárgala desde el engranaje.';
      }
    }
    if (!mounted) return;
    Navigator.pop(context, avisoFoto ?? 'ok');
  }

  // ---------- UI ----------
  BoxDecoration get _caja =>
      BoxDecoration(color: C.lowest, borderRadius: BorderRadius.circular(12), boxShadow: sombraSm);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.surface,
      appBar: AppBar(
        backgroundColor: C.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text('Nuevo producto · ${widget.tienda.nombre}', style: hanken(18, w: FontWeight.w600)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
        Center(child: _fotoBox()),
        const SizedBox(height: 16),
        TextField(
          controller: _nombre,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Nombre del producto', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        if (_pension)
          _capitalPlato()
        else
          _compra(),
        const SizedBox(height: 12),
        _precioVenta(),
      ]),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(
            color: C.lowest,
            boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, -2))],
          ),
          child: SizedBox(
            height: 52,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: C.secondary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _guardando ? null : _guardar,
              icon: _guardando
                  ? const SizedBox(
                      width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check),
              label: Text('Guardar producto', style: hanken(15, w: FontWeight.w600, color: Colors.white)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _fotoBox() {
    return GestureDetector(
      onTap: _elegirFoto,
      child: Container(
        width: 140,
        height: 140,
        decoration: BoxDecoration(
          color: C.container,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: C.outline.withValues(alpha: .4)),
        ),
        clipBehavior: Clip.antiAlias,
        child: _foto == null
            ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.add_a_photo_outlined, size: 34, color: C.secondary),
                const SizedBox(height: 6),
                Text('Agregar foto', style: hanken(13, w: FontWeight.w500, color: C.secondary)),
              ])
            : Stack(fit: StackFit.expand, children: [
                Image.file(File(_foto!.path), fit: BoxFit.cover),
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: Colors.black54,
                    child: const Icon(Icons.edit, size: 15, color: Colors.white),
                  ),
                ),
              ]),
      ),
    );
  }

  /// Unidades + costo total, con el costo por unidad calculado automáticamente.
  Widget _compra() {
    final cu = _costoUnidad;

    Widget boton(IconData i, VoidCallback f) => Material(
          color: C.containerLow,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: f,
            child: SizedBox(width: 48, height: 48, child: Icon(i, color: C.secondary)),
          ),
        );

    return Container(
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
              onChanged: (_) => setState(() {}),
            ),
          ),
          boton(Icons.add, () => _cambiarCant(1)),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: _total,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Costo total de la compra (Bs)', border: OutlineInputBorder()),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        // Operación automática: costo total ÷ unidades = costo por unidad.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            Expanded(
              child: Text(
                cu == null ? 'Costo total ÷ unidades' : '${bs(_totalNum)} ÷ $_cantNum uds',
                style: hanken(13, color: C.onSurfaceVar),
              ),
            ),
            Text(cu == null ? '= —' : '= ${bs(cu)} c/u', style: mono(15, color: C.secondary)),
          ]),
        ),
      ]),
    );
  }

  /// Pensión: el plato no lleva unidades; solo el costo de capital de un plato.
  Widget _capitalPlato() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _caja,
      child: TextField(
        controller: _capital,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: 'Costo de capital por plato (Bs)',
          helperText: 'Lo que te cuesta preparar un plato',
          border: OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
    );
  }

  /// Precio de venta definido por ti, con la ganancia por unidad a la vista.
  Widget _precioVenta() {
    final g = _gananciaUnidad;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _caja,
      child: Column(children: [
        TextField(
          controller: _venta,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Precio de venta (Bs)', border: OutlineInputBorder()),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Text(_pension ? 'Ganancia por plato' : 'Ganancia por unidad', style: hanken(13, color: C.onSurfaceVar)),
          const Spacer(),
          Text(g == null ? '—' : bs(g), style: mono(15, color: (g ?? 0) < 0 ? C.error : C.onSurface)),
        ]),
        if (!_pension && g != null && _cantNum > 0) ...[
          const SizedBox(height: 4),
          Row(children: [
            Text('Ganancia si vendes todo', style: hanken(13, color: C.onSurfaceVar)),
            const Spacer(),
            Text(bs(g * _cantNum), style: mono(13, color: g < 0 ? C.error : C.onSurface)),
          ]),
        ],
      ]),
    );
  }
}
