#!/bin/bash
# Downloads a private Python 3.12 and PostgreSQL 16 into dist/macos-runtime.
# Run this on the Intel Mac that will use the clinic. It does not change clinic data.
set -euo pipefail

ARCH="${1:-$(uname -m)}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEST="$ROOT/dist/macos-runtime"
CACHE="$ROOT/dist/macos-cache"
BACKEND="$ROOT/nabi-dental-backend"
PYTHON_RELEASE="20261201"
PYTHON_VERSION="3.12.16"
PG_VERSION="16.16.0"

case "$ARCH" in
  x86_64)
    PYTHON_PLATFORM="x86_64-apple-darwin"
    PYTHON_SHA="5f511089f588c511ed3c26bbbc1de5047dcbead229d2a715160f4dd159c0180e"
    PG_TARGET="x86_64-apple-darwin"
    PG_SHA="6bcc3f98c76fdb4b52bf4e59781308ea996058941566579a0961b3a25626b6bb"
    ;;
  arm64)
    PYTHON_PLATFORM="aarch64-apple-darwin"
    PYTHON_SHA="0e261d16dc690890b864c7e4895dd353b2b90d53177822ad3c16c5949e1417c2"
    PG_TARGET="aarch64-apple-darwin"
    PG_SHA="b7f002d554cd8a916d189e24b8f885d088b7909bb6d2de092f82c10274cb8251"
    ;;
  *)
    echo "This script supports x86_64 or arm64. The clinic MacBook Pro 2019 is x86_64." >&2
    exit 1
    ;;
esac

PYTHON_NAME="cpython-${PYTHON_VERSION}+${PYTHON_RELEASE}-${PYTHON_PLATFORM}-install_only.tar.gz"
PYTHON_URL="https://github.com/astral-sh/python-build-standalone/releases/download/${PYTHON_RELEASE}/cpython-${PYTHON_VERSION}%2B${PYTHON_RELEASE}-${PYTHON_PLATFORM}-install_only.tar.gz"
PG_NAME="postgresql-${PG_VERSION}-${PG_TARGET}.tar.gz"
PG_URL="https://github.com/theseus-rs/postgresql-binaries/releases/download/${PG_VERSION}/${PG_NAME}"

mkdir -p "$CACHE" "$DEST"
cd "$CACHE"

if [[ ! -f "$PYTHON_NAME" ]]; then
  echo "Downloading Python ${PYTHON_VERSION} for ${ARCH}..."
  curl -fL --retry 3 -o "$PYTHON_NAME" "$PYTHON_URL"
fi
echo "$PYTHON_SHA  $PYTHON_NAME" | shasum -a 256 -c -

if [[ ! -f "$PG_NAME" ]]; then
  echo "Downloading PostgreSQL ${PG_VERSION} for ${ARCH}..."
  curl -fL --retry 3 -o "$PG_NAME" "$PG_URL"
fi
echo "$PG_SHA  $PG_NAME" | shasum -a 256 -c -

rm -rf "$DEST/python" "$DEST/postgres"
mkdir -p "$DEST"
tar -xzf "$CACHE/$PYTHON_NAME" -C "$DEST"

rm -rf "$CACHE/pg-extract"
mkdir -p "$CACHE/pg-extract"
tar -xzf "$CACHE/$PG_NAME" -C "$CACHE/pg-extract"
PG_BIN="$(find "$CACHE/pg-extract" -type f -path '*/bin/postgres' -print -quit)"
if [[ -z "$PG_BIN" ]]; then
  echo "The PostgreSQL download did not contain a server binary." >&2
  exit 1
fi
PG_ROOT="$(cd "$(dirname "$PG_BIN")/.." && pwd)"
bash "$ROOT/scripts/macos/verify-postgres.sh" "$PG_ROOT"
mkdir -p "$DEST/postgres"
cp -R "$PG_ROOT/." "$DEST/postgres/"
chmod -R u+x "$DEST/postgres/bin" "$DEST/python/bin"

echo "Installing the clinic server libraries..."
"$DEST/python/bin/python3" -m ensurepip --upgrade
"$DEST/python/bin/python3" -m pip install --disable-pip-version-check --no-warn-script-location \
  -r "$BACKEND/requirements-runtime.txt"

bash "$ROOT/scripts/macos/verify-postgres.sh" "$DEST/postgres"
echo "Runtime ready at $DEST"
"$DEST/postgres/bin/postgres" --version
"$DEST/python/bin/python3" --version
