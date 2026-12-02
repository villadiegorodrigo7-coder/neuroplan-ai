#!/usr/bin/env bash
set -euo pipefail

build_number="${1:?Indica el número de compilación de Android.}"
: "${NEUROPLAN_ANDROID_KEYSTORE_BASE64:?Configura el secreto NEUROPLAN_ANDROID_KEYSTORE_BASE64.}"
: "${NEUROPLAN_ANDROID_KEYSTORE_PASSWORD:?Configura el secreto NEUROPLAN_ANDROID_KEYSTORE_PASSWORD.}"

export NEUROPLAN_ANDROID_KEY_ALIAS="${NEUROPLAN_ANDROID_KEY_ALIAS:-neuroplan}"
export NEUROPLAN_ANDROID_KEY_PASSWORD="${NEUROPLAN_ANDROID_KEY_PASSWORD:-$NEUROPLAN_ANDROID_KEYSTORE_PASSWORD}"

umask 077
signing_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/neuroplan-signing.XXXXXX")"
trap 'rm -rf -- "$signing_dir"' EXIT
export NEUROPLAN_ANDROID_KEYSTORE_FILE="$signing_dir/neuroplan.keystore"

printf '%s' "$NEUROPLAN_ANDROID_KEYSTORE_BASE64" | base64 --decode > "$NEUROPLAN_ANDROID_KEYSTORE_FILE"
unset NEUROPLAN_ANDROID_KEYSTORE_BASE64

expected_sha256="$(
  keytool -exportcert -keystore "$NEUROPLAN_ANDROID_KEYSTORE_FILE" \
    -alias "$NEUROPLAN_ANDROID_KEY_ALIAS" \
    -storepass:env NEUROPLAN_ANDROID_KEYSTORE_PASSWORD | sha256sum | awk '{print $1}'
)"

flutter build apk --release --build-number "$build_number"

android_sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Configura el Android SDK.}}"
apksigner="$(find "$android_sdk/build-tools" -mindepth 2 -maxdepth 2 -type f -name apksigner | sort -V | tail -n 1)"
if [[ -z "$apksigner" ]]; then
  echo "El Android SDK requiere build-tools con apksigner." >&2
  exit 1
fi

apk=build/app/outputs/flutter-apk/app-release.apk
# Build-tools 37 informa el esquema (V2/V3) en el encabezado del firmante.
actual_sha256="$(
  "$apksigner" verify --print-certs "$apk" |
    awk '/^(Signer #|V[0-9.]+ Signer).*certificate SHA-256 digest:/ {print tolower($NF)}' |
    sort -u
)"
if [[ "$actual_sha256" != "$expected_sha256" ]]; then
  echo "El APK no lleva el certificado de distribución configurado." >&2
  printf 'Esperado %s. Verificado %s.\n' "$expected_sha256" "${actual_sha256:-sin certificado}" >&2
  exit 1
fi
printf 'APK verificado. Certificado SHA-256 %s\n' "$actual_sha256"
