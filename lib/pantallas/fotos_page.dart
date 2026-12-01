import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../db.dart';
import '../estilos.dart';
import '../fotos.dart';

/// Abre "Editar artículos": lista de productos para corregir su cantidad (stock) y su foto.
/// Si se da [tienda], solo se listan los productos de esa tienda.
void abrirEditorArticulos(BuildContext context, [String? tienda]) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.lowest,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (_) => SizedBox(
      height: MediaQuery.of(context).size.height * .85,
      child: _ListaArticulos(tienda: tienda),
    ),
  );
}

class _ListaArticulos extends StatefulWidget {
  final String? tienda;
  const _ListaArticulos({this.tienda});
  @override
  State<_ListaArticulos> createState() => _ListaArticulosState();
}

class _ListaArticulosState extends State<_ListaArticulos> {
  List<Map<String, Object?>> _todos = [];
  Map<int, String> _cats = {}; // id de categoría → nombre
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    Db.version.addListener(_cargar);
    _cargar();
  }

  @override
  void dispose() {
    Db.version.removeListener(_cargar);
    _q.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final r = await Db.productos(widget.tienda);
    List<Map<String, Object?>> cs;
    try {
      cs = await Db.categorias(widget.tienda);
    } catch (_) {
      cs = []; // si las categorías fallan, la lista de artículos igual se muestra
    }
    if (mounted) {
      setState(() {
        _todos = r;
        _cats = {for (final c in cs) c['id'] as int: c['nombre'] as String};
      });
    }
  }

  Future<void> _editar(Map<String, Object?> p) async {
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.lowest,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: _EditorArticulo(producto: p),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.toLowerCase().trim();
    final lista = _todos.where((p) => q.isEmpty || (p['nombre'] as String).toLowerCase().contains(q)).toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 8, 4),
        child: Row(children: [
          Expanded(child: Text('Editar artículos', style: hanken(18, w: FontWeight.w600))),
          IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: TextField(
          controller: _q,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'buscar producto',
            prefixIcon: const Icon(Icons.search),
            filled: true,
            fillColor: C.containerLow,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
          ),
        ),
      ),
      Expanded(
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          itemCount: lista.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final p = lista[i];
            final stock = p['stock'] as int;
            final sinControl = p['tienda'] == 'pension'; // la pensión no maneja stock
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
              leading: FotoProducto(imagen: p['imagen'] as String?, size: 52),
              title: Text(p['nombre'] as String, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                  [
                    if (_cats[p['categoria_id']] != null) _cats[p['categoria_id']]!,
                    if (!sinControl) stock == 0 ? 'Sin stock' : '$stock uds',
                  ].join(' · '),
                  style: hanken(12, color: (stock == 0 && !sinControl) ? C.error : C.onSurfaceVar)),
              trailing: Icon(Icons.edit_outlined, color: C.secondary),
              onTap: () => _editar(p),
            );
          },
        ),
      ),
    ]);
  }
}

/// Editor de un artículo: nombre, categoría, cantidad (stock) y foto. Los cambios se aplican al pulsar Guardar.
class _EditorArticulo extends StatefulWidget {
  final Map<String, Object?> producto;
  const _EditorArticulo({required this.producto});
  @override
  State<_EditorArticulo> createState() => _EditorArticuloState();
}

class _EditorArticuloState extends State<_EditorArticulo> {
  late final TextEditingController _stock = TextEditingController(text: '${widget.producto['stock']}');
  late final TextEditingController _nombre = TextEditingController(text: widget.producto['nombre'] as String);
  late final TextEditingController _capital =
      TextEditingController(text: '${widget.producto['precio_capital'] ?? 0}');
  late int? _categoria = widget.producto['categoria_id'] as int?;
  List<Map<String, Object?>> _categorias = [];
  late final String? _actual = widget.producto['imagen'] as String?;
  XFile? _nueva; // foto elegida, aún sin guardar
  bool _quitar = false; // quitar la foto actual
  bool _guardando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Db.categorias(widget.producto['tienda'] as String?).then((c) {
      if (mounted) setState(() => _categorias = c);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _stock.dispose();
    _nombre.dispose();
    _capital.dispose();
    super.dispose();
  }

  int? get _stockNum => int.tryParse(_stock.text);
  double? get _capitalNum => double.tryParse(_capital.text.replaceAll(',', '.').trim());
  double? get _ganancia {
    final c = _capitalNum;
    final v = (widget.producto['precio_venta'] as num?)?.toDouble();
    return (c == null || v == null) ? null : v - c;
  }
  bool get _tieneFoto => _nueva != null || (!_quitar && (Fotos.archivo(_actual)?.existsSync() ?? false));

  void _cambiarStock(int d) {
    final n = ((_stockNum ?? 0) + d).clamp(0, 99999);
    setState(() => _stock.text = '$n');
  }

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
          if (_tieneFoto)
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
      setState(() {
        _nueva = null;
        _quitar = true;
      });
      return;
    }
    try {
      final x = await Fotos.elegir(accion == 'camara' ? ImageSource.camera : ImageSource.gallery);
      if (x != null && mounted) {
        setState(() {
          _nueva = x;
          _quitar = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo cargar la foto: $e');
    }
  }

  Future<void> _guardar() async {
    final s = _stockNum;
    final c = _capitalNum;
    final nombre = _nombre.text.trim();
    if (nombre.isEmpty) {
      setState(() => _error = 'Escribe el nombre del producto');
      return;
    }
    if (c == null || c < 0) {
      setState(() => _error = 'Escribe el costo de capital (0 o más)');
      return;
    }
    if (s == null || s < 0) {
      setState(() => _error = 'La cantidad debe ser un número de 0 en adelante');
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final id = widget.producto['id'] as int;
      final cambios = <String, Object?>{
        if (nombre != widget.producto['nombre']) 'nombre': nombre,
        if (s != widget.producto['stock']) 'stock': s,
        if (c != ((widget.producto['precio_capital'] as num?) ?? 0).toDouble()) 'precio_capital': c,
        if (_categoria != widget.producto['categoria_id']) 'categoria_id': _categoria,
      };
      if (cambios.isNotEmpty) await Db.guardarProducto(cambios, id: id);
      if (_nueva != null) {
        await Fotos.guardarDesde(id, _nueva!.path, _actual);
      } else if (_quitar) {
        await Fotos.quitar(id, _actual);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = 'No se pudo guardar: ${e.toString().replaceFirst('Exception: ', '')}';
        });
      }
    }
  }

  Widget _vistaFoto() {
    const size = 140.0;
    if (_nueva != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.file(File(_nueva!.path), width: size, height: size, fit: BoxFit.cover),
      );
    }
    if (_quitar) return const FotoProducto(imagen: null, size: size);
    return FotoProducto(imagen: _actual, size: size);
  }

  @override
  Widget build(BuildContext context) {
    Widget boton(IconData i, VoidCallback f) => Material(
          color: C.containerLow,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: f,
            child: SizedBox(width: 48, height: 48, child: Icon(i, color: C.secondary)),
          ),
        );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text('Editar artículo', style: hanken(18, w: FontWeight.w600)),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _guardando ? null : _elegirFoto,
            child: Stack(children: [
              _vistaFoto(),
              Positioned(
                right: 6,
                bottom: 6,
                child: CircleAvatar(
                  radius: 15,
                  backgroundColor: Colors.black54,
                  child: const Icon(Icons.add_a_photo_outlined, size: 16, color: Colors.white),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _nombre,
            enabled: !_guardando,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() => _error = null),
            decoration: const InputDecoration(labelText: 'Nombre del producto', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: Text('Categoría', style: hanken(14, w: FontWeight.w500)),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: _categorias.isEmpty
                ? Text('Todavía no hay categorías. Créalas en Ajustes → Categorías.',
                    style: hanken(12, color: C.onSurfaceVar))
                : Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final c in _categorias)
                      ChoiceChip(
                        label: Text(c['nombre'] as String),
                        selected: _categoria == c['id'],
                        // Tocar la categoría elegida otra vez la quita.
                        onSelected: _guardando ? null : (v) => setState(() => _categoria = v ? c['id'] as int : null),
                      ),
                  ]),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _capital,
            enabled: !_guardando,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(
              labelText: widget.producto['tienda'] == 'pension'
                  ? 'Costo de capital por plato (Bs)'
                  : 'Costo de capital por unidad (Bs)',
              helperText: _ganancia == null ? null : 'Ganancia: ${bs(_ganancia!)} c/u',
              border: const OutlineInputBorder(),
            ),
          ),
          if (widget.producto['tienda'] != 'pension') ...[
          const SizedBox(height: 18),
          Row(children: [
            Text('Cantidad (stock)', style: hanken(14, w: FontWeight.w500)),
            const Spacer(),
            boton(Icons.remove, () => _cambiarStock(-1)),
            SizedBox(
              width: 80,
              child: TextField(
                controller: _stock,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: mono(20),
                decoration: const InputDecoration(border: InputBorder.none, isDense: true),
                onChanged: (_) => setState(() => _error = null),
              ),
            ),
            boton(Icons.add, () => _cambiarStock(1)),
          ]),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(_error!, style: hanken(13, color: C.error)),
              ),
            ),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _guardando ? null : () => Navigator.pop(context, false),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: _guardando ? null : _guardar,
                style: FilledButton.styleFrom(
                  backgroundColor: C.secondary,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _guardando
                    ? const SizedBox(
                        width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text('Guardar', style: hanken(15, w: FontWeight.w600, color: Colors.white)),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
