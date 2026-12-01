// Las pantallas no son `const` a propósito: así se reconstruyen al cambiar de tema.
// ignore_for_file: prefer_const_constructors
import 'package:flutter/material.dart';
import '../db.dart';
import '../estilos.dart';
import '../temporadas.dart';
import '../tiendas.dart';

const _meses = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
  'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'
];
const _mesesCortos = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
const _dias = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];

/// Una línea de venta (un producto dentro de una venta).
class _L {
  final DateTime f;
  final String clave, venta, producto, pago;
  final int cant;
  final double total, gan;
  final bool servicio;
  _L(Map<String, Object?> m)
      : f = DateTime.parse((m['fecha'] as String).replaceFirst(' ', 'T')),
        clave = '${m['pid']}',
        venta = '${m['venta']}',
        producto = '${m['producto']}',
        cant = ((m['cantidad'] as num?) ?? 0).toInt(),
        total = ((m['total'] as num?) ?? 0).toDouble(),
        gan = ((m['ganancia'] as num?) ?? 0).toDouble(),
        pago = '${m['pago'] ?? 'efectivo'}',
        servicio = ((m['servicio'] as num?) ?? 0) == 1;
}

/// Totales de un producto.
class _Rank {
  final String clave, nombre;
  int u = 0;
  double total = 0, gan = 0;
  _Rank(this.clave, this.nombre);
  double get margen => total == 0 ? 0 : gan / total * 100;
}

List<_Rank> _ranking(Iterable<_L> ls) {
  final m = <String, _Rank>{};
  for (final l in ls) {
    if (l.servicio) continue;
    final r = m.putIfAbsent(l.clave, () => _Rank(l.clave, l.producto));
    r.u += l.cant;
    r.total += l.total;
    r.gan += l.gan;
  }
  return m.values.toList()..sort((a, b) => b.u.compareTo(a.u));
}

/// Producto estrella de cada día de la semana (1 = lunes ... 7 = domingo), con todas las líneas dadas.
/// Una sola pasada: agrupa por día y saca el ranking de cada grupo.
Map<int, _Rank> _estrellaPorDia(Iterable<_L> ls) {
  final porDia = <int, List<_L>>{};
  for (final l in ls) {
    (porDia[l.f.weekday] ??= <_L>[]).add(l);
  }
  final out = <int, _Rank>{};
  porDia.forEach((d, v) {
    final r = _ranking(v);
    if (r.isNotEmpty) out[d] = r.first;
  });
  return out;
}

String _corto(double v) => v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}k' : v.toStringAsFixed(0);

/// Estadísticas del negocio por pestañas: resumen, productos estrella, meses, lo que no se vende,
/// días y horas, ganancia y lo que se va a agotar.
class EstadisticasPage extends StatefulWidget {
  final Tienda tienda;
  const EstadisticasPage({super.key, required this.tienda});
  @override
  State<EstadisticasPage> createState() => _EstadisticasPageState();
}

class _EstadisticasPageState extends State<EstadisticasPage> {
  late Tienda _t = widget.tienda;
  List<_L> _lineas = [];
  // Resultados que no dependen del período: se calculan una sola vez al cargar, no en cada build.
  List<_Rank> _rankTodo = []; // ranking de todo el historial, por unidades
  Map<int, _Rank> _estrellaDia = {}; // producto estrella de cada día de la semana (1 = lunes)
  List<Map<String, Object?>> _productos = [];
  List<Map<String, Object?>> _costos = [];
  List<Map<String, Object?>> _misCombos = [];
  bool _listo = false;
  int _periodo = 2; // 0 hoy, 1 7 días, 2 30 días, 3 todo
  int _ventana = 30; // días sin ventas para marcar un producto como "no se vende"

  @override
  void initState() {
    super.initState();
    Db.version.addListener(_cargar);
    _cargar();
  }

  @override
  void dispose() {
    Db.version.removeListener(_cargar);
    super.dispose();
  }

  Future<void> _cargar() async {
    final t = _t;
    final l = await Db.lineasVenta(t.id);
    final p = t == Tienda.pension ? <Map<String, Object?>>[] : await Db.productos(t.id);
    final costos = await Db.historialCostos(t.id);
    final combos = await Db.combos(t.id);
    // Si mientras tanto se cambió de tienda, estos datos ya no corresponden: se descartan.
    if (!mounted || t != _t) return;
    final lineas = [for (final m in l) _L(m)];
    final rankTodo = _ranking(lineas);
    final estrella = _estrellaPorDia(lineas);
    setState(() {
      _lineas = lineas;
      _rankTodo = rankTodo;
      _estrellaDia = estrella;
      _productos = p;
      _costos = costos;
      _misCombos = combos;
      _listo = true;
    });
  }

  // ---------- piezas visuales ----------
  Widget _tarjeta({String? titulo, String? sub, required Widget hijo}) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: C.lowest, borderRadius: BorderRadius.circular(16), boxShadow: sombraSm),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (titulo != null) Text(titulo, style: hanken(15, w: FontWeight.w700)),
          if (sub != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(sub, style: hanken(12, color: C.onSurfaceVar)),
            ),
          if (titulo != null) const SizedBox(height: 12),
          hijo,
        ]),
      );

  Widget _vacio(String texto) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.insights_outlined, size: 48, color: C.outline),
            const SizedBox(height: 12),
            Text(texto, textAlign: TextAlign.center, style: hanken(14, color: C.onSurfaceVar)),
          ]),
        ),
      );

  Widget _kpi(String etiqueta, String valor, {String? nota, Color? colorNota}) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: C.lowest, borderRadius: BorderRadius.circular(16), boxShadow: sombraSm),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(etiqueta, style: hanken(12, color: C.onSurfaceVar)),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(valor, style: mono(18, w: FontWeight.w700)),
            ),
            if (nota != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(nota, style: hanken(11, w: FontWeight.w600, color: colorNota ?? C.onSurfaceVar)),
              ),
          ]),
        ),
      );

  Widget _barraH(String etiqueta, double valor, double max, String texto, {Color? color, double ancho = 84}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(width: ancho, child: Text(etiqueta, overflow: TextOverflow.ellipsis, style: hanken(12.5))),
          Expanded(
            child: Container(
              height: 14,
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(color: C.container, borderRadius: BorderRadius.circular(7)),
              child: FractionallySizedBox(
                widthFactor: max <= 0 ? 0 : (valor / max).clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(color: color ?? C.secondary, borderRadius: BorderRadius.circular(7)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 64,
            child: Text(texto, textAlign: TextAlign.right, style: mono(11.5)),
          ),
        ]),
      );

  /// Barras verticales (una por etiqueta); la más alta va resaltada.
  Widget _barrasV(List<String> etiquetas, List<double> valores, {double alto = 110, bool numeros = true}) {
    final max = valores.fold<double>(0, (a, b) => b > a ? b : a);
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < valores.length; i++)
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (numeros)
              Text(valores[i] == 0 ? '' : _corto(valores[i]), style: mono(9, w: FontWeight.w500)),
            const SizedBox(height: 2),
            Container(
              height: max == 0 ? 3.0 : (alto * valores[i] / max).clamp(3.0, alto),
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: valores[i] == max && max > 0 ? C.secondary : C.secondary.withAlpha(110),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 4),
            Text(etiquetas[i], style: hanken(9.5, color: C.onSurfaceVar)),
          ]),
        ),
    ]);
  }

  Widget _chips(List<String> opciones, int actual, ValueChanged<int> onElegir) => Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (var i = 0; i < opciones.length; i++)
            ChoiceChip(label: Text(opciones[i]), selected: i == actual, onSelected: (_) => onElegir(i)),
        ],
      );

  Widget _fila(String titulo, String detalle, {Widget? derecha, int? puesto}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          if (puesto != null)
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(color: C.container, shape: BoxShape.circle),
              child: Text('$puesto', style: mono(12, w: FontWeight.w700)),
            ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: hanken(14, w: FontWeight.w600)),
              Text(detalle, style: hanken(12, color: C.onSurfaceVar)),
            ]),
          ),
          if (derecha != null) derecha,
        ]),
      );

  // ---------- 1. Resumen ----------
  Widget _resumen() {
    if (_lineas.isEmpty) return _vacio('Todavía no hay ventas registradas en ${_t.nombre}.');
    final ah = DateTime.now();
    final hoy0 = DateTime(ah.year, ah.month, ah.day);
    double suma(Iterable<_L> x) => x.fold(0.0, (s, l) => s + l.total);
    final hoy = _lineas.where((l) => !l.f.isBefore(hoy0)).toList();
    final sem = _lineas.where((l) => !l.f.isBefore(hoy0.subtract(const Duration(days: 6)))).toList();
    final mes = _lineas.where((l) => l.f.year == ah.year && l.f.month == ah.month).toList();
    final pm = DateTime(ah.year, ah.month - 1, 1);
    final ant = _lineas.where((l) => l.f.year == pm.year && l.f.month == pm.month && l.f.day <= ah.day).toList();
    final totMes = suma(mes), totAnt = suma(ant);
    String? nota;
    Color? colorNota;
    if (totAnt > 0) {
      final v = (totMes - totAnt) / totAnt * 100;
      nota = '${v >= 0 ? '▲' : '▼'} ${v.abs().toStringAsFixed(0)}% vs mes anterior';
      colorNota = v >= 0 ? const Color(0xFF1E8E3E) : C.error;
    }
    final tickets = mes.map((l) => l.venta).toSet().length;
    final efectivo = suma(mes.where((l) => l.pago != 'qr'));
    final qr = suma(mes.where((l) => l.pago == 'qr'));
    final porDia = List<double>.filled(7, 0);
    for (final l in _lineas) {
      porDia[l.f.weekday - 1] += l.total;
    }
    var mejor = 0;
    for (var i = 1; i < 7; i++) {
      if (porDia[i] > porDia[mejor]) mejor = i;
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [_kpi('Hoy', bs(suma(hoy))), const SizedBox(width: 12), _kpi('Últimos 7 días', bs(suma(sem)))]),
      const SizedBox(height: 12),
      Row(children: [
        _kpi('${_meses[ah.month - 1]} (mes actual)', bs(totMes), nota: nota, colorNota: colorNota),
        const SizedBox(width: 12),
        _kpi('Ganancia del mes', bs(mes.fold<double>(0, (s, l) => s + l.gan))),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        _kpi('Ticket promedio', tickets == 0 ? bs(0) : bs(totMes / tickets), nota: '$tickets ventas este mes'),
        const SizedBox(width: 12),
        _kpi('Mejor día', _dias[mejor], nota: bs(porDia[mejor])),
      ]),
      const SizedBox(height: 14),
      _tarjeta(
        titulo: 'Forma de pago (este mes)',
        hijo: Column(children: [
          _barraH('Efectivo', efectivo, efectivo + qr, bs(efectivo), color: const Color(0xFF1E8E3E), ancho: 70),
          _barraH('QR', qr, efectivo + qr, bs(qr), ancho: 70),
        ]),
      ),
    ]);
  }

  // ---------- 2. Top 3 ----------
  Widget _top() {
    if (_lineas.isEmpty) return _vacio('Todavía no hay ventas registradas en ${_t.nombre}.');
    final ah = DateTime.now();
    final hoy0 = DateTime(ah.year, ah.month, ah.day);
    final desde = switch (_periodo) {
      0 => hoy0,
      1 => hoy0.subtract(const Duration(days: 6)),
      2 => hoy0.subtract(const Duration(days: 29)),
      _ => DateTime(2000),
    };
    final rank = _periodo == 3 ? _rankTodo : _ranking(_lineas.where((l) => !l.f.isBefore(desde)));
    final top = rank.take(5).toList();
    final maxU = rank.isEmpty ? 0 : rank.first.u;

    // Producto estrella de cada día de la semana (con todo el historial): se calcula al cargar.
    final estrella = _estrellaDia;

    return ListView(padding: const EdgeInsets.all(16), children: [
      _chips(['Hoy', '7 días', '30 días', 'Todo'], _periodo, (i) => setState(() => _periodo = i)),
      const SizedBox(height: 14),
      if (rank.isEmpty)
        _tarjeta(hijo: Text('No hubo ventas en este período.', style: hanken(13, color: C.onSurfaceVar)))
      else ...[
        _tarjeta(
          titulo: 'Los 5 que más se venden',
          sub: 'Por unidades vendidas',
          hijo: Column(children: [
            for (var i = 0; i < top.length; i++)
              _fila(top[i].nombre, '${bs(top[i].total)} vendidos · ganancia ${bs(top[i].gan)}',
                  puesto: i + 1,
                  derecha: Text('${top[i].u} u', style: mono(15, w: FontWeight.w700, color: C.secondary))),
          ]),
        ),
        _tarjeta(
          titulo: 'Ranking (top 10)',
          hijo: Column(children: [
            for (final r in rank.take(10)) _barraH(r.nombre, r.u.toDouble(), maxU.toDouble(), '${r.u} u', ancho: 110),
          ]),
        ),
      ],
      _tarjeta(
        titulo: 'Producto estrella por día de la semana',
        sub: 'Lo que más se vendió cada día (todo el historial)',
        hijo: Column(children: [
          for (var d = 1; d <= 7; d++)
            _fila(_dias[d - 1], estrella[d] == null ? 'Sin ventas' : estrella[d]!.nombre,
                derecha: estrella[d] == null
                    ? null
                    : Text('${estrella[d]!.u} u', style: mono(13, color: C.secondary))),
        ]),
      ),
    ]);
  }

  // ---------- 3. Meses ----------
  Widget _mesesTab() {
    if (_lineas.isEmpty) return _vacio('Todavía no hay ventas registradas en ${_t.nombre}.');
    final ah = DateTime.now();
    final ultimos = [for (var i = 0; i < 12; i++) DateTime(ah.year, ah.month - 11 + i, 1)];
    // Una sola pasada por las ventas: total por mes (año * 12 + mes) y unidades por mes de los 5 estrella.
    final porMes = <int, double>{};
    for (final l in _lineas) {
      final k = l.f.year * 12 + l.f.month;
      porMes[k] = (porMes[k] ?? 0) + l.total;
    }
    final totales = [for (final m in ultimos) porMes[m.year * 12 + m.month] ?? 0.0];
    final top3 = _rankTodo.take(5).toList();
    final unidMes = {for (final p in top3) p.clave: List<double>.filled(12, 0)};
    for (final l in _lineas) {
      final u = unidMes[l.clave];
      if (u != null) u[l.f.month - 1] += l.cant;
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      _tarjeta(
        titulo: 'Ventas de los últimos 12 meses',
        sub: 'En Bs',
        hijo: _barrasV([for (final m in ultimos) _mesesCortos[m.month - 1]], totales),
      ),
      _tarjeta(
        titulo: 'En qué meses se vende más cada uno de los 5 estrella',
        sub: 'Unidades por mes del año (suma de todos los años)',
        hijo: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final p in top3) ...[
            Builder(builder: (_) {
              final u = unidMes[p.clave]!;
              var mejor = 0;
              for (var i = 1; i < 12; i++) {
                if (u[i] > u[mejor]) mejor = i;
              }
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.nombre, style: hanken(14, w: FontWeight.w600)),
                Text('Mejor mes: ${_meses[mejor]} (${u[mejor].toStringAsFixed(0)} u)',
                    style: hanken(12, color: C.onSurfaceVar)),
                const SizedBox(height: 8),
                _barrasV(_mesesCortos.map((m) => m.substring(0, 1)).toList(), u, alto: 44, numeros: false),
                const SizedBox(height: 16),
              ]);
            }),
          ],
        ]),
      ),
    ]);
  }

  // ---------- 4. Sin ventas ----------
  Widget _sinVentas() {
    if (_t == Tienda.pension) {
      return _vacio('La pensión no maneja inventario, así que aquí no hay productos parados. '
          'Mira la pestaña "Top 5" para ver qué platos se piden más.');
    }
    if (_productos.isEmpty) return _vacio('No hay productos en ${_t.nombre}.');
    final ah = DateTime.now();
    final hoy0 = DateTime(ah.year, ah.month, ah.day);
    final desde = ah.subtract(Duration(days: _ventana));
    final ultima = <String, DateTime>{};
    for (final l in _lineas) {
      final u = ultima[l.clave];
      if (u == null || l.f.isAfter(u)) ultima[l.clave] = l.f;
    }
    final lista = <({String nombre, int stock, double parado, DateTime? ult})>[];
    for (final p in _productos) {
      final u = ultima['${p['id']}'];
      if (u != null && !u.isBefore(desde)) continue;
      final stock = ((p['stock'] as num?) ?? 0).toInt();
      final cap = ((p['precio_capital'] as num?) ?? 0).toDouble();
      lista.add((nombre: '${p['nombre']}', stock: stock, parado: stock * cap, ult: u));
    }
    lista.sort((a, b) => b.parado.compareTo(a.parado));
    final totalParado = lista.fold<double>(0, (s, e) => s + e.parado);

    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Sin ventas en los últimos…', style: hanken(13, color: C.onSurfaceVar)),
      const SizedBox(height: 8),
      _chips(['30 días', '60 días', '90 días'], (_ventana ~/ 30) - 1, (i) => setState(() => _ventana = (i + 1) * 30)),
      const SizedBox(height: 14),
      if (lista.isEmpty)
        _tarjeta(
            hijo: Text('¡Todo se vendió al menos una vez en $_ventana días! No hay nada que dejar de comprar.',
                style: hanken(13, color: C.onSurfaceVar)))
      else ...[
        _tarjeta(
          hijo: Row(children: [
            Icon(Icons.warning_amber_rounded, color: C.error, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${lista.length} productos sin ventas. Tienes ${bs(totalParado)} de capital parado en ellos.',
                style: hanken(13.5, w: FontWeight.w600),
              ),
            ),
          ]),
        ),
        _tarjeta(
          titulo: 'Candidatos a dejar de comprar',
          sub: 'Ordenados por el dinero que tienen inmovilizado',
          hijo: Column(children: [
            for (final e in lista)
              _fila(
                e.nombre,
                e.ult == null
                    ? 'Nunca se vendió · stock ${e.stock}'
                    : 'Última venta hace ${hoy0.difference(DateTime(e.ult!.year, e.ult!.month, e.ult!.day)).inDays} días · stock ${e.stock}',
                derecha: Text(bs(e.parado), style: mono(12.5, color: e.parado > 0 ? C.error : C.outline)),
              ),
          ]),
        ),
      ],
    ]);
  }

  // ---------- 5. Combos ----------
  Future<void> _guardarCombo(String nombre, List<String> items, double precio) async {
    final List<Map<String, Object?>> nuevo = [
      ..._misCombos,
      <String, Object?>{'nombre': nombre, 'items': items, 'precio': precio},
    ];
    await Db.guardarCombos(_t.id, nuevo);
    if (mounted) setState(() => _misCombos = nuevo);
  }

  Future<void> _borrarCombo(int i) async {
    final List<Map<String, Object?>> nuevo = [..._misCombos]..removeAt(i);
    await Db.guardarCombos(_t.id, nuevo);
    if (mounted) setState(() => _misCombos = nuevo);
  }

  /// Diálogo para armar un combo a mano: elegir productos y poner el precio.
  Future<void> _nuevoCombo(List<String> opciones) async {
    final nombreC = TextEditingController();
    final precioC = TextEditingController();
    final sel = <String>{};
    String? error;
    // Precio de venta y capital por unidad de cada producto. Primero el promedio de lo vendido (sirve
    // para la pensión y productos eliminados) y encima los precios actuales del inventario.
    final cant = <String, int>{};
    final tot = <String, double>{};
    final cap = <String, double>{};
    for (final l in _lineas) {
      if (l.servicio) continue;
      cant[l.producto] = (cant[l.producto] ?? 0) + l.cant;
      tot[l.producto] = (tot[l.producto] ?? 0) + l.total;
      cap[l.producto] = (cap[l.producto] ?? 0) + l.total - l.gan;
    }
    final info = <String, ({double precio, double capital})>{
      for (final n in cant.keys)
        if (cant[n]! > 0) n: (precio: tot[n]! / cant[n]!, capital: cap[n]! / cant[n]!),
      for (final p in _productos)
        '${p['nombre']}': (
          precio: ((p['precio_venta'] as num?) ?? 0).toDouble(),
          capital: ((p['precio_capital'] as num?) ?? 0).toDouble(),
        ),
    };

    /// Listado de los productos elegidos con el total de capital, el precio sugerido y la ganancia.
    Widget resumen() {
      final elegidos = sel.toList()..sort();
      final normal = elegidos.fold(0.0, (s, n) => s + (info[n]?.precio ?? 0));
      final capital = elegidos.fold(0.0, (s, n) => s + (info[n]?.capital ?? 0));
      // 8 % de descuento (redondeado a 0,50), sin bajar nunca del capital.
      var sugerido = (normal * 0.92 * 2).round() / 2;
      if (sugerido < capital) sugerido = (capital * 2).ceil() / 2;
      final precio = double.tryParse(precioC.text.replaceAll(',', '.'));

      Widget fila(String texto, String a, String b, {bool negrita = false}) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Expanded(
                child: Text(texto,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: hanken(12.5, w: negrita ? FontWeight.w700 : FontWeight.w500)),
              ),
              SizedBox(width: 62, child: Text(a, textAlign: TextAlign.right, style: mono(11.5))),
              SizedBox(width: 62, child: Text(b, textAlign: TextAlign.right, style: mono(11.5))),
            ]),
          );

      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          fila('Producto', 'Capital', 'Precio', negrita: true),
          for (final n in elegidos)
            fila(n, (info[n]?.capital ?? 0).toStringAsFixed(2), (info[n]?.precio ?? 0).toStringAsFixed(2)),
          Divider(height: 12, color: C.outline),
          fila('Total', capital.toStringAsFixed(2), normal.toStringAsFixed(2), negrita: true),
          const SizedBox(height: 6),
          Text('Total capital: ${bs(capital)}', style: hanken(13, w: FontWeight.w700)),
          Text('Precio sugerido: ${bs(sugerido)}', style: hanken(13, w: FontWeight.w700, color: C.secondary)),
          if (precio != null)
            Text('Con tu precio ganas: ${bs(precio - capital)}',
                style: hanken(13,
                    w: FontWeight.w700, color: precio <= capital ? C.error : const Color(0xFF1E8E3E))),
        ]),
      );
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: C.lowest,
          title: Text('Nuevo combo', style: hanken(17, w: FontWeight.w700)),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: nombreC, decoration: InputDecoration(labelText: 'Nombre (opcional)')),
              const SizedBox(height: 8),
              Text('Elige al menos 2 productos', style: hanken(12, color: C.onSurfaceVar)),
              SizedBox(
                height: 200,
                child: ListView(children: [
                  for (final o in opciones)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: sel.contains(o),
                      title: Text(o, style: hanken(13.5)),
                      onChanged: (v) => setD(() {
                        if (v == true) {
                          sel.add(o);
                        } else {
                          sel.remove(o);
                        }
                      }),
                    ),
                ]),
              ),
              if (sel.isNotEmpty) resumen(),
              TextField(
                controller: precioC,
                keyboardType: TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Precio del combo (Bs)'),
                onChanged: (_) => setD(() {}),
              ),
              if (error != null) Text(error!, style: hanken(12, color: C.error)),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancelar')),
            FilledButton(
              onPressed: () {
                final p = double.tryParse(precioC.text.replaceAll(',', '.'));
                if (sel.length < 2) {
                  setD(() => error = 'Elige al menos 2 productos');
                } else if (p == null || p <= 0) {
                  setD(() => error = 'Escribe un precio válido');
                } else {
                  Navigator.pop(ctx, true);
                }
              },
              child: Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      final items = sel.toList()..sort();
      final precio = double.parse(precioC.text.replaceAll(',', '.'));
      await _guardarCombo(nombreC.text.trim().isEmpty ? items.join(' + ') : nombreC.text.trim(), items, precio);
    }
  }

  Widget _mini(String etiqueta, String valor, {Color? color}) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(etiqueta, style: hanken(11, color: C.onSurfaceVar)),
          Text(valor, style: mono(13, w: FontWeight.w700, color: color)),
        ]),
      );

  Widget _combos() {
    final nombres = <String, String>{};
    final cant = <String, int>{};
    final tot = <String, double>{};
    final gan = <String, double>{};
    final tickets = <String, Set<String>>{};
    for (final l in _lineas) {
      if (l.servicio) continue;
      nombres[l.clave] = l.producto;
      cant[l.clave] = (cant[l.clave] ?? 0) + l.cant;
      tot[l.clave] = (tot[l.clave] ?? 0) + l.total;
      gan[l.clave] = (gan[l.clave] ?? 0) + l.gan;
      (tickets[l.venta] ??= <String>{}).add(l.clave);
    }
    final pares = <(String, String), int>{};
    for (final s in tickets.values) {
      if (s.length < 2) continue;
      final k = s.toList()..sort();
      for (var i = 0; i < k.length; i++) {
        for (var j = i + 1; j < k.length; j++) {
          pares[(k[i], k[j])] = (pares[(k[i], k[j])] ?? 0) + 1;
        }
      }
    }
    final sugeridos = pares.entries.where((e) => e.value >= 2).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final opciones = {...nombres.values, for (final p in _productos) '${p['nombre']}'}.toList()..sort();
    const verde = Color(0xFF1E8E3E);

    return ListView(padding: const EdgeInsets.all(16), children: [
      _tarjeta(
        titulo: 'Mis combos',
        sub: 'Los que ya armaste en ${_t.nombre}',
        hijo: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_misCombos.isEmpty)
            Text('Todavía no tienes combos guardados.', style: hanken(13, color: C.onSurfaceVar))
          else
            for (var i = 0; i < _misCombos.length; i++)
              _fila(
                '${_misCombos[i]['nombre']}',
                (_misCombos[i]['items'] as List).join(' + '),
                derecha: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(bs((_misCombos[i]['precio'] as num?) ?? 0), style: mono(13, w: FontWeight.w700, color: C.secondary)),
                  IconButton(
                    tooltip: 'Borrar combo',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _borrarCombo(i),
                    icon: Icon(Icons.delete_outline, size: 20, color: C.outline),
                  ),
                ]),
              ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: opciones.length < 2 ? null : () => _nuevoCombo(opciones),
            icon: Icon(Icons.add),
            label: Text('Armar combo a mano'),
          ),
        ]),
      ),
      _tarjeta(
        titulo: 'Combos sugeridos',
        sub: 'Productos que tus clientes ya compran juntos (precio con 8 % de descuento)',
        hijo: sugeridos.isEmpty
            ? Text(
                'Aún no hay ventas con 2 o más productos en la misma venta. Cuando cobres varios productos '
                'juntos, aquí aparecerán las parejas que más se repiten.',
                style: hanken(13, color: C.onSurfaceVar))
            : Column(children: [
                for (final e in sugeridos.take(8))
                  Builder(builder: (_) {
                    final a = e.key.$1, b = e.key.$2;
                    final normal = tot[a]! / cant[a]! + tot[b]! / cant[b]!;
                    final combo = (normal * 0.92 * 2).round() / 2;
                    final gCombo = gan[a]! / cant[a]! + gan[b]! / cant[b]! - (normal - combo);
                    final pct = e.value / tickets.length * 100;
                    final items = [nombres[a]!, nombres[b]!];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${items[0]} + ${items[1]}', style: hanken(14, w: FontWeight.w600)),
                        Text('Juntos en ${e.value} ventas (${pct.toStringAsFixed(0)} % de todas)',
                            style: hanken(12, color: C.onSurfaceVar)),
                        const SizedBox(height: 8),
                        Row(children: [
                          _mini('Precio normal', bs(normal)),
                          _mini('Precio combo', bs(combo), color: C.secondary),
                          _mini('Ganas', bs(gCombo), color: gCombo <= 0 ? C.error : verde),
                        ]),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () => _guardarCombo(items.join(' + '), items, combo),
                            icon: Icon(Icons.bookmark_add_outlined, size: 18),
                            label: Text('Guardar combo'),
                          ),
                        ),
                      ]),
                    );
                  }),
              ]),
      ),
    ]);
  }

  // ---------- 6. Ganancia ----------
  Widget _ganancia() {
    if (_lineas.isEmpty) return _vacio('Todavía no hay ventas registradas en ${_t.nombre}.');
    final rank = _rankTodo;
    final porGan = [...rank]..sort((a, b) => b.gan.compareTo(a.gan));
    final maxG = porGan.isEmpty ? 0.0 : porGan.first.gan;
    final flojos = rank.take(10).where((r) => r.margen < 20).toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      _tarjeta(
        titulo: 'Los que más ganancia dejan',
        sub: 'Ganancia total acumulada',
        hijo: Column(children: [
          for (final r in porGan.take(10))
            _barraH(r.nombre, r.gan, maxG, bs(r.gan), color: const Color(0xFF1E8E3E), ancho: 110),
        ]),
      ),
      _tarjeta(
        titulo: 'Se venden mucho pero dejan poco',
        sub: 'Entre los 10 más vendidos, con margen menor al 20 %: revisa su precio',
        hijo: flojos.isEmpty
            ? Text('Ninguno: tus productos más vendidos tienen buen margen.',
                style: hanken(13, color: C.onSurfaceVar))
            : Column(children: [
                for (final r in flojos)
                  _fila(r.nombre, '${r.u} u vendidas · ganancia ${bs(r.gan)}',
                      derecha: Text('${r.margen.toStringAsFixed(0)} %', style: mono(13, color: C.error))),
              ]),
      ),
    ]);
  }

  // ---------- 7. Por agotarse ----------
  Widget _agotarse() {
    if (_t == Tienda.pension) {
      return _vacio('La pensión no lleva stock, por eso aquí no hay productos por agotarse.');
    }
    if (_productos.isEmpty) return _vacio('No hay productos en ${_t.nombre}.');
    final desde = DateTime.now().subtract(const Duration(days: 30));
    final u30 = <String, int>{};
    for (final l in _lineas) {
      if (l.f.isAfter(desde)) u30[l.clave] = (u30[l.clave] ?? 0) + l.cant;
    }
    final lista = <({String nombre, int stock, double dias, int pedir})>[];
    for (final p in _productos) {
      final v = u30['${p['id']}'] ?? 0;
      if (v == 0) continue;
      final stock = ((p['stock'] as num?) ?? 0).toInt();
      final diaria = v / 30;
      final dias = stock / diaria;
      if (dias > 10) continue;
      final pedir = (diaria * 15 - stock).ceil();
      lista.add((nombre: '${p['nombre']}', stock: stock, dias: dias, pedir: pedir > 0 ? pedir : 0));
    }
    lista.sort((a, b) => a.dias.compareTo(b.dias));
    return ListView(padding: const EdgeInsets.all(16), children: [
      _tarjeta(
        titulo: 'Para cuántos días te alcanza',
        sub: 'Según lo vendido en los últimos 30 días. Se muestran los que duran 10 días o menos.',
        hijo: lista.isEmpty
            ? Text('Ningún producto con ventas está por agotarse.', style: hanken(13, color: C.onSurfaceVar))
            : Column(children: [
                for (final e in lista)
                  _fila(
                    e.nombre,
                    'Stock ${e.stock} · para 15 días compra ~${e.pedir} u',
                    derecha: Text(
                      e.dias < 1 ? 'hoy' : '${e.dias.floor()} días',
                      style: mono(13, w: FontWeight.w700, color: e.dias < 3 ? C.error : C.secondary),
                    ),
                  ),
              ]),
      ),
    ]);
  }

  // ---------- 8. Alertas ----------
  Widget _alertas() {
    const verde = Color(0xFF1E8E3E);
    final ahora = DateTime.now();
    final eventos = Temporadas.proximos(_t.id, ahora);

    // Subidas y bajadas de costo detectadas en las compras que tú mismo registraste.
    final por = <String, List<(DateTime, double)>>{};
    final nombres = <String, String>{};
    for (final m in _costos) {
      final n = '${m['producto']}'.trim();
      if (n.isEmpty) continue;
      final k = n.toLowerCase();
      (por[k] ??= []).add((
        DateTime.parse('${m['fecha']}'.replaceFirst(' ', 'T')),
        ((m['precio'] as num?) ?? 0).toDouble(),
      ));
      nombres[k] = n;
    }
    final cambios = <({String nombre, double antes, double nuevo, double pct})>[];
    por.forEach((k, v) {
      if (v.length < 2) return;
      final antes = v[v.length - 2].$2, nuevo = v.last.$2;
      if (antes <= 0) return;
      cambios.add((nombre: nombres[k]!, antes: antes, nuevo: nuevo, pct: (nuevo - antes) / antes * 100));
    });
    final suben = cambios.where((c) => c.pct >= 5).toList()..sort((a, b) => b.pct.compareTo(a.pct));
    final bajan = cambios.where((c) => c.pct <= -5).toList()..sort((a, b) => a.pct.compareTo(b.pct));

    final mes = ahora.month, sig = mes % 12 + 1;

    return ListView(padding: const EdgeInsets.all(16), children: [
      _tarjeta(
        titulo: 'Fechas y temporadas que se vienen',
        sub: 'Próximos 75 días en ${_t.nombre}',
        hijo: eventos.isEmpty
            ? Text('No hay fechas fuertes en los próximos 75 días.', style: hanken(13, color: C.onSurfaceVar))
            : Column(children: [
                for (final e in eventos)
                  Builder(builder: (_) {
                    final faltan = e.diasFaltan(ahora);
                    final ya = !e.comprarDesde.isAfter(ahora);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(e.nombre, style: hanken(14, w: FontWeight.w700))),
                          Text(faltan == 0 ? 'hoy' : 'en $faltan días',
                              style: mono(12, color: faltan <= 14 ? C.error : C.secondary)),
                        ]),
                        Text(fechaCorta(e.fecha), style: hanken(12, color: C.onSurfaceVar)),
                        const SizedBox(height: 4),
                        Text(e.consejos[_t.id]!, style: hanken(13)),
                        const SizedBox(height: 4),
                        Text(
                          ya ? 'Ya es momento de comprar' : 'Compra desde el ${fechaCorta(e.comprarDesde)}',
                          style: hanken(12, w: FontWeight.w700, color: ya ? C.error : verde),
                        ),
                      ]),
                    );
                  }),
              ]),
      ),
      _tarjeta(
        titulo: 'Subidas de costo en tus compras',
        sub: 'Última compra comparada con la anterior del mismo producto',
        hijo: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (cambios.isEmpty)
            Text(
                'Necesito al menos 2 compras del mismo producto en Reinversión para comparar. '
                'Mientras más compras registres, mejor funciona esta alerta.',
                style: hanken(13, color: C.onSurfaceVar))
          else ...[
            if (suben.isEmpty)
              Text('Ningún producto subió de costo más de 5 %.', style: hanken(13, color: C.onSurfaceVar)),
            for (final c in suben.take(8))
              _fila(c.nombre, 'Antes ${bs(c.antes)} → ahora ${bs(c.nuevo)}. Revisa tu precio de venta.',
                  derecha: Text('▲ ${c.pct.toStringAsFixed(0)} %', style: mono(13, w: FontWeight.w700, color: C.error))),
            if (bajan.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Bajaron de costo: aprovecha para comprar más',
                  style: hanken(12.5, w: FontWeight.w700, color: verde)),
              for (final c in bajan.take(5))
                _fila(c.nombre, 'Antes ${bs(c.antes)} → ahora ${bs(c.nuevo)}',
                    derecha: Text('▼ ${c.pct.abs().toStringAsFixed(0)} %', style: mono(13, w: FontWeight.w700, color: verde))),
            ],
          ],
        ]),
      ),
      if (_t == Tienda.pension)
        _tarjeta(
          titulo: 'Insumos: tomate, papa y carne',
          sub: 'Tendencia habitual (referencial, no es un precio en vivo)',
          hijo: Column(children: [
            for (final i in Temporadas.insumos)
              Builder(builder: (_) {
                final String estado;
                final Color color;
                if (i.alza.contains(mes)) {
                  estado = 'En temporada de alza: compra al día, no almacenes de más';
                  color = C.error;
                } else if (i.alza.contains(sig)) {
                  estado = 'El próximo mes suele subir: compra antes';
                  color = C.error;
                } else if (i.baja.contains(mes)) {
                  estado = 'Temporada barata: aprovecha a comprar';
                  color = verde;
                } else {
                  estado = 'Sin tendencia marcada este mes';
                  color = C.outline;
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i.nombre, style: hanken(14, w: FontWeight.w700)),
                    Text(estado, style: hanken(13, w: FontWeight.w600, color: color)),
                    Text(i.nota, style: hanken(12, color: C.onSurfaceVar)),
                  ]),
                );
              }),
          ]),
        ),
      _tarjeta(
        hijo: Text(
          'Los precios oficiales los publica el INE cada mes en su boletín del IPC (ine.gob.bo). '
          'No se conoce una API pública de precios de mercado en Bolivia que la app pueda consultar, '
          'por eso estas alertas se basan en el calendario de fiestas y en tus propias compras.',
          style: hanken(12, color: C.onSurfaceVar),
        ),
      ),
    ]);
  }

  // ---------- pantalla ----------
  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return DefaultTabController(
      length: 8,
      child: Scaffold(
        backgroundColor: C.surface,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 16, 0),
              child: Row(children: [
                IconButton(
                  tooltip: 'Volver',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.arrow_back, color: C.onSurface),
                ),
                Text('Estadísticas', style: hanken(20, w: FontWeight.w700, spacing: -0.3)),
              ]),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                children: [
                  for (final t in Tienda.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        avatar: Icon(t.icono, size: 16),
                        label: Text(t.nombre),
                        selected: t == _t,
                        onSelected: (_) {
                          setState(() {
                            _t = t;
                            _listo = false;
                          });
                          _cargar();
                        },
                      ),
                    ),
                ],
              ),
            ),
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: C.secondary,
              unselectedLabelColor: C.onSurfaceVar,
              indicatorColor: C.secondary,
              dividerColor: Colors.transparent,
              labelStyle: hanken(13.5, w: FontWeight.w700),
              unselectedLabelStyle: hanken(13.5, w: FontWeight.w500),
              tabs: const [
                Tab(text: 'Resumen'),
                Tab(text: 'Alertas'),
                Tab(text: 'Top 5'),
                Tab(text: 'Meses'),
                Tab(text: 'Sin ventas'),
                Tab(text: 'Combos'),
                Tab(text: 'Ganancia'),
                Tab(text: 'Por agotarse'),
              ],
            ),
            Expanded(
              child: !_listo
                  ? const Center(child: CircularProgressIndicator())
                  // Cada pestaña se calcula solo cuando se abre (Builder), no las 8 en cada build.
                  : TabBarView(children: [
                      Builder(builder: (_) => _resumen()),
                      Builder(builder: (_) => _alertas()),
                      Builder(builder: (_) => _top()),
                      Builder(builder: (_) => _mesesTab()),
                      Builder(builder: (_) => _sinVentas()),
                      Builder(builder: (_) => _combos()),
                      Builder(builder: (_) => _ganancia()),
                      Builder(builder: (_) => _agotarse()),
                    ]),
            ),
          ]),
        ),
      ),
    );
  }
}
