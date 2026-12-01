# Seguridad

## Qué no se versiona (y por qué)

| Archivo / patrón | Motivo |
|---|---|
| `android/app/google-services.json` (y `GoogleService-Info.plist`, `firebase_options.dart`, `.firebaserc`) | Identifica tu proyecto Firebase y trae la API key. Con ella cualquiera puede intentar autenticarse contra tu backend |
| `assets/seed.sql` | Contiene usuarios con **hashes de contraseña**, nombres reales, precios de capital, ventas y ganancias. Se reemplaza por `assets/seed.example.sql` (solo esquema) |
| `*.jks`, `*.keystore`, `key.properties`, `*.p12`, `*.pem`, `*.key` | Claves de firma de la app |
| `local.properties` | Rutas locales del SDK |
| `.env`, `.env.*`, `*adminsdk*.json`, `serviceAccount*.json` | Variables y credenciales de servicio |
| `*.db`, `*.sqlite*` | Bases de datos con datos reales |
| `*.apk`, `*.aab`, `build/` | Binarios compilados |
| `.claude/` | Ajustes locales de herramientas de IA |

## Reglas de Firestore: riesgo a tener presente

`firestore.rules` permite leer y escribir a **cualquier usuario autenticado**, y la app entra con **autenticación anónima**. Eso significa que quien consiga la configuración de Firebase puede crear una sesión anónima y leer o modificar los datos del negocio. Por eso `google-services.json` no debe publicarse. Para endurecerlo:

1. **Restringe la API key** en Google Cloud Console (aplicaciones Android: `applicationId` + huella SHA-1).
2. **Activa Firebase App Check** (Play Integrity) y aplícalo a Firestore y Authentication.
3. **Limita el acceso a tus dispositivos**: cambia Auth anónimo por cuentas con correo/contraseña (o claims) y permite acceso solo a una lista de UID autorizados.
4. Usa un proyecto Firebase **privado**, exclusivo del negocio.

## Si algo sensible ya se subió

Quitarlo en un commit posterior **no basta**: queda en el historial.

- Rota las credenciales afectadas (regenera la API key, cambia las contraseñas de los usuarios del seed).
- Limpia el historial con `git filter-repo` o BFG y fuerza el push; si el repo ya fue público, considera comprometido todo lo que estuvo en él.

## Comprobación antes de cada push

```bash
git status
git ls-files | findstr /i "google-services seed.sql .jks keystore key.properties local.properties .env .db .apk"
```

El segundo comando no debe mostrar nada (solo `seed.example.sql` es válido). Se recomienda activar *Secret scanning* y *Push protection* en el repositorio de GitHub.

## Pendientes de firma

La compilación *release* usa la firma de *debug*. Antes de publicar en Play Store, crea un keystore propio, guárdalo fuera del repositorio y referencia sus datos desde `key.properties` (ya ignorado).
