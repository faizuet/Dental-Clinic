#!/bin/bash
# Builds the macOS app around the Flutter release binary and the local runtime.
# Run on the Intel clinic Mac after assemble-runtime.sh. This does not touch clinic data.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP_DIR="$ROOT/nabi_dental_app"
RUNTIME="$ROOT/dist/macos-runtime"
APP="$APP_DIR/build/macos/Build/Products/Release/Nabi Dental Clinic.app"
RESOURCES="$APP/Contents/Resources"

if [[ ! -x "$RUNTIME/postgres/bin/postgres" || ! -x "$RUNTIME/python/bin/python3" ]]; then
  echo "Run scripts/macos/assemble-runtime.sh on this Mac first." >&2
  exit 1
fi

cd "$APP_DIR"
flutter build macos --release

mkdir -p "$RESOURCES/runtime" "$RESOURCES/backend"
rm -rf "$RESOURCES/runtime/postgres" "$RESOURCES/runtime/python" "$RESOURCES/backend/app" "$RESOURCES/backend/alembic"
cp -R "$RUNTIME/postgres" "$RESOURCES/runtime/postgres"
cp -R "$RUNTIME/python" "$RESOURCES/runtime/python"
cp -R "$ROOT/nabi-dental-backend/app" "$RESOURCES/backend/app"
cp -R "$ROOT/nabi-dental-backend/alembic" "$RESOURCES/backend/alembic"
cp "$ROOT/nabi-dental-backend/alembic.ini" "$RESOURCES/backend/alembic.ini"
cp "$ROOT/scripts/macos/nabi-service.sh" "$RESOURCES/nabi-service.sh"
chmod +x "$RESOURCES/nabi-service.sh" "$RESOURCES/runtime/postgres/bin/"* "$RESOURCES/runtime/python/bin/"*
bash "$ROOT/scripts/macos/verify-postgres.sh" "$RESOURCES/runtime/postgres"

echo "Signing the app so macOS can start the bundled database and Python..."
codesign --force --deep --sign - --entitlements "$APP_DIR/macos/Runner/Release.entitlements" "$APP"

echo "App ready: $APP"
echo "Clinic data will be stored in ~/Library/Application Support/NabiDental"
