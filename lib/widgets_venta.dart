import 'package:flutter/material.dart';
import 'estilos.dart';

/// Contador en forma de píldora: [ − ]  n  [ + ]. Tocar el número permite escribirlo
/// y mantener pulsado − / + salta de 5 en 5 (si se dan esos callbacks).
class PildoraCantidad extends StatelessWidget {
  final int valor;
  final VoidCallback? onMenos;
  final VoidCallback? onMas;
  final VoidCallback? onMenosLargo;
  final VoidCallback? onMasLargo;
  final VoidCallback? onTapValor;
  const PildoraCantidad({
    super.key,
    required this.valor,
    this.onMenos,
    this.onMas,
    this.onMenosLargo,
    this.onMasLargo,
    this.onTapValor,
  });

  Widget _boton(IconData icono, VoidCallback? tap, VoidCallback? largo, {required bool principal}) {
    final activo = tap != null;
    final fondo = principal && activo ? C.primary : C.lowest;
    final color = principal && activo ? Colors.white : (activo ? C.onSurface : C.outline);
    return Material(
      color: fondo,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: tap,
        onLongPress: largo,
        child: SizedBox(width: 36, height: 36, child: Icon(icono, size: 18, color: color)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _boton(Icons.remove, onMenos, onMenosLargo, principal: false),
        GestureDetector(
          onTap: onTapValor,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 38,
            height: 36,
            child: Center(
              child: Text('$valor',
                  style: hanken(15, w: FontWeight.w700, color: valor > 0 ? C.secondary : C.onSurface)),
            ),
          ),
        ),
        _boton(Icons.add, onMas, onMasLargo, principal: true),
      ]),
    );
  }
}

/// Botón grande de cierre de venta: icono y texto a la izquierda, monto a la derecha.
class BotonCobro extends StatelessWidget {
  final IconData icono;
  final String texto;
  final String monto;
  final VoidCallback? onPressed;
  final bool cargando;
  const BotonCobro({
    super.key,
    required this.icono,
    required this.texto,
    required this.monto,
    required this.onPressed,
    this.cargando = false,
  });

  @override
  Widget build(BuildContext context) {
    final activo = onPressed != null && !cargando;
    return Opacity(
      opacity: onPressed == null ? .5 : 1,
      child: Material(
        color: C.primary,
        borderRadius: BorderRadius.circular(16),
        elevation: 3,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: activo ? onPressed : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Row(children: [
              Icon(icono, size: 22, color: Colors.white70),
              const SizedBox(width: 10),
              Expanded(
                child: Text(texto,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: hanken(16, w: FontWeight.w600, color: Colors.white)),
              ),
              if (cargando)
                const SizedBox(
                    width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              else
                Text(monto, style: mono(16, w: FontWeight.w700, color: Colors.white)),
            ]),
          ),
        ),
      ),
    );
  }
}
