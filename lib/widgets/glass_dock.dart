import 'package:flutter/material.dart';
import '../estilos.dart';

class _Icono extends StatefulWidget {
  final GlassDockItem item;
  final bool activo;
  final VoidCallback onTap;
  const _Icono({required this.item, required this.activo, required this.onTap});
  @override
  State<_Icono> createState() => _IconoState();
}

class _IconoState extends State<_Icono> {
  bool _presionado = false;

  @override
  Widget build(BuildContext context) {
    final activo = widget.activo;
    final escala = _presionado ? 0.95 : (activo ? 1.1 : 1.0);
    return Semantics(
      button: true,
      selected: activo,
      label: widget.item.titulo,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _presionado = true),
        onTapUp: (_) => setState(() => _presionado = false),
        onTapCancel: () => setState(() => _presionado = false),
        child: Center(
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutBack,
            offset: Offset(0, activo ? -3 / 24 : 0), // -3 px sobre un icono de 24
            child: AnimatedScale(
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutBack,
              scale: escala,
              child: TweenAnimationBuilder<Color?>(
                duration: const Duration(milliseconds: 200),
                tween: ColorTween(end: activo ? C.secondary : C.onSurfaceVar),
                builder: (_, color, __) => Icon(widget.item.icono, size: 24, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GlassDockItem {
  final IconData icono;
  final String titulo; // solo para accesibilidad; no se muestra
  const GlassDockItem(this.icono, this.titulo);
}

/// Barra inferior de vidrio a todo el ancho (adaptada de Vengeance UI "Glass Dock"), solo iconos.
/// Animación del original: el activo sube ~3 px y crece 10 % con rebote suave; al presionar
/// se encoge a 0.95. Sin texto.
class GlassDock extends StatelessWidget {
  final List<GlassDockItem> items;
  final int actual;
  final ValueChanged<int> onTap;
  const GlassDock({super.key, required this.items, required this.actual, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final osc = C.oscuro;
    const radio = BorderRadius.vertical(top: Radius.circular(24));
    // Sin BackdropFilter (desenfoque): es caro en equipos con poca GPU. Fondo casi opaco + repaint boundary.
    return RepaintBoundary(
      child: Container(
        decoration: const BoxDecoration(
          borderRadius: radio,
          boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, -4))],
        ),
        child: ClipRRect(
          borderRadius: radio,
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: osc ? const Color(0xF2000000) : const Color(0xF2FFFFFF),
              borderRadius: radio,
              border: Border.all(color: osc ? const Color(0x1AFFFFFF) : const Color(0x14000000)),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: 64,
                child: Row(children: [
                  for (var k = 0; k < items.length; k++)
                    Expanded(
                      child: _Icono(
                        item: items[k],
                        activo: k == actual,
                        onTap: () => onTap(k),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
