import 'package:flutter/material.dart';
import '../db.dart';
import '../estilos.dart';
import '../toast.dart';
import '../widgets_venta.dart';

/// Reinversión de la pensión: se anota lo que se compró (papa, cebolla, carne...) y el precio al
/// que se compró. Lo anotado queda en una lista pendiente; con "Registrar" se guarda todo junto y
/// la lista se vacía. Lo registrado se ve solo en el Historial. No toca el inventario ni ningún stock.
class ComprasPensionPage extends StatefulWidget {
  const ComprasPensionPage({super.key});
  @override
  State<ComprasPensionPage> createState() => _ComprasPensionPageState();
}

class _ComprasPensionPageState extends State<ComprasPensionPage> {
  final _producto = TextEditingController();
  final _precio = TextEditingController();
  final _foco = FocusNode();
  final List<({String producto, double precio})> _pendientes = []; // anotado, aún sin registrar
  bool _guardando = false;

  @override
  void dispose() {
    _producto.dispose();
    _precio.dispose();
    _foco.dispose();
    super.dispose();
  }

  void _msg(String t, {bool error = false}) => Toast.mostrar(context, t, error: error);

  double get _total => _pendientes.fold(0.0, (s, c) => s + c.precio);

  void _anotar() {
    final nombre = _producto.text.trim();
    final precio = double.tryParse(_precio.text.replaceAll(',', '.').trim());
    if (nombre.isEmpty) return _msg('Escribe qué compraste', error: true);
    if (precio == null || precio <= 0) return _msg('Escribe el precio al que compraste', error: true);
    setState(() => _pendientes.add((producto: nombre, precio: precio)));
    _producto.clear();
    _precio.clear();
    _foco.requestFocus();
  }

  /// Guarda todo lo anotado en el historial y vacía la lista.
  Future<void> _registrar() async {
    if (_pendientes.isEmpty) return;
    setState(() => _guardando = true);
    final n = _pendientes.length;
    final total = _total;
    try {
      await Db.registrarComprasPension([
        for (final c in _pendientes) {'producto': c.producto, 'precio': c.precio},
      ]);
      if (!mounted) return;
      setState(_pendientes.clear);
      _msg('Reinversión registrada: $n compra${n == 1 ? '' : 's'} (${bs(total)})');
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
    return Scaffold(
      backgroundColor: C.surface,
      body: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), children: [
            _formulario(),
            const SizedBox(height: 12),
            if (_pendientes.isEmpty)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: Text('Anota lo que compraste y luego pulsa Registrar',
                      textAlign: TextAlign.center, style: hanken(14, color: C.outline)),
                ),
              )
            else ...[
              for (var i = 0; i < _pendientes.length; i++) _fila(i),
              const SizedBox(height: 4),
              _resumen(),
            ],
          ]),
        ),
        _barraInferior(),
      ]),
    );
  }

  Widget _formulario() {
    InputDecoration deco(String hint, {String? prefijo}) => InputDecoration(
          hintText: hint,
          prefixText: prefijo,
          isDense: true,
          filled: true,
          fillColor: C.containerLow,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _caja,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('ANOTAR COMPRA', style: hanken(11, w: FontWeight.w600, color: C.onSurfaceVar, spacing: .6)),
        const SizedBox(height: 10),
        TextField(
          controller: _producto,
          focusNode: _foco,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          style: hanken(14),
          decoration: deco('Producto (papa, cebolla, carne...)'),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _precio,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onSubmitted: (_) => _anotar(),
              style: mono(16, w: FontWeight.w700),
              decoration: deco('Precio al que compraste', prefijo: 'Bs '),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: C.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _guardando ? null : _anotar,
              icon: const Icon(Icons.add, size: 20, color: Colors.white),
              label: Text('Anotar', style: hanken(14, w: FontWeight.w600, color: Colors.white)),
            ),
          ),
        ]),
      ]),
    );
  }

  /// Una compra anotada, aún sin registrar; se puede quitar si te equivocaste.
  Widget _fila(int i) {
    final c = _pendientes[i];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
        decoration: _caja,
        child: Row(children: [
          Expanded(
            child: Text(c.producto, maxLines: 2, overflow: TextOverflow.ellipsis, style: hanken(14, w: FontWeight.w600)),
          ),
          Text(bs(c.precio), style: mono(14, w: FontWeight.w700)),
          IconButton(
            tooltip: 'Quitar',
            icon: Icon(Icons.close, size: 20, color: C.outline),
            onPressed: _guardando ? null : () => setState(() => _pendientes.removeAt(i)),
          ),
        ]),
      ),
    );
  }

  Widget _resumen() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _caja,
      child: Column(children: [
        Row(children: [
          Text('Compras anotadas', style: hanken(13, color: C.onSurfaceVar)),
          const Spacer(),
          Text('${_pendientes.length}', style: hanken(13, w: FontWeight.w600)),
        ]),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('Total a registrar', style: hanken(16, w: FontWeight.w600)),
          const Spacer(),
          FittedBox(fit: BoxFit.scaleDown, child: Text(bs(_total), style: mono(26, color: C.error))),
        ]),
      ]),
    );
  }

  Widget _barraInferior() {
    final hay = _pendientes.isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: C.lowest,
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, -2))],
      ),
      child: Row(children: [
        if (hay) ...[
          SizedBox(
            width: 56,
            height: 56,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                side: BorderSide(color: C.error, width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: _guardando ? null : () => setState(_pendientes.clear),
              child: Icon(Icons.delete_outline, size: 24, color: C.onSurfaceVar),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: BotonCobro(
            icono: Icons.done_all,
            texto: 'Registrar reinversión',
            monto: bs(_total),
            onPressed: hay ? _registrar : null,
            cargando: _guardando,
          ),
        ),
      ]),
    );
  }
}
