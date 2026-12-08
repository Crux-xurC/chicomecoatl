#!/usr/bin/env bash
# Makes Xipe Totec's Book (book.jsonl) for the POC's target (this directory) and
# copies it to ../sample.book.jsonl.
#
# Xipe Totec's own state (tables/, info.json) is never touched: as its
# document/extending.md §0 says, a copy of it is run in a work directory.
# Every function here is marked pure (they are, and this sample is ours), and
# the calc rows below are evaluated. clamp has no row for `x > hi` on purpose:
# the POC's seeding should find that branch uncovered (sown-partial).
#
#   ./make_book.sh                    # needs nix; xipe_totec and embody next to chicomecoatl
#   XIPE_TOTEC_SRC=... EMBODY_DIR=... ./make_book.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
src="${XIPE_TOTEC_SRC:-$here/../../xipe_totec}"
embody="${EMBODY_DIR:-$here/../../embody}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cp -r "$src"/{lib,main.exs,info.json,pipelines.json,defaults.json,project_env.json} "$work/"

nix develop "$src" -c bash -s "$work" "$here" "$embody" <<'EOS'
set -euo pipefail
work="$1"; target="$2"
export XIPE_TOTEC_LSP=off XIPE_TOTEC_EMBODY_DIR="$3"
x() { elixir "$work/main.exs" "$@" </dev/null; }   # elixir would read the rest of this script from stdin

x choice project "$target"
x scan

# row <function> <args>: mark the function pure and add one calc row
row() {
  x do node/resolve module=Calc name="$1" \
    -- effect/set 'id=$0.id' effect=pure \
    -- row/add 'node=$0.id' "args=$2"
}
row clamp    '[0,10,5]'
row clamp    '[0,10,-3]'
row sign     '[7]'
row sign     '[-2]'
row sign     '[0]'
row safe_div '[7,2]'
row safe_div '[1,0]'
row first_or '[0,[]]'
row first_or '[0,[4; 5]]'
row max3     '[1,5,3]'

x eval
x show
cp "$work"/tables/project/*/book.jsonl "$target/../sample.book.jsonl"
EOS
echo "wrote $here/../sample.book.jsonl"
