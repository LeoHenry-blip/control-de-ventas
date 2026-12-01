import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../db.dart';
import '../estilos.dart';
import '../toast.dart';

/// Abre el editor de una reinversión de la pensión (compra anotada): nombre, precio y fecha.
/// No toca inventario ni stock. Devuelve true si se guardó.
Future<bool?> editarCompraPension(BuildContext context, Map<String, Object?> compra) async {
  final id = (compra['id'] as num?)?.toInt();
  if (id == null) return false;
  final producto = TextEditingController(text: '${compra['producto'] ?? ''}');
  final precio = TextEditingController(text: _num((compra['precio'] as num?)?.toDouble() ?? 0));
  final fecha = TextEditingController(text: '${compra['fecha'] ?? ''}');
  String? error;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.lowest,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Editar reinversión', style: hanken(18, w: FontWeight.w600)),
              const SizedBox(height: 12),
              TextField(
                controller: producto,
                textCapitalization: TextCapitalization.sentences,
                style: hanken(14),
                decoration: const InputDecoration(labelText: 'Producto', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: precio,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: mono(16, w: FontWeight.w700),
                decoration: const InputDecoration(labelText: 'Precio (Bs)', prefixText: 'Bs ', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: fecha,
                style: mono(14),
                decoration: const InputDecoration(
                    labelText: 'Fecha (AAAA-MM-DD HH:MM:SS)', border: OutlineInputBorder()),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!, style: hanken(13, color: C.error)),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: C.primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  onPressed: () async {
                    final nombre = producto.text.trim();
                    final p = double.tryParse(precio.text.replaceAll(',', '.').trim());
                    if (nombre.isEmpty) { setS(() => error = 'Escribe qué compraste'); return; }
                    if (p == null || p < 0) { setS(() => error = 'Precio no válido'); return; }
                    final f = fecha.text.trim();
                    if (DateTime.tryParse(f.replaceFirst(' ', 'T')) == null) { setS(() => error = 'Fecha no válida'); return; }
                    try {
                      await Db.editarCompraPension(id, producto: nombre, precio: p, fecha: f);
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } catch (e) {
                      setS(() => error = 'No se pudo guardar: $e');
                    }
                  },
                  child: Text('Guardar', style: hanken(15, w: FontWeight.w600, color: Colors.white)),
                ),
              ),
            ]),
          ),
        ),
      );
    }),
  );
  producto.dispose();
  precio.dispose();
  fecha.dispose();
  return ok;
}

/// Una línea editable de reposición.
class _LineaEdit {
  int? productoId;
  String producto;
  final TextEditingController cantidad;
  final TextEditingController costoTotal;
  final TextEditingController precioVenta;
  _LineaEdit({
    this.productoId,
    this.producto = '',
    int cantidad = 1,
    double costoTotal = 0,
    double precioVenta = 0,
  })  : cantidad = TextEditingController(text: '$cantidad'),
        costoTotal = TextEditingController(text: _num(costoTotal)),
        precioVenta = TextEditingController(text: _num(precioVenta));

  void dispose() {
    cantidad.dispose();
    costoTotal.dispose();
    precioVenta.dispose();
  }
}

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(2) : v.toStringAsFixed(2);

/// Abre el editor de una reinversión/reposición de licorería o librería.
/// Permite editar observación, fecha y líneas; ajusta stock, costo y precio de venta del inventario.
/// Devuelve true si se guardó.
Future<bool?> editarReinversion(BuildContext context, int reinversionId, String tienda) async {
  final cab = await Db.reinversion(reinversionId);
  if (cab == null) {
    if (context.mounted) Toast.mostrar(context, 'La reinversión ya no existe', error: true);
    return false;
  }
  final lineasDb = await Db.reinversionDetalle(reinversionId);
  final productos = await Db.productos(tienda);
  if (!context.mounted) return false;

  final observacion = TextEditingController(text: '${cab['observacion'] ?? ''}');
  final fecha = TextEditingController(text: '${cab['fecha'] ?? ''}');
  final lineas = <_LineaEdit>[
    for (final l in lineasDb)
      _LineaEdit(
        productoId: (l['producto_id'] as num?)?.toInt(),
        producto: '${l['producto'] ?? 'Producto'}',
        cantidad: (l['cantidad'] as num?)?.toInt() ?? 1,
        costoTotal: (l['subtotal'] as num?)?.toDouble() ?? 0,
        precioVenta: 0, // se conserva el precio de venta actual del producto si no se cambia
      ),
  ];
  // Precio de venta actual por producto para prellenar.
  final precioActual = {for (final p in productos) (p['id'] as int): ((p['precio_venta'] as num?)?.toDouble() ?? 0)};
  for (final l in lineas) {
    if (l.precioVenta.text == '0.00' && l.productoId != null) {
      l.precioVenta.text = _num(precioActual[l.productoId!] ?? 0);
    }
  }
  if (lineas.isEmpty) {
    lineas.add(_LineaEdit(productoId: null, cantidad: 1));
  }
  String? error;
  bool guardando = false;

  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.lowest,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      double total = 0;
      for (final l in lineas) {
        total += double.tryParse(l.costoTotal.text.replaceAll(',', '.').trim()) ?? 0;
      }
      final opciones = <int?, String>{null: '— elige producto —', for (final p in productos) (p['id'] as int): '${p['nombre']}'};
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .9),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Editar reinversión', style: hanken(18, w: FontWeight.w600)),
                const SizedBox(height: 12),
                TextField(
                  controller: observacion,
                  textCapitalization: TextCapitalization.sentences,
                  style: hanken(14),
                  decoration: const InputDecoration(labelText: 'Observación', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: fecha,
                  style: mono(14),
                  decoration: const InputDecoration(
                      labelText: 'Fecha (AAAA-MM-DD HH:MM:SS)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 14),
                Text('Productos', style: hanken(13, w: FontWeight.w700, color: C.onSurfaceVar, spacing: .6)),
                const SizedBox(height: 8),
                for (var i = 0; i < lineas.length; i++) _lineaEditor(ctx, setS, lineas, i, opciones, productos),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setS(() => lineas.add(_LineaEdit(cantidad: 1))),
                    icon: Icon(Icons.add, color: C.secondary),
                    label: Text('Añadir línea', style: hanken(13, w: FontWeight.w600, color: C.secondary)),
                  ),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  Text('Total', style: hanken(14, w: FontWeight.w600)),
                  const Spacer(),
                  Text(bs(total), style: mono(16, w: FontWeight.w700)),
                ]),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: hanken(13, color: C.error)),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: C.primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    onPressed: guardando ? null : () async {
                      final f = fecha.text.trim();
                      if (DateTime.tryParse(f.replaceFirst(' ', 'T')) == null) { setS(() => error = 'Fecha no válida'); return; }
                      final nuevas = <Map<String, Object?>>[];
                      for (final l in lineas) {
                        final pid = l.productoId;
                        if (pid == null) { setS(() => error = 'Elige el producto de cada línea'); return; }
                        final cant = int.tryParse(l.cantidad.text.trim()) ?? 0;
                        if (cant < 1) { setS(() => error = 'Cantidad no válida'); return; }
                        final costo = double.tryParse(l.costoTotal.text.replaceAll(',', '.').trim()) ?? -1;
                        if (costo < 0) { setS(() => error = 'Costo no válido'); return; }
                        final venta = double.tryParse(l.precioVenta.text.replaceAll(',', '.').trim()) ?? -1;
                        if (venta < 0) { setS(() => error = 'Precio de venta no válido'); return; }
                        nuevas.add({'producto_id': pid, 'cantidad': cant, 'costo_total': costo, 'precio_venta': venta});
                      }
                      setS(() => guardando = true);
                      try {
                        final monto = nuevas.fold<double>(0, (s, l) => s + (l['costo_total'] as num).toDouble());
                        await Db.editarReinversion(
                          reinversionId,
                          monto: monto,
                          observacion: observacion.text.trim(),
                          fecha: f,
                          lineas: nuevas,
                        );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setS(() { error = 'No se pudo guardar: ${e.toString().replaceFirst('Exception: ', '')}'; guardando = false; });
                      }
                    },
                    child: Text(guardando ? 'Guardando…' : 'Guardar cambios', style: hanken(15, w: FontWeight.w600, color: Colors.white)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
    }),
  );

  observacion.dispose();
  fecha.dispose();
  for (final l in lineas) {
    l.dispose();
  }
  return ok;
}

Widget _lineaEditor(BuildContext ctx, StateSetter setS, List<_LineaEdit> lineas, int i,
    Map<int?, String> opciones, List<Map<String, Object?>> productos) {
  final l = lineas[i];
  InputDecoration deco(String label, {String? prefix}) => InputDecoration(
        labelText: label, prefixText: prefix, isDense: true, border: const OutlineInputBorder());
  return Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(12)),
    child: Column(children: [
      Row(children: [
        Expanded(
          child: DropdownButtonFormField<int?>(
            initialValue: l.productoId,
            isExpanded: true,
            style: hanken(14),
            decoration: deco('Producto'),
            items: [for (final e in opciones.entries) DropdownMenuItem(value: e.key, child: Text(e.value, maxLines: 1, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setS(() {
              l.productoId = v;
              if (v != null) {
                final p = productos.firstWhere((e) => e['id'] == v, orElse: () => const {});
                final pv = ((p['precio_venta'] as num?)?.toDouble() ?? 0);
                if ((double.tryParse(l.precioVenta.text.replaceAll(',', '.')) ?? 0) == 0) l.precioVenta.text = _num(pv);
              }
            }),
          ),
        ),
        if (lineas.length > 1)
          IconButton(
            tooltip: 'Quitar línea',
            icon: Icon(Icons.close, size: 20, color: C.error),
            onPressed: () => setS(() => lineas.removeAt(i).dispose()),
          ),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        SizedBox(
          width: 70,
          child: TextField(
            controller: l.cantidad,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: mono(15),
            textAlign: TextAlign.center,
            decoration: deco('Cant.'),
            onChanged: (_) => setS(() {}),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: l.costoTotal,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: mono(15),
            decoration: deco('Costo total', prefix: 'Bs '),
            onChanged: (_) => setS(() {}),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: l.precioVenta,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: mono(15),
            decoration: deco('Precio venta', prefix: 'Bs '),
            onChanged: (_) => setS(() {}),
          ),
        ),
      ]),
    ]),
  );
}
