import 'dart:convert';
import 'package:flutter/material.dart';
import '../db.dart';
import '../estilos.dart';
import '../recarga.dart';
import '../tiendas.dart';
import '../toast.dart';
import 'editar_reinversion.dart';

/// Una línea de producto (de una venta o de una reinversión).
class _Linea {
  final String producto;
  final double precio;
  final int cantidad;
  final double total;

  /// Momento y forma de pago ('efectivo' o 'qr'); solo se usan en las ventas.
  final DateTime? fecha;
  final String pago;
  // Identificadores para editar reinversiones (reposición o compra anotada de la pensión).
  final int? reinversionId;
  final int? compraId;
  const _Linea(this.producto, this.precio, this.cantidad, this.total,
      {this.fecha, this.pago = 'efectivo', this.reinversionId, this.compraId});
}

/// Un retiro de ganancias registrado ese día.
class _Retiro {
  final DateTime fecha;
  final double monto;
  final String? nota;
  const _Retiro(this.fecha, this.monto, this.nota);
}

/// Todo lo registrado en un mismo día.
class _Dia {
  final DateTime dia;
  final ventas = <_Linea>[];
  final reinversiones = <_Linea>[];
  final retiros = <_Retiro>[];
  _Dia(this.dia);
}

/// Historial de una tienda: una tarjeta por día con sus ventas y sus reinversiones (en la pensión,
/// las compras anotadas). Cada lista muestra producto / precio / cantidad / total. Arriba, una
/// tarjeta con la ganancia neta disponible y un menú para retirarla (queda anotado como un día más).
///
/// El día de la licorería va de 10:00 a 10:00 del día siguiente: una venta a las 09:30 del
/// miércoles todavía cuenta para el martes. Librería y pensión usan el día normal (24 horas).
class MovimientosPage extends StatefulWidget {
  final Tienda tienda;

  /// false mientras la sección está oculta: no se recarga hasta que se vuelva a mostrar.
  final bool activa;
  const MovimientosPage({super.key, required this.tienda, this.activa = true});
  @override
  State<MovimientosPage> createState() => _MovimientosPageState();
}

class _MovimientosPageState extends State<MovimientosPage> with RecargaVisible<MovimientosPage> {
  static const _horaCorteLico = 10;

  /// Solo se cargan los últimos días; "Ver más" amplía la ventana de a [_diasPorBloque].
  static const _diasPorBloque = 30;

  List<_Dia> _dias = [];
  final _abiertos = <DateTime>{}; // días desplegados
  bool _cargado = false;
  int _ventanaDias = _diasPorBloque; // cuántos días hacia atrás se cargan
  bool _hayMas = false; // hay registros más antiguos que la ventana
  bool _cargandoMas = false;
  double _gananciaDisponible = 0;
  bool _retirando = false;
  final _mesesAbiertos = <DateTime>{}; // meses desplegados (primer día del mes)
  bool _mesInicial = false; // el mes más reciente se abre solo la primera vez

  bool get _turnoLico => widget.tienda == Tienda.licoreria;

  @override
  void initState() {
    super.initState();
    iniciarRecarga();
  }

  @override
  void didUpdateWidget(MovimientosPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    revisarActiva(oldWidget.activa);
  }

  @override
  bool get activa => widget.activa;

  @override
  Future<void> cargar() => _cargar();

  @override
  void dispose() {
    detenerRecarga();
    super.dispose();
  }

  DateTime _parse(Object? f) => DateTime.parse((f as String).replaceFirst(' ', 'T'));

  /// Día al que pertenece un registro (en la licorería, el día empieza a las 10:00).
  DateTime _diaDe(DateTime f) {
    final d = _turnoLico ? f.subtract(const Duration(hours: _horaCorteLico)) : f;
    return DateTime(d.year, d.month, d.day);
  }

  double _num(Object? v) => (v as num?)?.toDouble() ?? 0;

  Future<void> _cargar() async {
    final t = widget.tienda;
    final desde = _desdeTexto;
    final dias = <DateTime, _Dia>{};
    _Dia dia(DateTime f) {
      final k = _diaDe(f);
      return dias.putIfAbsent(k, () => _Dia(k));
    }

    if (t == Tienda.pension) {
      // Cada venta de la pensión se lista por artículo (igual que licorería y librería).
      for (final r in await Db.tabla('Pension', t.id, desde)) {
        final fecha = _parse(r['fecha']);
        final pago = (r['pago'] as String?) ?? 'efectivo';
        final lineas = dia(fecha).ventas;
        // Registros viejos: el almuerzo tenía precio fijo y los adicionales no tenían detalle.
        final alm = (r['almuerzos'] as num).toInt();
        if (alm > 0) {
          lineas.add(_Linea('Almuerzo completo', _num(r['precio_almuerzo']), alm, alm * _num(r['precio_almuerzo']),
              fecha: fecha, pago: pago));
        }
        var hayDetalle = false;
        final det = r['detalle'] as String?;
        if (det != null && det.isNotEmpty) {
          try {
            for (final e in jsonDecode(det) as List) {
              final c = (e['cantidad'] as num).toInt();
              final p = _num(e['precio']);
              lineas.add(_Linea('${e['nombre']}', p, c, p * c, fecha: fecha, pago: pago));
              hayDetalle = true;
            }
          } catch (_) {}
        }
        final ad = (r['adicionales'] as num).toInt();
        if (!hayDetalle && ad > 0) {
          lineas.add(_Linea('Adicionales', _num(r['precio_adicional']), ad, ad * _num(r['precio_adicional']),
              fecha: fecha, pago: pago));
        }
      }
      // Reinversión de la pensión: lo que se compró y a qué precio.
      for (final r in await Db.comprasPension(desde)) {
        final p = _num(r['precio']);
        dia(_parse(r['fecha'])).reinversiones.add(
            _Linea('${r['producto']}', p, 1, p, fecha: _parse(r['fecha']), compraId: (r['id'] as num?)?.toInt()));
      }
    } else {
      for (final r in await Db.tabla('Ventas', t.id, desde)) {
        final fecha = _parse(r['fecha']);
        dia(fecha).ventas.add(_Linea('${r['producto'] ?? 'Producto eliminado'}',
            _num(r['precio_unitario']), (r['cantidad'] as num).toInt(), _num(r['total']),
            fecha: fecha, pago: (r['pago'] as String?) ?? 'efectivo'));
      }
      if (t.tieneReinversion) {
        for (final r in await Db.reinversionesLineas(t.id, desde)) {
          dia(_parse(r['fecha'])).reinversiones.add(_Linea('${r['producto'] ?? 'Producto eliminado'}',
              _num(r['precio_unitario']), (r['cantidad'] as num).toInt(), _num(r['subtotal']),
              reinversionId: (r['reinversion_id'] as num?)?.toInt()));
        }
      }
    }

    // Retiros de ganancias: se muestran como un bloque más dentro del día en que se hicieron.
    for (final r in await Db.retirosGanancia(t.id, desde)) {
      dia(_parse(r['fecha'] as String)).retiros.add(_Retiro(_parse(r['fecha'] as String), _num(r['monto']), r['nota'] as String?));
    }

    final lista = dias.values.toList()..sort((a, b) => b.dia.compareTo(a.dia));
    final hayMas = await Db.hayRegistrosAntes(t.id, desde);
    final ganancia = await Db.gananciaNetaDisponible(t.id);
    if (mounted) {
      setState(() {
        _dias = lista;
        if (!_mesInicial && lista.isNotEmpty) {
          _mesesAbiertos.add(DateTime(lista.first.dia.year, lista.first.dia.month));
          _mesInicial = true;
        }
        _hayMas = hayMas;
        _cargado = true;
        _gananciaDisponible = ganancia;
      });
    }
  }

  /// Desde cuándo se cargan los registros (AAAA-MM-DD hh:mm:ss). Empieza al inicio de un día del
  /// historial (a las 10:00 en la licorería) para no dejar un día cortado a la mitad.
  String get _desdeTexto {
    final hoy = _diaDe(DateTime.now());
    final d = DateTime(hoy.year, hoy.month, hoy.day - _ventanaDias, _turnoLico ? _horaCorteLico : 0);
    return d.toString().substring(0, 19);
  }

  Future<void> _verMas() async {
    setState(() {
      _ventanaDias += _diasPorBloque;
      _cargandoMas = true;
    });
    try {
      await _cargar();
    } finally {
      if (mounted) setState(() => _cargandoMas = false);
    }
  }

  // ---------- Retirar ganancias ----------
  void _msg(String t, {bool error = false}) => Toast.mostrar(context, t, error: error);

  Future<void> _abrirRetiro() async {
    final monto = TextEditingController();
    final nota = TextEditingController();
    final resultado = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.lowest,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        String? error;
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Retirar ganancias', style: hanken(18, w: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('Disponible: ${bs(_gananciaDisponible)}', style: hanken(13, color: C.onSurfaceVar)),
                const SizedBox(height: 16),
                TextField(
                  controller: monto,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: mono(18, w: FontWeight.w700),
                  decoration: InputDecoration(
                    hintText: 'Monto a retirar',
                    prefixText: 'Bs ',
                    isDense: true,
                    filled: true,
                    fillColor: C.containerLow,
                    errorText: error,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nota,
                  textCapitalization: TextCapitalization.sentences,
                  style: hanken(14),
                  decoration: InputDecoration(
                    hintText: 'Nota (opcional)',
                    isDense: true,
                    filled: true,
                    fillColor: C.containerLow,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: C.primary,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () {
                      final v = double.tryParse(monto.text.replaceAll(',', '.').trim());
                      if (v == null || v <= 0) {
                        setS(() => error = 'Escribe un monto válido');
                        return;
                      }
                      if (v > _gananciaDisponible + 0.009) {
                        setS(() => error = 'No hay esa ganancia disponible');
                        return;
                      }
                      Navigator.pop(ctx, v);
                    },
                    child: Text('Retirar', style: hanken(15, w: FontWeight.w600, color: Colors.white)),
                  ),
                ),
              ]),
            ),
          ),
        );
      }),
    );
    if (resultado == null || !mounted) return;
    // El tope se vuelve a calcular ahora mismo: el valor de la pantalla pudo quedar viejo (p. ej. si el
    // otro celular registró un retiro o una venta mientras tanto).
    final disponible = await Db.gananciaNetaDisponible(widget.tienda.id);
    if (resultado > disponible + 0.009) {
      if (mounted) _msg('No hay esa ganancia disponible (hay ${bs(disponible)})', error: true);
      await _cargar();
      return;
    }
    setState(() => _retirando = true);
    try {
      await Db.registrarRetiroGanancia(widget.tienda.id, resultado,
          nota: nota.text.isEmpty ? null : nota.text);
      await _cargar();
      if (mounted) _msg('Retiro registrado: ${bs(resultado)}');
    } catch (e) {
      if (mounted) _msg('No se pudo registrar el retiro: $e', error: true);
    } finally {
      if (mounted) setState(() => _retirando = false);
    }
  }

  // ---------- Diagnóstico temporal ----------
  Future<void> _diagnostico() async {
    final d = await Db.diagnosticoHistorial(widget.tienda.id);
    if (!mounted) return;
    final repetidas = (d['repetidas'] as List).cast<String>();
    final dupV = (d['dupVentas'] as num?)?.toInt() ?? 0;
    final dupR = (d['dupRetiros'] as num?)?.toInt() ?? 0;
    final dupI = (d['dupReinversiones'] as num?)?.toInt() ?? 0;
    final hayDup = dupV + dupR + dupI > 0;
    String b(Object? v) => bs((v as num?) ?? 0);
    final quitar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.lowest,
        title: Text('Diagnóstico · ${widget.tienda.nombre}', style: hanken(17, w: FontWeight.w600)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('GANANCIA NETA', style: hanken(11, w: FontWeight.w700, color: C.onSurfaceVar)),
            Text('Generada por ventas: ${b(d['generada'])}', style: hanken(13)),
            Text('Retirada (${d['retiros']} retiros): ${b(d['retirado'])}', style: hanken(13)),
            Text('Neta = ${b(d['neta'])}', style: hanken(13, w: FontWeight.w700)),
            const SizedBox(height: 10),
            Text('VENTAS', style: hanken(11, w: FontWeight.w700, color: C.onSurfaceVar)),
            Text('${d['ventas']} ventas, ${d['ventasNegativas']} con ganancia negativa (${b(d['sumaNegativas'])})',
                style: hanken(13)),
            const SizedBox(height: 10),
            Text('REGISTROS REPETIDOS', style: hanken(11, w: FontWeight.w700, color: C.onSurfaceVar)),
            Text('Ventas: $dupV · Retiros: $dupR · Reinversiones: $dupI',
                style: hanken(13, color: hayDup ? C.error : null)),
            const SizedBox(height: 10),
            Text('REINVERSIONES', style: hanken(11, w: FontWeight.w700, color: C.onSurfaceVar)),
            Text('Líneas ya borradas que siguen guardadas: ${d['lineasConLapida']}', style: hanken(13)),
            if (repetidas.isEmpty)
              Text('Sin productos repetidos en una misma reinversión', style: hanken(13))
            else
              for (final r in repetidas) Text(r, style: hanken(13, color: C.error)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cerrar')),
          if (hayDup)
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: C.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Quitar repetidos'),
            ),
        ],
      ),
    );
    if (quitar == true) {
      try {
        final n = await Db.quitarDuplicados(widget.tienda.id);
        if (mounted) _msg('Se quitaron $n registros repetidos');
        await _cargar();
      } catch (e) {
        if (mounted) _msg('No se pudo limpiar: $e', error: true);
      }
    }
  }

  // ---------- Formato ----------
  static const _meses = [
    'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
    'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'
  ];

  /// 25 - noviembre - 2026
  String _corto(DateTime d) => '${d.day} - ${_meses[d.month - 1]} - ${d.year}';

  /// Noviembre 2026
  String _tituloMes(DateTime d) {
    final m = _meses[d.month - 1];
    return '${m[0].toUpperCase()}${m.substring(1)} ${d.year}';
  }

  /// Los días ya ordenados (más nuevo primero), agrupados por mes.
  List<List<_Dia>> _porMes() {
    final m = <DateTime, List<_Dia>>{};
    for (final d in _dias) {
      m.putIfAbsent(DateTime(d.dia.year, d.dia.month), () => []).add(d);
    }
    return m.values.toList();
  }

  String _titulo(DateTime d) {
    const dias = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
    final n = dias[d.weekday - 1];
    return '${n[0].toUpperCase()}${n.substring(1)} ${_corto(d)}';
  }

  String _hora(DateTime f) =>
      '${f.hour.toString().padLeft(2, '0')}:${f.minute.toString().padLeft(2, '0')}';

  /// AAAA-MM-DD HH:MM:SS (formato que usa la base de datos).
  String _fmtFecha(DateTime f) {
    String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
    return '${f.year}-${p(f.month)}-${p(f.day)} ${p(f.hour)}:${p(f.minute)}:${p(f.second)}';
  }

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    if (!_cargado) return const Center(child: CircularProgressIndicator());
    final meses = _porMes();
    return Column(children: [
      _tarjetaGanancia(),
      Expanded(
        child: _dias.isEmpty && !_hayMas
            ? Center(child: Text('Aún no hay registros', style: hanken(14, color: C.outline)))
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                itemCount: meses.length + (_hayMas ? 1 : 0),
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (_, i) => i < meses.length ? _tarjetaMes(meses[i]) : _botonVerMas(),
              ),
      ),
    ]);
  }

  /// Tarjeta superior con la ganancia neta disponible y el menú de 3 puntos para retirarla.
  Widget _tarjetaGanancia() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 6, 14),
        decoration: BoxDecoration(color: C.lowest, borderRadius: BorderRadius.circular(12), boxShadow: sombraSm),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: C.container, borderRadius: BorderRadius.circular(10)),
            child: Icon(Icons.savings_outlined, color: C.secondary, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('GANANCIA NETA', style: hanken(11, w: FontWeight.w700, color: C.onSurfaceVar, spacing: .6)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(bs(_gananciaDisponible),
                    style: mono(20, w: FontWeight.w700, color: _gananciaDisponible < 0 ? C.error : null)),
              ),
            ]),
          ),
          if (_retirando)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            PopupMenuButton<String>(
              tooltip: 'Más',
              color: C.lowest,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              icon: Icon(Icons.more_vert, color: C.onSurfaceVar),
              onSelected: (v) {
                if (v == 'retirar') _abrirRetiro();
                if (v == 'diagnostico') _diagnostico();
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'retirar',
                  child: Row(children: [
                    Icon(Icons.payments_outlined, size: 20, color: C.secondary),
                    const SizedBox(width: 10),
                    const Text('Retirar ganancias'),
                  ]),
                ),
                PopupMenuItem(
                  value: 'diagnostico',
                  child: Row(children: [
                    Icon(Icons.bug_report_outlined, size: 20, color: C.onSurfaceVar),
                    const SizedBox(width: 10),
                    const Text('Diagnóstico (temporal)'),
                  ]),
                ),
              ],
            ),
        ]),
      ),
    );
  }

  /// Un mes (p. ej. "Noviembre 2026") con el total de sus ventas; al tocarlo muestra sus días.
  Widget _tarjetaMes(List<_Dia> dias) {
    final p = dias.first.dia;
    final clave = DateTime(p.year, p.month);
    final abierto = _mesesAbiertos.contains(clave);
    final ventas = dias.fold(0.0, (s, d) => s + d.ventas.fold(0.0, (a, l) => a + l.total));
    final reinv = dias.fold(0.0, (s, d) => s + d.reinversiones.fold(0.0, (a, l) => a + l.total));
    final retiros = dias.fold(0.0, (s, d) => s + d.retiros.fold(0.0, (a, r) => a + r.monto));

    return Container(
      decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: () => setState(() => abierto ? _mesesAbiertos.remove(clave) : _mesesAbiertos.add(clave)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_tituloMes(p), style: hanken(18, w: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 12, children: [
                    Text('Ventas ${bs(ventas)}', style: hanken(12, w: FontWeight.w600, color: C.secondary)),
                    if (reinv > 0)
                      Text('Inversión ${bs(reinv)}', style: hanken(12, w: FontWeight.w600, color: C.error)),
                    if (retiros > 0)
                      Text('Retiros ${bs(retiros)}', style: hanken(12, w: FontWeight.w600, color: C.onSurfaceVar)),
                  ]),
                ]),
              ),
              Icon(abierto ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, color: C.outline),
            ]),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topCenter,
          child: !abierto
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  child: Column(children: [
                    for (var i = 0; i < dias.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      _tarjetaDia(dias[i]),
                    ],
                  ]),
                ),
        ),
      ]),
    );
  }

  /// Al final de la lista: carga otros 30 días hacia atrás.
  Widget _botonVerMas() => Center(
        child: TextButton.icon(
          onPressed: _cargandoMas ? null : _verMas,
          icon: _cargandoMas
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(Icons.history, size: 18, color: C.secondary),
          label: Text('Ver $_diasPorBloque días más', style: hanken(13, w: FontWeight.w600, color: C.secondary)),
        ),
      );

  Widget _tarjetaDia(_Dia d) {
    final pension = widget.tienda == Tienda.pension;
    final siguiente = DateTime(d.dia.year, d.dia.month, d.dia.day + 1);
    final totalVentas = d.ventas.fold(0.0, (s, l) => s + l.total);
    final totalReinv = d.reinversiones.fold(0.0, (s, l) => s + l.total);
    final totalRetiros = d.retiros.fold(0.0, (s, r) => s + r.monto);

    final abierto = _abiertos.contains(d.dia);
    final hayVentas = d.ventas.isNotEmpty;

    return Container(
      decoration: BoxDecoration(color: C.lowest, borderRadius: BorderRadius.circular(12), boxShadow: sombraSm),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Cabecera: al tocarla se despliega o se recoge la lista del día.
        InkWell(
          onTap: () => setState(() => abierto ? _abiertos.remove(d.dia) : _abiertos.add(d.dia)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_titulo(d.dia), style: hanken(16, w: FontWeight.w700)),
                  if (_turnoLico)
                    Text('de 10:00 del ${_corto(d.dia)} a 10:00 del ${_corto(siguiente)}',
                        style: hanken(11, color: C.onSurfaceVar)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 12, children: [
                    if (hayVentas)
                      Text('Ventas ${bs(totalVentas)}', style: hanken(12, w: FontWeight.w600, color: C.secondary)),
                    if (d.reinversiones.isNotEmpty)
                      Text('Inversión ${bs(totalReinv)}', style: hanken(12, w: FontWeight.w600, color: C.error)),
                    if (d.retiros.isNotEmpty)
                      Text('Retiros ${bs(totalRetiros)}', style: hanken(12, w: FontWeight.w600, color: C.onSurfaceVar)),
                  ]),
                ]),
              ),
              Icon(abierto ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, color: C.outline),
            ]),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topCenter,
          child: !abierto
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (hayVentas) ..._ventasPorPago(d.ventas),
                    if (d.reinversiones.isNotEmpty) ...[
                      if (hayVentas) const SizedBox(height: 14),
                      _seccion('Inversiones', totalReinv, color: C.error),
                      pension ? _filasCompras(d.reinversiones) : _tablaReinversiones(d.reinversiones),
                    ],
                    if (d.retiros.isNotEmpty) ...[
                      if (hayVentas || d.reinversiones.isNotEmpty) const SizedBox(height: 14),
                      _seccion('Retiros de ganancias', totalRetiros, color: C.onSurfaceVar),
                      _filasRetiros(d.retiros),
                    ],
                  ]),
                ),
        ),
      ]),
    );
  }

  /// Ventas del día separadas en efectivo y QR, cada grupo en el orden en que se vendió.
  List<Widget> _ventasPorPago(List<_Linea> ventas) {
    final grupos = <Widget>[];
    for (final (pago, titulo) in const [('efectivo', 'Ventas en efectivo'), ('qr', 'Ventas por QR')]) {
      final lineas = ventas.where((l) => l.pago == pago).toList()..sort((a, b) => a.fecha!.compareTo(b.fecha!));
      if (lineas.isEmpty) continue;
      if (grupos.isNotEmpty) grupos.add(const SizedBox(height: 14));
      grupos.add(_seccion(titulo, lineas.fold(0.0, (s, l) => s + l.total), color: C.secondary));
      grupos.add(_tabla(lineas));
    }
    return grupos;
  }

  /// Título de la sección con su total del día a la derecha.
  Widget _seccion(String titulo, double total, {required Color color}) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [
          Text(titulo.toUpperCase(), style: hanken(11, w: FontWeight.w700, color: C.onSurfaceVar, spacing: .6)),
          const Spacer(),
          Text(bs(total), style: mono(15, w: FontWeight.w700, color: color)),
        ]),
      );

  /// Lista producto / precio / cantidad / total.
  Widget _tabla(List<_Linea> lineas, {void Function(_Linea)? onTap}) {
    TextStyle cab() => hanken(10, w: FontWeight.w600, color: C.outline);

    Widget fila(Widget nombre, Widget precio, Widget cant, Widget total) => Row(children: [
          Expanded(child: nombre),
          SizedBox(width: 56, child: Align(alignment: Alignment.centerRight, child: precio)),
          SizedBox(width: 38, child: Align(alignment: Alignment.centerRight, child: cant)),
          SizedBox(width: 68, child: Align(alignment: Alignment.centerRight, child: total)),
        ]);

    return Column(children: [
      fila(Text('Producto', style: cab()), Text('Precio', style: cab()), Text('Cant.', style: cab()),
          Text('Total', style: cab())),
      Divider(height: 8, color: C.container),
      for (final l in lineas)
        InkWell(
          onTap: onTap == null ? null : () => onTap(l),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: fila(
              Text(l.producto, maxLines: 2, overflow: TextOverflow.ellipsis, style: hanken(13, w: FontWeight.w500)),
              Text(l.precio.toStringAsFixed(2), style: mono(12, w: FontWeight.w500)),
              Text('${l.cantidad}', style: mono(12, w: FontWeight.w500)),
              Text(l.total.toStringAsFixed(2), style: mono(12, w: FontWeight.w700)),
            ),
          ),
        ),
    ]);
  }

  /// Lista producto / precio / cantidad / total de reinversiones; toca una línea para editarla.
  Widget _tablaReinversiones(List<_Linea> lineas) {
    return _tabla(lineas, onTap: (l) async {
      final id = l.reinversionId;
      if (id == null) return;
      final ok = await editarReinversion(context, id, widget.tienda.id);
      if (ok == true) await _cargar();
    });
  }

  /// Compras de la pensión: producto y el precio al que se compró; toca una para editarla.
  Widget _filasCompras(List<_Linea> compras) => Column(children: [
        for (final c in compras)
          InkWell(
            onTap: c.compraId == null
                ? null
                : () async {
                    final ok = await editarCompraPension(context, {
                      'id': c.compraId,
                      'producto': c.producto,
                      'precio': c.total,
                      'fecha': _fmtFecha(c.fecha ?? DateTime.now()),
                    });
                    if (ok == true) await _cargar();
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Expanded(child: Text(c.producto, maxLines: 2, overflow: TextOverflow.ellipsis, style: hanken(13, w: FontWeight.w500))),
                Text(c.total.toStringAsFixed(2), style: mono(12, w: FontWeight.w700)),
                if (c.compraId != null) Icon(Icons.edit_outlined, size: 14, color: C.outline),
              ]),
            ),
          ),
      ]);

  /// Retiros de ganancias del día: hora, monto y la nota (si tiene).
  Widget _filasRetiros(List<_Retiro> retiros) => Column(children: [
        for (final r in retiros)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_hora(r.fecha), style: hanken(13, w: FontWeight.w500)),
                  if (r.nota != null && r.nota!.isNotEmpty)
                    Text(r.nota!, style: hanken(11, color: C.onSurfaceVar)),
                ]),
              ),
              Text(r.monto.toStringAsFixed(2), style: mono(12, w: FontWeight.w700)),
            ]),
          ),
      ]);
}
