import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'avisos.dart';
import 'db.dart';

/// Paleta (claro / oscuro). Los colores dependen de [oscuro], que se actualiza al construir la app
/// según el tema activo; por eso ya no son constantes y no se pueden usar dentro de `const`.
class C {
  static bool oscuro = false;

  static const surfaceOscuro = Color(0xFF0F1419);
  static const surfaceClaro = Color(0xFFF8F9FF);

  static Color get surface => oscuro ? surfaceOscuro : surfaceClaro;
  static Color get lowest => oscuro ? const Color(0xFF1A2129) : const Color(0xFFFFFFFF);
  static Color get container => oscuro ? const Color(0xFF28323D) : const Color(0xFFE5EEFF);
  static Color get containerLow => oscuro ? const Color(0xFF212A33) : const Color(0xFFEFF4FF);
  static Color get primary => oscuro ? const Color(0xFF2B3A55) : const Color(0xFF091426);
  static Color get primaryContainer => oscuro ? const Color(0xFF2B3A55) : const Color(0xFF1E293B);
  static Color get secondary => oscuro ? const Color(0xFF7B73F2) : const Color(0xFF4E45D5);
  static Color get onSurface => oscuro ? const Color(0xFFE3E8F0) : const Color(0xFF0B1C30);
  static Color get onSurfaceVar => oscuro ? const Color(0xFFB0B7C3) : const Color(0xFF45474C);
  static Color get outline => oscuro ? const Color(0xFF8A919E) : const Color(0xFF75777D);
  static Color get error => oscuro ? const Color(0xFFE5534B) : const Color(0xFFBA1A1A);
  static Color get errorContainer => oscuro ? const Color(0xFF5C1F1F) : const Color(0xFFFFDAD6);
}

/// Modo de tema elegido (claro, oscuro o según el sistema). Se guarda en la base de datos.
class Tema {
  static const _clave = 'tema';
  static final modo = ValueNotifier<ThemeMode>(ThemeMode.light);

  /// Escala del tamaño de letra (1.0 = normal). Sirve para los celulares donde el texto se ve
  /// chico o grande por la configuración propia de cada equipo; es independiente por dispositivo
  /// (no se sincroniza entre celulares).
  static const _claveEscala = 'escala_texto';
  static final escala = ValueNotifier<double>(1.0);

  static Future<void> cargarEscala() async {
    try {
      final v = double.tryParse(await Db.getConfig(_claveEscala) ?? '');
      if (v != null && v >= 0.8 && v <= 1.5) escala.value = v;
    } catch (_) {}
  }

  static Future<void> cambiarEscala(double e) async {
    escala.value = e;
    try {
      await Db.setConfig(_claveEscala, '$e');
    } catch (_) {}
  }

  static Future<void> cargar() async {
    try {
      final v = (await Db.avisosGuardados(_clave))[_clave];
      modo.value = switch (v) {
        'oscuro' => ThemeMode.dark,
        'sistema' => ThemeMode.system,
        _ => ThemeMode.light,
      };
    } catch (_) {}
  }

  static Future<void> cambiar(ThemeMode m) async {
    modo.value = m;
    try {
      await Db.guardarAviso(
          _clave, m == ThemeMode.dark ? 'oscuro' : (m == ThemeMode.system ? 'sistema' : 'claro'));
    } catch (_) {}
  }

  static ThemeData datos(Brightness b) {
    final osc = b == Brightness.dark;
    final fondo = osc ? C.surfaceOscuro : C.surfaceClaro;
    return ThemeData(
      useMaterial3: true,
      brightness: b,
      scaffoldBackgroundColor: fondo,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF4E45D5),
        brightness: b,
        surface: fondo,
      ),
    );
  }
}

// Los estilos base (tamaño + peso) se crean una sola vez y se reutilizan: antes cada Text llamaba a
// GoogleFonts en cada reconstrucción. El color depende del tema, así que se aplica con copyWith.
// Las fuentes se leen de la carpeta `google_fonts/` del proyecto (declarada en pubspec.yaml); si falta
// algún archivo, google_fonts lo descarga de internet como antes.
final _estilosHanken = <(double, FontWeight), TextStyle>{};
final _estilosMono = <(double, FontWeight), TextStyle>{};

TextStyle hanken(double size,
    {FontWeight w = FontWeight.w400, Color? color, double? height, double? spacing}) {
  final base = _estilosHanken[(size, w)] ??= GoogleFonts.hankenGrotesk(fontSize: size, fontWeight: w);
  return base.copyWith(color: color ?? C.onSurface, height: height, letterSpacing: spacing);
}

TextStyle mono(double size, {FontWeight w = FontWeight.w600, Color? color}) {
  final base = _estilosMono[(size, w)] ??= GoogleFonts.jetBrainsMono(fontSize: size, fontWeight: w);
  return base.copyWith(color: color ?? C.onSurface);
}

String bs(num? v) => 'Bs ${(v ?? 0).toStringAsFixed(2)}';

/// Fecha corta en español, por ejemplo "sáb 10 oct" (sin depender de intl).
String fechaCorta(DateTime d) {
  const dias = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
  const meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
  return '${dias[d.weekday - 1]} ${d.day} ${meses[d.month - 1]}';
}

const sombraSm = [BoxShadow(color: Color(0x0D000000), blurRadius: 3, offset: Offset(0, 1))];

/// Igual que `showModalBottomSheet`, pero el panel baja desde arriba de la pantalla en vez de
/// subir desde abajo (para menús, como el de Ajustes). [builder] recibe el `context` del panel;
/// ciérralo con `Navigator.pop(ctx, valor)`, igual que un bottom sheet.
Future<T?> mostrarMenuSuperior<T>(BuildContext context, WidgetBuilder builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierLabel: 'Cerrar',
    barrierDismissible: true,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, _, __) => Align(
      alignment: Alignment.topCenter,
      child: Material(
        color: C.lowest,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
        child: SafeArea(bottom: false, child: builder(ctx)),
      ),
    ),
    transitionBuilder: (ctx, animacion, _, child) => SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, -1), end: Offset.zero)
          .animate(CurvedAnimation(parent: animacion, curve: Curves.easeOut)),
      child: child,
    ),
  );
}

/// Barra superior (icono + título), igual que el header del diseño.
class Cabecera extends StatelessWidget {
  final String titulo;
  final IconData icono;
  final bool campana;
  /// Si se da, tocar el título (con las dos flechas) abre un menú para cambiar de apartado.
  final List<String>? opciones;
  final ValueChanged<int>? onElegir;
  /// Si se da, muestra un engranaje junto a la campana.
  final VoidCallback? onAjustes;
  /// Si se da, muestra un icono de estadísticas junto al engranaje.
  final VoidCallback? onEstadisticas;
  const Cabecera({
    super.key,
    required this.titulo,
    required this.icono,
    this.campana = false,
    this.opciones,
    this.onElegir,
    this.onAjustes,
    this.onEstadisticas,
  });

  Widget _titulo() {
    final fila = Row(mainAxisSize: MainAxisSize.min, children: [
      Text(titulo, style: hanken(16, w: FontWeight.w600, spacing: -0.2)),
      const SizedBox(width: 4),
      Icon(Icons.unfold_more, size: 16, color: C.outline),
    ]);
    if (opciones == null) return fila;
    return PopupMenuButton<int>(
      tooltip: 'Cambiar apartado',
      color: C.lowest,
      offset: const Offset(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: onElegir,
      itemBuilder: (_) => [
        for (var i = 0; i < opciones!.length; i++)
          PopupMenuItem(
            value: i,
            child: Text(opciones![i],
                style: hanken(14,
                    w: opciones![i] == titulo ? FontWeight.w600 : FontWeight.w400,
                    color: opciones![i] == titulo ? C.secondary : C.onSurface)),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16.2, vertical: 9),
        decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icono, size: 19.8, color: Colors.white),
          const SizedBox(width: 9),
          Text(titulo, style: hanken(15.3, w: FontWeight.w700, color: Colors.white)),
          const SizedBox(width: 7.2),
          const Icon(Icons.unfold_more, size: 18, color: Colors.white70),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: C.surface,
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 1))],
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              if (opciones == null) ...[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: C.container, borderRadius: BorderRadius.circular(8)),
                  child: Icon(icono, color: C.secondary, size: 22),
                ),
                const SizedBox(width: 8),
              ],
              _titulo(),
              const Spacer(),
              if (onEstadisticas != null)
                IconButton(
                  tooltip: 'Estadísticas',
                  onPressed: onEstadisticas,
                  icon: Icon(Icons.insights_outlined, size: 24, color: C.onSurfaceVar),
                ),
              if (onAjustes != null)
                IconButton(
                  tooltip: 'Ajustes',
                  onPressed: onAjustes,
                  icon: Icon(Icons.settings_outlined, size: 24, color: C.onSurfaceVar),
                ),
              if (campana)
                ValueListenableBuilder<List<Aviso>>(
                  valueListenable: Avisos.lista,
                  builder: (context, avisos, _) => InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Avisos.mostrarPanel(context),
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Stack(alignment: Alignment.center, children: [
                        Icon(Icons.notifications_outlined, size: 24, color: C.onSurfaceVar),
                        if (avisos.isNotEmpty)
                          Positioned(
                            top: 4,
                            right: 3,
                            child: Container(
                              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: C.error,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: C.surface, width: 1.5),
                              ),
                              child: Text('${avisos.length}',
                                  style: hanken(10, w: FontWeight.w700, color: Colors.white)),
                            ),
                          ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
