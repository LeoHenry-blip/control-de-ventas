/// Calendario de fechas festivas de Bolivia y temporadas de insumos, para anticipar compras.
/// Funciona sin internet: las fechas fijas se calculan para cualquier año y las móviles
/// (Carnaval, Semana Santa, Gran Poder) se derivan de la Pascua.
class Evento {
  final String nombre;
  final DateTime fecha;

  /// Cuántos días antes conviene empezar a comprar.
  final int anticipacion;

  /// Consejo por tienda ('licoreria', 'libreria', 'pension'). Solo se muestra en las tiendas listadas.
  final Map<String, String> consejos;
  const Evento(this.nombre, this.fecha, this.anticipacion, this.consejos);

  int diasFaltan(DateTime hoy) => fecha.difference(DateTime(hoy.year, hoy.month, hoy.day)).inDays;
  DateTime get comprarDesde => fecha.subtract(Duration(days: anticipacion));
}

/// Tendencia habitual de precio de un insumo por mes (referencial: no es un precio en vivo).
class Insumo {
  final String nombre;
  final Set<int> alza; // meses (1-12) en que suele subir
  final Set<int> baja; // meses en que suele estar barato
  final String nota;
  const Insumo(this.nombre, this.alza, this.baja, this.nota);
}

class Temporadas {
  /// Domingo de Pascua (algoritmo gregoriano).
  static DateTime pascua(int y) {
    final a = y % 19, b = y ~/ 100, c = y % 100;
    final d = b ~/ 4, e = b % 4, f = (b + 8) ~/ 25;
    final g = (b - f + 1) ~/ 3;
    final h = (19 * a + b - d - g + 15) % 30;
    final i = c ~/ 4, k = c % 4;
    final l = (32 + 2 * e + 2 * i - h - k) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final mes = (h + l - 7 * m + 114) ~/ 31;
    final dia = ((h + l - 7 * m + 114) % 31) + 1;
    return DateTime(y, mes, dia);
  }

  static List<Evento> eventos(int y) {
    final p = pascua(y);
    return [
      Evento('Alasita', DateTime(y, 1, 24), 5, {
        'licoreria': 'Fiesta paceña: sube el movimiento de cerveza y refrescos.',
        'pension': 'Más gente en el centro: prepara algo más de almuerzos.',
      }),
      Evento('Inicio de clases', DateTime(y, 2, 1), 35, {
        'libreria': 'Pico del año: cuadernos, lápices, colores, forros, mochilas y fotocopias. '
            'Compra desde enero y negocia precio por mayor.',
      }),
      Evento('San Valentín', DateTime(y, 2, 14), 7, {
        'licoreria': 'Vinos, espumantes y licores para regalo.',
        'libreria': 'Tarjetas, globos, regalos y papel de regalo.',
      }),
      Evento('Carnaval', p.subtract(const Duration(days: 49)), 10, {
        'licoreria': 'Cerveza, hielo, refrescos y singani: la semana previa se vende mucho por caja.',
        'pension': 'La carne suele subir antes de Carnaval: asegura tu compra con tiempo.',
      }),
      Evento('Día del Padre', DateTime(y, 3, 19), 7, {
        'licoreria': 'Whisky, cerveza y vinos; estuches de regalo.',
        'libreria': 'Tarjetas y artículos de regalo.',
      }),
      Evento('Viernes Santo', p.subtract(const Duration(days: 2)), 5, {
        'licoreria': 'Consulta si tu municipio decreta restricción de venta de alcohol.',
        'pension': 'Baja la demanda de carne roja y sube el pescado: ajusta el menú.',
      }),
      Evento('Día del Trabajo', DateTime(y, 5, 1), 3, {
        'licoreria': 'Feriado con reuniones: cerveza y refrescos.',
      }),
      Evento('Día de la Madre', DateTime(y, 5, 27), 10, {
        'licoreria': 'Vinos, espumantes y licores de regalo.',
        'libreria': 'Tarjetas, regalos y papel de regalo.',
        'pension': 'Almuerzos familiares y reservas: sube la demanda.',
      }),
      Evento('Gran Poder (La Paz)', p.add(const Duration(days: 55)), 10, {
        'licoreria': 'Fiesta grande: pico de cerveza y singani. Compra por caja con anticipación.',
        'pension': 'Más clientes y visitantes: refuerza los almuerzos.',
      }),
      Evento('Año Nuevo Andino', DateTime(y, 6, 21), 7, {
        'licoreria': 'Reuniones y comida: cerveza, singani, vino y refrescos.',
        'pension': 'Pedidos para grupos: prepara más platos.',
      }),
      Evento('San Juan', DateTime(y, 6, 23), 5, {
        'licoreria': 'Fogatas y reuniones: singani, cerveza y bebidas calientes.',
      }),
      Evento('Día de La Paz', DateTime(y, 7, 16), 7, {
        'licoreria': 'Fiestas paceñas: sube el consumo de cerveza y licores.',
        'pension': 'Más movimiento: refuerza almuerzos.',
      }),
      Evento('Día de la Independencia', DateTime(y, 8, 6), 10, {
        'licoreria': 'Feriado con reuniones: cerveza, singani y refrescos.',
        'libreria': 'Banderas, láminas y trabajos escolares sobre la fecha.',
        'pension': 'Feriado: ajusta la cantidad de platos.',
      }),
      Evento('Día del Estudiante / Primavera', DateTime(y, 9, 21), 10, {
        'licoreria': 'Fiestas estudiantiles: licores y cerveza de precio económico en cantidad.',
        'libreria': 'Tarjetas, peluches, regalos y papelería de regalo.',
      }),
      Evento('Todos Santos', DateTime(y, 11, 1), 10, {
        'pension': 'Mucha demanda de comida: aprovisiona harina, azúcar y carne (suele subir).',
        'licoreria': 'Movimiento moderado: refrescos y cerveza.',
      }),
      Evento('Fin de año escolar', DateTime(y, 12, 1), 20, {
        'libreria': 'Graduaciones y cierre de gestión: impresiones, tarjetas, regalos para profesores y manualidades.',
      }),
      Evento('Navidad', DateTime(y, 12, 24), 14, {
        'licoreria': 'Espumantes, vinos, singani y cerveza. Los proveedores se agotan: compra con 2 semanas.',
        'libreria': 'Tarjetas, papel de regalo y artículos de regalo.',
        'pension': 'Pedidos para llevar: carne y pollo suben, asegura precio temprano.',
      }),
      Evento('Fin de año', DateTime(y, 12, 31), 14, {
        'licoreria': 'Pico del año: cerveza, singani, espumantes, hielo y refrescos.',
        'pension': 'Muchos pedidos de platos para llevar.',
      }),
    ];
  }

  /// Eventos de [tienda] que ocurren en los próximos [dias] días, del más cercano al más lejano.
  static List<Evento> proximos(String tienda, DateTime hoy, {int dias = 75}) {
    final lista = [...eventos(hoy.year), ...eventos(hoy.year + 1)]
        .where((e) => e.consejos.containsKey(tienda))
        .where((e) {
      final f = e.diasFaltan(hoy);
      return f >= 0 && f <= dias;
    }).toList();
    lista.sort((a, b) => a.fecha.compareTo(b.fecha));
    return lista;
  }

  /// Tendencias habituales (referenciales). Los precios reales los publica el INE cada mes.
  static const insumos = [
    Insumo('Papa', {9, 10, 11, 12}, {4, 5, 6},
        'La cosecha (abril a junio) la abarata; hacia septiembre-diciembre suele escasear.'),
    Insumo('Tomate', {2, 3, 8, 9}, {10, 11},
        'Sube por las lluvias (bloqueos y transporte) y por las heladas de invierno.'),
    Insumo('Carne de res', {12, 1, 2}, <int>{},
        'Sube con las fiestas de fin de año y Carnaval; en Semana Santa baja la demanda.'),
  ];
}
