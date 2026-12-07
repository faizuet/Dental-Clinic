#!/bin/bash
# Confirms a PostgreSQL tree contains CITEXT and the programs the clinic uses.
# A missing file stops the build. This script does not read or change clinic data.
set -euo pipefail

ROOT="${1:-}"
if [[ -z "$ROOT" || ! -d "$ROOT" ]]; then
  echo "PostgreSQL runtime folder was not provided." >&2
  exit 1
fi

missing=0
require() {
  if [[ ! -f "$ROOT/$1" ]]; then
    echo "PostgreSQL is missing $1" >&2
    missing=1
  fi
}

for tool in postgres initdb pg_ctl psql pg_isready pg_dump pg_restore; do
  require "bin/$tool"
done

require "share/extension/citext.control"
require "lib/citext.dylib"
require "lib/libpq.5.dylib"
require "lib/libssl.3.dylib"
require "lib/libcrypto.3.dylib"
require "lib/libicui18n.78.dylib"
require "lib/libicuuc.78.dylib"
require "lib/libicudata.78.dylib"
require "lib/liblz4.1.dylib"
require "lib/libxml2.16.dylib"
require "lib/libzstd.1.dylib"
require "lib/libreadline.8.dylib"

exit "$missing"
