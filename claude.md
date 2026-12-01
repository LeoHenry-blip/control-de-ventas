# Licoreria - Android (APK) app

Solo se usa la APK de Android. Build + instalar en el celular:

    flutter build apk --release --split-per-abi
    & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk

(o `app-armeabi-v7a-release.apk` / `app-x86_64-release.apk` segun el celular; `--split-per-abi` genera una APK mas ligera por arquitectura.)

Otra opcion mas pequena para una sola arquitectura:

    flutter build apk --release --target-platform android-arm64

Firebase (sincronizacion entre dispositivos):
- `android/app/google-services.json` presente; se inicia Firebase Auth (anonimo) + Firestore.
- Aplica las reglas de `firestore.rules` en tu proyecto Firebase (Firestore -> Reglas).
- Los cambios en el inventario (tablas `productos` y `categorias`) se sincronizan en tiempo real
  entre dispositivos via Firestore; ver `lib/sync.dart`.
