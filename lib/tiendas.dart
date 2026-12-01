import 'package:flutter/material.dart';

/// Las tres tiendas de la plataforma. El [id] es lo que se guarda en la columna `tienda`
/// de la base de datos.
enum Tienda {
  licoreria('licoreria', 'Licorería', Icons.sports_bar, Icons.liquor_outlined),
  libreria('libreria', 'Librería', Icons.menu_book, Icons.menu_book_outlined),
  pension('pension', 'Pensión / Almuerzos', Icons.restaurant, Icons.restaurant_outlined);

  final String id;
  final String nombre;
  final IconData icono;

  /// Ícono que se muestra en un producto sin foto.
  final IconData iconoProducto;
  const Tienda(this.id, this.nombre, this.icono, this.iconoProducto);

  /// Las tres tiendas tienen reinversión: en licorería y librería se vuelve a comprar y se ajustan precios;
  /// en la pensión solo se anota qué se compró y a qué precio.
  bool get tieneReinversion => true;

  /// Las tres tiendas venden desde el inventario con el botón + de cada producto.
  bool get vendeProductos => true;
}
