import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../db.dart';
import '../estilos.dart';
import '../toast.dart';
import '../fotos.dart';
import '../tiendas.dart';
import '../listado_pdf.dart';
import '../sync.dart';
import 'fotos_page.dart';

/// Menú del engranaje: editar artículos (cantidad y foto), apariencia y borrar registros.
/// [tienda] es la tienda que se está viendo: "Editar artículos" muestra solo sus productos.
Future<void> abrirAjustes(BuildContext context, [String? tienda]) async {
  final hayQr = await QrCobro.archivo() != null;
  if (!context.mounted) return;
  final r = await mostrarMenuSuperior<String>(
    context,
    (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Ajustes', style: hanken(18, w: FontWeight.w600)),
          ),
        ),
        ListTile(
          leading: Icon(Icons.edit_outlined, color: C.secondary),
          title: const Text('Editar artículos'),
          subtitle: const Text('Cantidad y foto de cada producto'),
          onTap: () => Navigator.pop(ctx, 'editar'),
        ),
        ListTile(
          leading: Icon(Icons.label_outline, color: C.secondary),
          title: const Text('Categorías'),
          subtitle: const Text('Añadir categorías de productos de esta tienda'),
          onTap: () => Navigator.pop(ctx, 'categorias'),
        ),
        ListTile(
          leading: Icon(Icons.picture_as_pdf_outlined, color: C.secondary),
          title: const Text('Generar PDF'),
          subtitle: const Text('Listado de productos por categoría y combos'),
          onTap: () => Navigator.pop(ctx, 'pdf'),
        ),
        ListTile(
          leading: Icon(Icons.brightness_6_outlined, color: C.secondary),
          title: const Text('Apariencia'),
          subtitle: Text(_nombreModo(Tema.modo.value)),
          onTap: () => Navigator.pop(ctx, 'tema'),
        ),
        ListTile(
          leading: Icon(Icons.text_fields, color: C.secondary),
          title: const Text('Tamaño de letra'),
          subtitle: Text(_nombreEscala(Tema.escala.value)),
          onTap: () => Navigator.pop(ctx, 'letra'),
        ),
        ListTile(
          leading: Icon(Icons.cloud_sync_outlined, color: C.secondary),
          title: const Text('Sincronización'),
          subtitle: const Text('Compartir inventario entre dispositivos'),
          onTap: () => Navigator.pop(ctx, 'sync'),
        ),
        ListTile(
          leading: Icon(Icons.qr_code_2, color: C.secondary),
          title: const Text('QR de cobro'),
          subtitle: Text(hayQr ? 'Ver, cambiar o quitar tu QR' : 'Sube la imagen de tu QR para cobrar'),
          onTap: () => Navigator.pop(ctx, 'qr'),
        ),
        ListTile(
          leading: Icon(Icons.delete_forever_outlined, color: C.error),
          title: Text('Borrar registros', style: hanken(16, color: C.error)),
          subtitle: const Text('Ventas, movimientos y reinversiones. Los productos y vendedores se conservan'),
          onTap: () => Navigator.pop(ctx, 'borrar'),
        ),
        ListTile(
          leading: Icon(Icons.logout, color: C.onSurfaceVar),
          title: const Text('Cerrar sesión'),
          subtitle: Text(FirebaseAuth.instance.currentUser?.email ?? ''),
          onTap: () => Navigator.pop(ctx, 'salir'),
        ),
        const SizedBox(height: 8),
      ]),
  );
  if (!context.mounted) return;
  if (r == 'editar') {
    abrirEditorArticulos(context, tienda);
  } else if (r == 'categorias') {
    await _categorias(context, tienda ?? 'licoreria');
  } else if (r == 'pdf') {
    try {
      await ListadoPdf.compartir(tienda ?? 'licoreria');
    } catch (e) {
      if (context.mounted) Toast.mostrar(context, 'No se pudo generar el PDF: $e', error: true);
    }
  } else if (r == 'tema') {
    await _elegirTema(context);
  } else if (r == 'letra') {
    await _elegirEscala(context);
  } else if (r == 'sync') {
    await _sincronizacion(context);
  } else if (r == 'qr') {
    await _qrCobro(context);
  } else if (r == 'borrar') {
    await _borrarRegistros(context);
  } else if (r == 'salir') {
    await _cerrarSesion(context);
  }
}

/// Añadir categorías (Lata, Caja, Vidrio...). Se asignan al editar un artículo.
/// Las categorías son de cada tienda: aquí se añaden las de la [tienda] que se está viendo.
Future<void> _categorias(BuildContext context, String tienda) async {
  final nombreTienda = Tienda.values.firstWhere((t) => t.id == tienda, orElse: () => Tienda.licoreria).nombre;
  var lista = <Map<String, Object?>>[];
  try {
    lista = await Db.categorias(tienda);
  } catch (e) {
    if (context.mounted) {
      Toast.mostrar(context, 'No se pudieron cargar las categorías: $e',
          error: true, duracion: const Duration(seconds: 6));
    }
    return;
  }
  if (!context.mounted) return;
  final nueva = TextEditingController();
  String? error;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.lowest,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      Future<void> anadir() async {
        try {
          await Db.agregarCategoria(nueva.text, tienda);
          nueva.clear();
          lista = await Db.categorias(tienda);
          error = null;
        } catch (e) {
          error = e.toString().replaceFirst('Exception: ', '');
        }
        if (ctx.mounted) setS(() {});
      }

      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .8),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 8, 4),
                child: Row(children: [
                  Expanded(child: Text('Categorías · $nombreTienda', style: hanken(18, w: FontWeight.w600))),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                ]),
              ),
              Flexible(
                child: lista.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text('Todavía no hay categorías. Añade la primera abajo.',
                            style: hanken(13, color: C.onSurfaceVar)),
                      )
                    : ListView(shrinkWrap: true, children: [
                        for (final c in lista)
                          ListTile(
                            leading: Icon(Icons.label_outline, color: C.secondary),
                            title: Text(c['nombre'] as String),
                          ),
                      ]),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: Text(error!, style: hanken(13, color: C.error)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: nueva,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) {
                        if (error != null) setS(() => error = null);
                      },
                      onSubmitted: (_) => anadir(),
                      decoration: const InputDecoration(labelText: 'Nueva categoría', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 56,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: C.secondary,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: anadir,
                      child: const Icon(Icons.add, color: Colors.white),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      );
    }),
  );
  nueva.dispose();
}

/// Estado de la sincronización entre dispositivos + botón para sincronizar ahora.
Future<void> _sincronizacion(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: C.lowest,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Sincronización', style: hanken(18, w: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(
                'Los cambios en el inventario (stock, precios, productos, categorías) se comparten '
                'en tiempo real entre los dispositivos conectados a la misma base de datos. '
                'Sin internet se guarda en el equipo y se sube al volver la conexión.',
                style: hanken(13, color: C.onSurfaceVar)),
            const SizedBox(height: 14),
            ValueListenableBuilder<SyncEstado>(
              valueListenable: Sync.estado,
              builder: (_, e, __) => ValueListenableBuilder<DateTime?>(
                valueListenable: Sync.ultima,
                builder: (_, u, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(_iconoSync(e), size: 20, color: _colorSync(e)),
                    const SizedBox(width: 8),
                    Text(_textoSync(e), style: hanken(14, w: FontWeight.w600)),
                  ]),
                  if (u != null) ...[
                    const SizedBox(height: 4),
                    Text('Última sincronización: ${_fmtSync(u)}', style: hanken(12, color: C.onSurfaceVar)),
                  ],
                  ValueListenableBuilder<String?>(
                    valueListenable: Sync.ultimoError,
                    builder: (_, err, __) => err == null
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text('Detalle: $err', style: hanken(12, color: C.error)),
                          ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: C.primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: () async {
                  await Sync.sincronizarAhora();
                  setS(() {});
                },
                icon: const Icon(Icons.sync, color: Colors.white),
                label: Text('Sincronizar ahora', style: hanken(15, w: FontWeight.w600, color: Colors.white)),
              ),
            ),
          ]),
        ),
      );
    }),
  );
}

String _fmtSync(DateTime d) {
  String p(int n) => n.toString().padLeft(2, '0');
  return '${p(d.day)}/${p(d.month)}/${d.year} ${p(d.hour)}:${p(d.minute)}';
}

IconData _iconoSync(SyncEstado e) => switch (e) {
      SyncEstado.alDia => Icons.cloud_done_outlined,
      SyncEstado.sincronizando => Icons.cloud_sync_outlined,
      SyncEstado.sinConexion => Icons.cloud_off_outlined,
      SyncEstado.error => Icons.error_outline,
      SyncEstado.sinConfigurar => Icons.cloud_off_outlined,
    };

Color _colorSync(SyncEstado e) => switch (e) {
      SyncEstado.alDia => const Color(0xFF2E9E5B),
      SyncEstado.sincronizando => C.secondary,
      SyncEstado.sinConexion => const Color(0xFFB26A00),
      SyncEstado.error => C.error,
      SyncEstado.sinConfigurar => C.outline,
    };

String _textoSync(SyncEstado e) => switch (e) {
      SyncEstado.alDia => 'Sincronizado',
      SyncEstado.sincronizando => 'Sincronizando…',
      SyncEstado.sinConexion => 'Sin conexión; se reintentará',
      SyncEstado.error => 'No se pudo sincronizar',
      SyncEstado.sinConfigurar => 'No disponible (sin Firebase)',
    };

String _nombreModo(ThemeMode m) => switch (m) {
      ThemeMode.light => 'Claro',
      ThemeMode.dark => 'Oscuro',
      ThemeMode.system => 'Automático (según el celular)',
    };

/// Las opciones de escala que se ofrecen (valor, nombre).
const _escalas = [
  (0.85, 'Pequeño'),
  (1.0, 'Normal'),
  (1.15, 'Grande'),
  (1.3, 'Muy grande'),
];

String _nombreEscala(double e) {
  for (final (v, n) in _escalas) {
    if ((v - e).abs() < 0.01) return n;
  }
  return 'Normal';
}

/// Elegir el tamaño de letra de la app en este celular (no se sincroniza entre equipos).
Future<void> _elegirEscala(BuildContext context) async {
  final actual = Tema.escala.value;
  final e = await showModalBottomSheet<double>(
    context: context,
    backgroundColor: C.lowest,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Tamaño de letra', style: hanken(18, w: FontWeight.w600)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Text('Ajusta el tamaño del texto de toda la app en este celular, '
              'sin depender de la configuración del teléfono.', style: hanken(13, color: C.onSurfaceVar)),
        ),
        for (final (valor, nombre) in _escalas)
          ListTile(
            leading: Icon(Icons.text_fields, color: C.secondary, size: 16 + valor * 8),
            title: Text(nombre, style: hanken(14 * valor)),
            trailing: (actual - valor).abs() < 0.01 ? Icon(Icons.check, color: C.secondary) : null,
            onTap: () => Navigator.pop(ctx, valor),
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (e != null) await Tema.cambiarEscala(e);
}

/// Elegir entre modo claro, oscuro o automático. Se guarda y se aplica al instante.
Future<void> _elegirTema(BuildContext context) async {
  final actual = Tema.modo.value;
  final m = await showModalBottomSheet<ThemeMode>(
    context: context,
    backgroundColor: C.lowest,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Apariencia', style: hanken(18, w: FontWeight.w600)),
          ),
        ),
        for (final (modo, icono) in [
          (ThemeMode.light, Icons.light_mode_outlined),
          (ThemeMode.dark, Icons.dark_mode_outlined),
          (ThemeMode.system, Icons.phone_android_outlined),
        ])
          ListTile(
            leading: Icon(icono, color: C.secondary),
            title: Text(_nombreModo(modo)),
            trailing: actual == modo ? Icon(Icons.check, color: C.secondary) : null,
            onTap: () => Navigator.pop(ctx, modo),
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (m != null) await Tema.cambiar(m);
}

/// Subir, cambiar o quitar el QR que se usa para cobrar. Muestra el QR actual si ya hay uno.
Future<void> _qrCobro(BuildContext context) async {
  File? qr = await QrCobro.archivo();
  if (!context.mounted) return;
  String? error;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.lowest,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final q = qr;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('QR de cobro', style: hanken(18, w: FontWeight.w600)),
            const SizedBox(height: 12),
            Container(
              height: 260,
              decoration: BoxDecoration(color: C.containerLow, borderRadius: BorderRadius.circular(12)),
              alignment: Alignment.center,
              child: q == null
                  ? Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.qr_code_2, size: 48, color: C.outline),
                      const SizedBox(height: 8),
                      Text('Aún no subiste un QR', style: hanken(13, color: C.onSurfaceVar)),
                    ])
                  : Padding(
                      padding: const EdgeInsets.all(8),
                      child: Image.file(
                        q,
                        key: ValueKey(q.path),
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Icon(Icons.broken_image_outlined, size: 48, color: C.outline),
                      ),
                    ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(error!, style: hanken(13, color: C.error)),
              ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: C.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () async {
                  try {
                    if (await QrCobro.subir()) qr = await QrCobro.archivo();
                    error = null;
                  } catch (e) {
                    error = 'No se pudo subir el QR: $e';
                  }
                  if (ctx.mounted) setS(() {});
                },
                icon: const Icon(Icons.upload_outlined, color: Colors.white),
                label: Text(q == null ? 'Subir QR' : 'Cambiar QR',
                    style: hanken(15, w: FontWeight.w600, color: Colors.white)),
              ),
            ),
            if (q != null)
              TextButton.icon(
                onPressed: () async {
                  try {
                    await QrCobro.quitar();
                    qr = null;
                    error = null;
                  } catch (e) {
                    error = 'No se pudo quitar el QR: $e';
                  }
                  if (ctx.mounted) setS(() {});
                },
                icon: Icon(Icons.delete_outline, color: C.error),
                label: Text('Quitar QR', style: hanken(14, color: C.error)),
              ),
          ]),
        ),
      );
    }),
  );
}

Future<void> _borrarRegistros(BuildContext context) async {
  final confirmar = TextEditingController();
  var ventas = true, movimientos = true, reinversiones = true;

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        final hayAlgo = ventas || movimientos || reinversiones;
        return AlertDialog(
          backgroundColor: C.lowest,
          icon: Icon(Icons.warning_amber_rounded, color: C.error, size: 36),
          title: Text('Borrar registros', style: hanken(18, w: FontWeight.w600)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Elige qué registros borrar. Esta acción no se puede deshacer.', style: hanken(14)),
              const SizedBox(height: 4),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Registros de ventas'),
                value: ventas,
                onChanged: (v) => setD(() {
                  ventas = v ?? false;
                  if (ventas) movimientos = true; // si se borran las ventas, los retiros ya no tienen con qué cuadrar
                }),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Registros de movimientos'),
                subtitle: const Text('Ganancias recogidas'),
                value: movimientos,
                onChanged: (v) => setD(() {
                  movimientos = v ?? false;
                  if (!movimientos) ventas = false; // borrar ventas sin los retiros deja la ganancia neta en negativo
                }),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Registros de reinversiones'),
                subtitle: const Text('Con su detalle de productos'),
                value: reinversiones,
                onChanged: (v) => setD(() => reinversiones = v ?? false),
              ),
              const SizedBox(height: 6),
              Text('Los productos, el stock y los vendedores no se tocan.',
                  style: hanken(13, color: C.onSurfaceVar)),
              const SizedBox(height: 14),
              TextField(
                controller: confirmar,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => setD(() {}),
                decoration: const InputDecoration(
                  labelText: 'Escribe BORRAR para confirmar',
                  border: OutlineInputBorder(),
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: C.error),
              onPressed: hayAlgo && confirmar.text.trim().toUpperCase() == 'BORRAR'
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('Borrar'),
            ),
          ],
        );
      },
    ),
  );
  // No se hace dispose() del controlador aquí: el diálogo sigue en pantalla durante su animación de
  // cierre y su TextField aún lo usa; destruirlo antes provocaba errores y que la app se colgara.
  if (ok != true || !context.mounted) return;

  try {
    await Db.borrarRegistros(ventas: ventas, reinversiones: reinversiones, movimientos: movimientos);
    if (context.mounted) Toast.mostrar(context, 'Registros borrados');
  } catch (e) {
    if (context.mounted) Toast.mostrar(context, 'No se pudo borrar: $e', error: true);
  }
}

/// Cierra la sesión: la app vuelve sola a la pantalla de login (lo decide `Puerta` en app.dart).
Future<void> _cerrarSesion(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: C.lowest,
      title: Text('Cerrar sesión', style: hanken(18, w: FontWeight.w600)),
      content: const Text('Tendrás que volver a iniciar sesión con tu correo y contraseña.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: C.error),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Cerrar sesión'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await FirebaseAuth.instance.signOut();
  } catch (e) {
    if (context.mounted) Toast.mostrar(context, 'No se pudo cerrar sesión: $e', error: true);
  }
}
