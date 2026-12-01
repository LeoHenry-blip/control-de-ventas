import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'db.dart';
import 'tiendas.dart';

/// Genera el PDF con el listado de productos (agrupados por categoría) y, debajo, los combos.
class ListadoPdf {
  static String _m(Object? v) {
    final d = ((v as num?) ?? 0).toDouble();
    return d == d.roundToDouble() ? d.toStringAsFixed(0) : d.toStringAsFixed(2);
  }

  static Future<Uint8List> generar(String tienda) async {
    final nombreTienda = Tienda.values.firstWhere((t) => t.id == tienda, orElse: () => Tienda.licoreria).nombre;
    final productos = await Db.productos(tienda);
    final categorias = await Db.categorias(tienda);
    final combos = await Db.combos(tienda);

    // Fuentes con soporte de tildes y ñ.
    final base = pw.Font.ttf(await rootBundle.load('google_fonts/HankenGrotesk-Regular.ttf'));
    final negrita = pw.Font.ttf(await rootBundle.load('google_fonts/HankenGrotesk-Bold.ttf'));
    final doc = pw.Document(theme: pw.ThemeData.withFont(base: base, bold: negrita));

    // Grupos: cada categoría en su orden y al final los productos sin categoría.
    final grupos = <(String, List<Map<String, Object?>>)>[];
    final usados = <int>{};
    for (final c in categorias) {
      final id = c['id'] as int;
      final lista = productos.where((p) => p['categoria_id'] == id).toList()
        ..sort((a, b) => '${a['nombre']}'.toLowerCase().compareTo('${b['nombre']}'.toLowerCase()));
      if (lista.isEmpty) continue;
      usados.add(id);
      grupos.add(('${c['nombre']}', lista));
    }
    final sin = productos.where((p) => !usados.contains(p['categoria_id'])).toList()
      ..sort((a, b) => '${a['nombre']}'.toLowerCase().compareTo('${b['nombre']}'.toLowerCase()));
    if (sin.isNotEmpty) grupos.add(('Sin categoría', sin));

    final fecha = DateTime.now().toString().substring(0, 10);
    const cab = PdfColors.grey300;
    final estiloCab = pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10);
    const estiloCelda = pw.TextStyle(fontSize: 10);

    pw.Widget titulo(String t) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 14, bottom: 4),
          child: pw.Text(t, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        );

    var n = 0;
    final widgets = <pw.Widget>[
      pw.Text('Listado de productos · $nombreTienda',
          style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
      pw.Text(fecha, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
    ];

    for (final (nombre, lista) in grupos) {
      widgets.add(titulo(nombre));
      widgets.add(pw.TableHelper.fromTextArray(
        headers: ['N', 'Producto', 'P. capital', 'P. venta'],
        data: [
          for (final p in lista)
            ['${++n}', '${p['nombre']}', _m(p['precio_capital']), _m(p['precio_venta'])],
        ],
        headerStyle: estiloCab,
        cellStyle: estiloCelda,
        headerDecoration: const pw.BoxDecoration(color: cab),
        columnWidths: {
          0: const pw.FixedColumnWidth(32),
          1: const pw.FlexColumnWidth(),
          2: const pw.FixedColumnWidth(70),
          3: const pw.FixedColumnWidth(70),
        },
        cellAlignments: {
          0: pw.Alignment.center,
          1: pw.Alignment.centerLeft,
          2: pw.Alignment.centerRight,
          3: pw.Alignment.centerRight,
        },
        border: pw.TableBorder.all(color: PdfColors.grey500, width: .5),
      ));
    }
    if (grupos.isEmpty) {
      widgets.add(pw.Padding(
          padding: const pw.EdgeInsets.only(top: 14), child: pw.Text('No hay productos registrados.')));
    }

    if (combos.isNotEmpty) {
      widgets.add(titulo('Combos'));
      var k = 0;
      widgets.add(pw.TableHelper.fromTextArray(
        headers: ['N', 'Combo', 'Contiene', 'Precio'],
        data: [
          for (final c in combos)
            [
              '${++k}',
              '${c['nombre']}',
              ((c['items'] as List?) ?? const []).map((e) => e is Map ? '${e['nombre']}' : '$e').join(', '),
              _m(c['precio']),
            ],
        ],
        headerStyle: estiloCab,
        cellStyle: estiloCelda,
        headerDecoration: const pw.BoxDecoration(color: cab),
        columnWidths: {
          0: const pw.FixedColumnWidth(32),
          1: const pw.FlexColumnWidth(2),
          2: const pw.FlexColumnWidth(3),
          3: const pw.FixedColumnWidth(70),
        },
        cellAlignments: {
          0: pw.Alignment.center,
          1: pw.Alignment.centerLeft,
          2: pw.Alignment.centerLeft,
          3: pw.Alignment.centerRight,
        },
        border: pw.TableBorder.all(color: PdfColors.grey500, width: .5),
      ));
    }

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Página ${ctx.pageNumber} de ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
      ),
      build: (ctx) => widgets,
    ));
    return doc.save();
  }

  /// Genera el PDF y abre el menú de compartir/guardar/imprimir del sistema.
  static Future<void> compartir(String tienda) async {
    final bytes = await generar(tienda);
    await Printing.sharePdf(bytes: bytes, filename: 'listado_productos_$tienda.pdf');
  }
}
