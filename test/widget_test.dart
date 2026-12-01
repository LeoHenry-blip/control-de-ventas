import 'package:flutter_test/flutter_test.dart';

import 'package:licoreria/db.dart';

void main() {
  // Costo promedio ponderado al reponer inventario:
  // (stock × costo actual + cantidad × precio pagado) / (stock + cantidad)
  test('costoPromedio mezcla el stock actual con la nueva compra', () {
    // 10 uds a Bs 5 + 10 uds a Bs 7 = Bs 6.00 de promedio
    expect(Db.costoPromedio(10, 5, 10, 7), 6.0);
  });

  test('costoPromedio con stock 0 es el precio de la compra', () {
    expect(Db.costoPromedio(0, 0, 12, 10), 10.0);
  });

  test('costoPromedio redondea a 2 decimales', () {
    expect(Db.costoPromedio(1, 10, 2, 11), 10.67);
  });
}
