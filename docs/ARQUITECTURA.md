# Arquitectura

## Visión general

```
┌────────────┐   escribe    ┌──────────────┐  sync.dart   ┌───────────────────┐
│ Pantallas  │ ───────────► │ SQLite local │ ◄──────────► │ Cloud Firestore   │
│ (lib/      │ ◄─────────── │ (db.dart)    │  tiempo real │ licoreria_sync/   │
│ pantallas) │  Db.version  └──────────────┘              │ default/...       │
└────────────┘                                            └───────────────────┘
```

- **La base local es la fuente de verdad.** La app funciona completamente sin internet.
- Las pantallas escuchan `Db.version` (un `ValueNotifier`) y se recargan cuando cambian los datos. El mixin `RecargaVisible` (`recarga.dart`) recarga solo la sección visible para ahorrar trabajo.

## Arranque (`main.dart`)

1. Limita la caché de imágenes (equipos con poca RAM) y desactiva la descarga de fuentes en ejecución.
2. Carga fotos, tema y escala de letra, y pinta la app.
3. Después de pintar, y sin bloquear la primera pantalla: inicia Firebase (usuario anónimo), la sincronización y los avisos. Si falla (p. ej. sin internet la primera vez) la app sigue con la base local.

## Base de datos (`db.dart`)

- Archivo `inventario.db`. La primera vez se crea con `assets/seed.sql`; en cada apertura `_migrar` crea lo que falte y agrega columnas, de modo que sirve tanto para bases nuevas como antiguas.
- **Multitienda**: `productos`, `ventas` y `reinversiones` llevan la columna `tienda` (`licoreria`, `libreria`, `pension`).
- Tablas principales: `productos`, `categorias` (por tienda), `ventas`, `reinversiones`, `reinversiones_detalle`, `ganancias_recogidas`, `pension_ventas`, `pension_compras`, `config` (clave/valor), `avisos_enviados`, `sync_tombstones`.
- Cada fila sincronizable tiene un `sync_id` (UUID v4) y `updated_at` (ms), porque los ids autoincrementales no coinciden entre dispositivos.

## Sincronización (`sync.dart`)

- Raíz en Firestore: `licoreria_sync/default/<tabla>`.
- Sincroniza `productos`, `categorias`, `ventas`, `reinversiones`, `reinversiones_detalle`, `pension_ventas`, `pension_compras`, `ganancias_recogidas` y las fotos.
- **Resolución de conflictos**: gana el cambio más reciente (*last-write-wins*) comparando `updated_at`. Al subir, un documento solo se escribe si el remoto no es igual o más nuevo.
- **Borrados**: se propagan con *lápidas* (`sync_tombstones` y colección `tombstones`) para que una fila borrada no reaparezca.
- **Referencias entre tablas**: se resuelven por `sync_id` al bajar un cambio (por ejemplo `ventas.id_producto` ← `producto_sync_id`).
- **Fotos**: se guardan en base64 (máx. ~700 KB) en la colección `imagenes`, con el nombre del archivo como id.
- **Primera conexión**: `_reconciliar` empareja productos locales y remotos por tienda + nombre para no duplicar los del seed.
- Estado visible en Ajustes mediante `Sync.estado` y `Sync.ultima`. Sin conexión reintenta cada 30 s.

## Avisos (`avisos.dart`)

Revisa inventario y ventas: **stock bajo** (1 a 3 unidades; 0 = agotado) y **más de 5 días sin ventas**. Llena la campana y envía notificaciones locales.

## Temporadas (`temporadas.dart`)

Calendario offline de fechas festivas de Bolivia (las móviles —Carnaval, Semana Santa, Gran Poder— se derivan de la Pascua) con consejos de compra por tienda y tendencia referencial de precios de insumos.

## Pantallas (`lib/pantallas`)

| Archivo | Sección |
|---|---|
| `tienda_page.dart` | Contenedor por tienda |
| `productos_page.dart` / `nuevo_producto_page.dart` | Inventario y alta de productos |
| `venta_page.dart` | Ventas |
| `reponer_page.dart` / `editar_reinversion.dart` | Reinversión |
| `conteo_page.dart` | Conteo de inventario |
| `estadisticas_page.dart` | Estadísticas y ganancias |
| `fotos_page.dart` | Fotos de productos |
| `pension_page.dart` / `compras_pension_page.dart` | Pensión: ventas y compras |
| `tablas_page.dart` | Consulta de tablas |
| `ajustes_page.dart` | Tema, tamaño de letra, estado de sincronización |
