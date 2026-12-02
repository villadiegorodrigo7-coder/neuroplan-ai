# NEUROPLAN AI

Asistente personal de planificación, productividad y bienestar, creado por
Rodrigo Luis Villadiego Acevedo.

Copyright (c) 2026 Rodrigo Luis Villadiego Acevedo. Todos los derechos
reservados. Proyecto privado: no se permite su copia ni distribución.

## Firma de Android

El workflow **Android + Web** publica el APK de distribución desde `main`.
Cada compilación usa el número de ejecución de GitHub como código de versión.
Conserva una copia privada del almacén de claves y su contraseña para poder
firmar futuras actualizaciones con el mismo certificado.

Configura estos secretos en **Settings → Secrets and variables → Actions**.

- `NEUROPLAN_ANDROID_KEYSTORE_BASE64` contiene el archivo del almacén en base64.
- `NEUROPLAN_ANDROID_KEYSTORE_PASSWORD` contiene la contraseña del almacén.

El alias predeterminado es `neuroplan` y la clave usa la contraseña del almacén.
Si el almacén existente usa valores distintos, configura la variable
`NEUROPLAN_ANDROID_KEY_ALIAS` y el secreto `NEUROPLAN_ANDROID_KEY_PASSWORD` que
corresponda. Para firmar una compilación local se puede usar
`android/key.properties` con los campos estándar de Flutter.

Android exige que coincida el certificado para actualizar una instalación. Para
pasar desde un APK firmado con otra clave, comprueba primero que la cuenta
muestre en la nube los datos que quieres conservar.
