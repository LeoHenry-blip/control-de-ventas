import 'package:flutter/foundation.dart';

/// Una línea de la venta en curso (un producto con su cantidad y precio).
class LineaVenta {
  final int id;
  final String nombre;
  final double capital;
  double precio; // se puede cambiar en la venta (descuento, precio especial)
  int cantidad;
  LineaVenta(this.id, this.nombre, this.capital, this.precio, this.cantidad);

  double get subtotal => precio * cantidad;
}

/// Venta en curso de una tienda. Se comparte entre el inventario (botón +) y la pantalla
/// de ventas, así lo que se añade en una aparece en la otra.
/// - Licorería: cada línea es producto + cantidad + precio.
/// - Librería: cada línea es el conteo del día de un producto (a precio de lista).
class Carrito extends ChangeNotifier {
  final List<LineaVenta> lineas = [];

  bool get vacio => lineas.isEmpty;
  int get unidades => lineas.fold(0, (s, l) => s + l.cantidad);
  double get total => lineas.fold(0.0, (s, l) => s + l.subtotal);

  /// Unidades de un producto que ya están en la venta.
  int cantidadDe(int id) => lineas.where((l) => l.id == id).fold(0, (s, l) => s + l.cantidad);

  /// Suma [cantidad] unidades; si ya hay una línea del mismo producto y precio, la aumenta.
  void agregar(int id, String nombre, double capital, double precio, int cantidad) {
    final i = lineas.indexWhere((l) => l.id == id && l.precio == precio);
    if (i >= 0) {
      lineas[i].cantidad += cantidad;
    } else {
      lineas.add(LineaVenta(id, nombre, capital, precio, cantidad));
    }
    notifyListeners();
  }

  /// Sube o baja ([delta] puede ser negativo) las unidades de un producto (una línea por producto).
  /// Si llega a 0 la línea desaparece.
  void sumar(int id, String nombre, double capital, double precio, int delta) {
    final i = lineas.indexWhere((l) => l.id == id);
    if (i < 0) {
      if (delta > 0) lineas.add(LineaVenta(id, nombre, capital, precio, delta));
    } else {
      lineas[i].cantidad += delta;
      if (lineas[i].cantidad <= 0) lineas.removeAt(i);
    }
    notifyListeners();
  }

  /// Cambia el precio unitario de una línea de la venta.
  void cambiarPrecio(int indice, double precio) {
    lineas[indice].precio = precio;
    notifyListeners();
  }

  void quitarEn(int indice) {
    lineas.removeAt(indice);
    notifyListeners();
  }

  void limpiar() {
    lineas.clear();
    notifyListeners();
  }
}
