# SolPerú (Flutter) · v2.0.1

Desarrollado por Grupo Salazar.

## Crear el proyecto y copiar estos archivos
```bash
flutter create --org com.store --project-name solperu solperu
cd solperu
```
Luego copia sobre el proyecto creado:
- `pubspec.yaml`  (reemplaza)
- `lib/*.dart`    (reemplaza main.dart y agrega native.dart, api.dart)
- `android/app/src/main/AndroidManifest.xml` (reemplaza)
- `android/app/src/main/kotlin/com/store/solperu/*.kt` (reemplaza MainActivity.kt y agrega PaymentListenerService.kt)

```bash
flutter pub get
flutter run
```
El `applicationId` y el `namespace` son `com.store.solperu`.

## Ajustes
- `lib/api.dart` → `kBaseUrl` y endpoints (`/auth/login`, `/payments`).
- `PaymentListenerService.kt` → regex de `parse()` según el texto real de las notificaciones de Yape/Plin/etc.

## Probar
1. Pestaña Apps: activa Yape (u otra app de pagos).
2. Inicio → "Activar permiso" → habilita IntisPerú en el acceso a notificaciones.
3. Pestaña Tienda: inicia sesión.
4. Al llegar una notificación de pago, aparece en "Pagos recientes" y se envía al servidor.

## Notas Play Store
- El acceso a notificaciones es sensible: mantén el diálogo de divulgación, la política de privacidad y la opción de eliminar cuenta/datos.
- Se usa `<queries>` en vez de QUERY_ALL_PACKAGES para listar apps.
- Para la prueba de 7 días y avisos de vencimiento, el backend debería devolver `trial_ends_at` / `subscription_ends_at` en el login.

## Compilar para Play Store (SolPerú v2.0.1)
1. Copia `android/key.properties` y `android/app/solperu-upload.jks` (NO los subas a Git; ya están en .gitignore).
2. `flutter clean && flutter pub get`
3. `flutter build appbundle --release`
4. Sube `build/app/outputs/bundle/release/app-release.aab` a Play Console.
Versión: `pubspec.yaml` → `2.0.1+201` (el número tras `+` es el versionCode y debe subir en cada publicación).

## Diseño (v2.0.1)
- `lib/theme.dart`: paleta del icono (verde neón, dorado/naranja, negro) y temas claro/oscuro.
- `lib/ui.dart`: componentes comunes (tarjetas, encabezado verde "SolPerú", etiquetas, campos).
- `lib/splash.dart`: animación de entrada (icono + nombre + check).
- `assets/icon.png`: icono usado en la animación y el encabezado.
