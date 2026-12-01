// Las pantallas no son `const` a propósito: así se reconstruyen al cambiar de tema.
// ignore_for_file: prefer_const_constructors
import 'package:flutter/material.dart';
import 'carrito.dart';
import 'estilos.dart';
import 'pantallas/ajustes_page.dart';
import 'pantallas/estadisticas_page.dart';
import 'pantallas/tienda_page.dart';
import 'tiendas.dart';

class LicoreriaApp extends StatelessWidget {
  const LicoreriaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: Tema.modo,
      builder: (context, modo, _) => ValueListenableBuilder<double>(
        valueListenable: Tema.escala,
        builder: (context, escala, __) => MaterialApp(
          title: 'Control Negocios',
          debugShowCheckedModeBanner: false,
          theme: Tema.datos(Brightness.light),
          darkTheme: Tema.datos(Brightness.dark),
          themeMode: modo,
          // Antes de pintar cualquier pantalla se fija la paleta (claro u oscuro) que usa `C`
          // y se aplica la escala de letra elegida en Ajustes (independiente del tamaño de fuente
          // del sistema, para que se vea igual de consistente en cualquier celular).
          builder: (context, child) {
            C.oscuro = Theme.of(context).brightness == Brightness.dark;
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(escala)),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const Shell(),
        ),
      ),
    );
  }
}

/// Plataforma multitienda: arriba el nombre de la tienda (con un menú para cambiar de una a otra)
/// y debajo las tres tiendas como páginas.
/// No se desliza con el dedo: solo se cambia con el menú del título.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final _paginas = PageController();
  // Una venta en curso por tienda: al cambiar de tienda no se pierde lo que ya se añadió.
  final _carritos = {for (final t in Tienda.values) t: Carrito()};
  int _t = 0;

  @override
  void dispose() {
    _paginas.dispose();
    for (final c in _carritos.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _ir(int k) {
    // Salto directo: sin deslizar, así no se construyen las tiendas intermedias.
    _paginas.jumpToPage(k);
  }

  @override
  Widget build(BuildContext context) {
    // Depender del tema hace que esta pantalla (y todas las de abajo) se vuelvan a construir
    // cuando cambia entre claro y oscuro. Las pantallas no son `const` por la misma razón.
    Theme.of(context);
    final tienda = Tienda.values[_t];
    return Scaffold(
      backgroundColor: C.surface,
      body: SafeArea(
        top: false, // la cabecera ya respeta la zona superior
        child: Column(children: [
          Cabecera(
            titulo: tienda.nombre,
            icono: tienda.icono,
            campana: true,
            onAjustes: () => abrirAjustes(context, tienda.id),
            onEstadisticas: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => EstadisticasPage(tienda: tienda)),
            ),
            opciones: [for (final t in Tienda.values) t.nombre],
            onElegir: _ir,
          ),
          Expanded(
            child: PageView(
              controller: _paginas,
              physics: const NeverScrollableScrollPhysics(), // solo se cambia con el menú de arriba
              onPageChanged: (i) => setState(() => _t = i),
              children: [
                // Solo la tienda que se está viendo se recarga cuando cambian los datos.
                for (var k = 0; k < Tienda.values.length; k++)
                  TiendaPage(
                    tienda: Tienda.values[k],
                    carrito: _carritos[Tienda.values[k]]!,
                    activa: k == _t,
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
