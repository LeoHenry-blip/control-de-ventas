import 'package:flutter/widgets.dart';
import 'db.dart';

/// Para las secciones que se recargan cuando cambian los datos (`Db.version`).
///
/// Solo se recarga la sección que se está viendo. Si los datos cambian mientras está oculta
/// (otra sección u otra tienda), se anota y se recarga en cuanto se vuelve a mostrar.
/// Así una sola venta ya no dispara una recarga en cada sección de cada tienda.
///
/// Uso en un `State`:
///  - añadir `with RecargaVisible<MiPagina>`;
///  - definir [activa] (casi siempre `widget.activa`) y [cargar] (lo que lee de la base);
///  - llamar a [iniciarRecarga] en `initState` (en vez de `addListener` + la primera carga);
///  - llamar a [detenerRecarga] en `dispose`;
///  - llamar a [revisarActiva] en `didUpdateWidget`.
mixin RecargaVisible<T extends StatefulWidget> on State<T> {
  bool _sucia = false; // los datos cambiaron mientras la sección estaba oculta

  /// true mientras la sección se está viendo.
  bool get activa;

  /// Vuelve a leer los datos y reconstruye la pantalla.
  Future<void> cargar();

  /// Primera carga y suscripción a los cambios de datos.
  void iniciarRecarga() {
    Db.version.addListener(_alCambiarDatos);
    cargar();
  }

  void detenerRecarga() => Db.version.removeListener(_alCambiarDatos);

  void _alCambiarDatos() {
    if (activa) {
      _sucia = false;
      cargar();
    } else {
      _sucia = true;
    }
  }

  /// Llamar desde `didUpdateWidget`: si la sección acaba de mostrarse y tenía datos viejos, los recarga.
  void revisarActiva(bool eraActiva) {
    if (!eraActiva && activa && _sucia) {
      _sucia = false;
      cargar();
    }
  }
}
