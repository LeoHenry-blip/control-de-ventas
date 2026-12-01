import 'dart:async';
import 'package:flutter/material.dart';
import 'estilos.dart';

/// Avisos de "acción realizada" (venta registrada, producto guardado, errores...).
/// Salen como una burbuja arriba de la pantalla, por encima de todo (incluidas las hojas y
/// los diálogos), y se esconden solos.
class Toast {
  static OverlayEntry? _entrada;
  static Timer? _timer;

  static void mostrar(BuildContext context, String texto, {bool error = false, Duration? duracion}) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _quitar(); // un aviso nuevo reemplaza al anterior
    final llave = GlobalKey<_BurbujaState>();
    final entrada = OverlayEntry(builder: (_) => _Burbuja(key: llave, texto: texto, error: error));
    _entrada = entrada;
    overlay.insert(entrada);
    _timer = Timer(duracion ?? Duration(milliseconds: error ? 4000 : 2500), () async {
      await llave.currentState?.ocultar();
      if (identical(_entrada, entrada)) _quitar();
    });
  }

  static void _quitar() {
    _timer?.cancel();
    _timer = null;
    _entrada?.remove();
    _entrada = null;
  }
}

class _Burbuja extends StatefulWidget {
  final String texto;
  final bool error;
  const _Burbuja({super.key, required this.texto, required this.error});
  @override
  State<_Burbuja> createState() => _BurbujaState();
}

class _BurbujaState extends State<_Burbuja> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 220))..forward();
  late final Animation<double> _curva =
      CurvedAnimation(parent: _c, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);

  Future<void> ocultar() async {
    if (!mounted) return;
    try {
      await _c.reverse().orCancel;
    } on TickerCanceled {
      // la burbuja ya se cerró
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final arriba = MediaQuery.of(context).padding.top + 8;
    return Positioned(
      top: arriba,
      left: 16,
      right: 16,
      child: IgnorePointer(
        child: FadeTransition(
          opacity: _curva,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, -.6), end: Offset.zero).animate(_curva),
            child: Align(
              alignment: Alignment.topCenter,
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 480),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: widget.error ? C.error : C.primaryContainer,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 14, offset: Offset(0, 4))],
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(widget.error ? Icons.error_outline : Icons.check_circle_outline,
                        size: 20, color: Colors.white),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(widget.texto,
                          style: hanken(14, w: FontWeight.w500, color: Colors.white, height: 1.25)),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
