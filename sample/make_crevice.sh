#!/usr/bin/env bash
# Runs crevice on the POC's target (this directory) and writes
# ../sample.crevice.jsonl. The target must be built (make_book.sh's
# evaluation builds it; this script builds it again in the environment of
# the flake .flake-ref names).
#
#   ./make_crevice.sh                 # crevice next to chicomecoatl
#   CREVICE_SRC=... ./make_crevice.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
crevice="${CREVICE_SRC:-$here/../../crevice}"

# the target's environment is the flake its .flake-ref names (as Xipe Totec reads it)
flake="$(cd "$here" && realpath "$(cat .flake-ref)")"
(cd "$here" && nix develop "$flake" -c dune build)
(cd "$crevice" && nix develop -c dune exec --no-print-directory -- crevice "$here") > "$here/../sample.crevice.jsonl"
echo "wrote $here/../sample.crevice.jsonl"
