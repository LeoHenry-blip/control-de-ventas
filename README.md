# Licorería · Inventario y ventas multitienda (Flutter)

Aplicación móvil (Android) para controlar el inventario, las ventas, la reinversión y las ganancias de tres pequeños negocios desde un mismo celular:

| Tienda | Qué maneja |
|---|---|
| **Licorería** | Productos con stock, precio de venta y precio de capital; ventas con `+`; reinversión; ganancias |
| **Librería** | Igual que la licorería, más productos de "servicio" (p. ej. impresiones/fotocopias) sin stock |
| **Pensión / Almuerzos** | Venta diaria de almuerzos y adicionales, y registro de compras (qué se compró y a qué precio) |

Funciona **sin internet** (base local SQLite) y sincroniza entre dispositivos con **Firebase Firestore** cuando hay conexión.

## Características

- Inventario por tienda, con categorías propias de cada tienda y fotos de productos.
- Ventas con forma de pago (efectivo / QR) y cálculo automático de la ganancia.
- Reinversión: reposición de stock y ajuste de precios (en la pensión solo se anota la compra).
- Retiros de ganancias (se descuentan de la ganancia neta disponible).
- Estadísticas y conteo de inventario.
- Listados en PDF para imprimir o compartir.
- Avisos en la campana y notificaciones: stock bajo y días sin ventas.
- Calendario de fechas festivas de Bolivia y temporadas de insumos para anticipar compras (funciona offline).
- Tema claro/oscuro y tamaño de letra ajustable.
- Sincronización en tiempo real entre celulares (último cambio gana), incluyendo las fotos de productos.

## Tecnologías

Flutter / Dart (SDK `>=3.0.0 <4.0.0`) · SQLite (`sqflite`) · Firebase Auth (anónimo) y Cloud Firestore · `pdf` + `printing` · `flutter_local_notifications` · `image_picker` · `google_fonts` (fuentes incluidas en la app, no se descargan).

## Estructura del proyecto

```
lib/
├── main.dart          Arranque: caché de imágenes, tema, Firebase y avisos
├── app.dart           Estructura principal de la app
├── db.dart            Base local SQLite, migraciones y utilidades
├── sync.dart          Sincronización con Firestore
├── tiendas.dart       Las tres tiendas
├── avisos.dart        Campana y notificaciones
├── temporadas.dart    Calendario de fechas festivas e insumos
├── listado_pdf.dart   Generación de PDF
├── pantallas/         Una pantalla por sección (ventas, reponer, estadísticas, pensión...)
└── widgets/           Componentes reutilizables
assets/                Logo y plantilla de base de datos (seed.example.sql)
google_fonts/          Fuentes empaquetadas
firestore.rules        Reglas de seguridad de Firestore
docs/                  Documentación técnica y de seguridad
```

Más detalle en [`docs/ARQUITECTURA.md`](docs/ARQUITECTURA.md).

## Puesta en marcha

Requisitos: Flutter estable, Android SDK y un celular o emulador Android.

1. **Clonar** e instalar dependencias:
   ```bash
   git clone <URL-DEL-REPO>
   cd licoreria
   flutter pub get
   ```
2. **Base de datos inicial**: copia la plantilla (el `seed.sql` real no se versiona):
   ```bash
   copy assets\seed.example.sql assets\seed.sql      # Windows
   cp assets/seed.example.sql assets/seed.sql        # Linux/macOS
   ```
3. **Firebase** (necesario porque la app inicia Firebase): crea **tu propio proyecto privado** en Firebase, registra la app Android con el `applicationId` de `android/app/build.gradle.kts`, activa *Authentication → Anónimo* y *Firestore*, descarga `google-services.json` y colócalo en `android/app/`. Ese archivo está en `.gitignore`: **no lo subas**.
4. **Reglas de Firestore**: publica las de `firestore.rules` (Firestore → Reglas) y revisa [`docs/SEGURIDAD.md`](docs/SEGURIDAD.md).
5. **Ejecutar**:
   ```bash
   flutter run
   ```

### Compilar e instalar el APK

```powershell
flutter build apk --release --split-per-abi
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

Usa `app-armeabi-v7a-release.apk` o `app-x86_64-release.apk` según la arquitectura del celular. Para una sola arquitectura: `flutter build apk --release --target-platform android-arm64`.

## Seguridad: qué NO se sube al repositorio

El `.gitignore` excluye, entre otros: `google-services.json`, keystores y `key.properties`, `local.properties`, `.env*`, `assets/seed.sql` (datos reales del negocio), bases `*.db`, APK/AAB y carpetas de compilación. Detalle en [`docs/SEGURIDAD.md`](docs/SEGURIDAD.md).

## Estado y pendientes conocidos

- La versión *release* aún se firma con la clave de *debug* (`build.gradle.kts`); para publicar en Play Store hay que crear una firma propia.
- `applicationId` es `com.example.licoreria` (valor de ejemplo de Flutter).
- Solo se mantiene y prueba la plataforma Android; las carpetas de iOS, web, Windows, Linux y macOS son las generadas por Flutter.
