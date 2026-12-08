#!/usr/bin/env bash
# Runs manuscript on the POC's target (this directory) and writes
# ../sample.manuscript.jsonl: come leveling makes the table from
# ../sample.book.jsonl and ../sample.crevice.jsonl, then manuscript runs each
# calc row in an instrumented copy of the target (the target is not written to).
#
#   ./make_manuscript.sh              # manuscript next to chicomecoatl
#   MANUSCRIPT_SRC=... ./make_manuscript.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$here/.."
manuscript="${MANUSCRIPT_SRC:-$here/../../manuscript}"
field="$(mktemp -d)"
trap 'rm -rf "$field"' EXIT

(cd "$root" && nix develop -c bash -c "mix escript.build >/dev/null && come leveling --book sample.book.jsonl --crevice sample.crevice.jsonl --out '$field' >/dev/null")
(cd "$manuscript" && nix develop -c dune exec --no-print-directory -- manuscript "$here" "$field/table.jsonl") > "$root/sample.manuscript.jsonl"
echo "wrote $root/sample.manuscript.jsonl"
