#!/usr/bin/env bash
# Runs crevice on the POC's target (this directory) and writes
# ../sample.crevice.jsonl. The target must be built (make_book.sh's
# evaluation builds it; or `nix develop .. -c dune build` here).
#
#   ./make_crevice.sh                 # crevice next to chicomecoatl
#   CREVICE_SRC=... ./make_crevice.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
crevice="${CREVICE_SRC:-$here/../../crevice}"

(cd "$here" && nix develop .. -c dune build)
(cd "$crevice" && nix develop -c dune exec --no-print-directory -- crevice "$here") > "$here/../sample.crevice.jsonl"
echo "wrote $here/../sample.crevice.jsonl"
