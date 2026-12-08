#!/usr/bin/env bash
# The dying sample (B3): F# calling C through P/Invoke, where two of the
# functions end the whole REPL (a SIGSEGV, an ASan report). Builds the C
# library with ASan, UBSan and LLVM coverage, evaluates the rows below with
# Xipe Totec's `eval --record`, lets ecdysis evaluate what the deaths left,
# and writes
#   ../sample_dying.book.jsonl     Xipe Totec's Book after the evaluation
#   ../sample_dying.record.jsonl   Xipe Totec's evaluation record
#   ../sample_dying.ecdysis.jsonl  ecdysis's rows
#
# Xipe Totec's own state is never touched: a copy of it runs in a work
# directory (as make_book.sh), its records there too.
#
#   ./make_record.sh                  # needs nix; xipe_totec, embody, ecdysis next to chicomecoatl
#   XIPE_TOTEC_SRC=... EMBODY_DIR=... ECDYSIS_SRC=... ./make_record.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
src="${XIPE_TOTEC_SRC:-$here/../../xipe_totec}"
embody="${EMBODY_DIR:-$here/../../embody}"
ecdysis="${ECDYSIS_SRC:-$here/../../ecdysis}"
out="$here/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# the toolchains, from the nixpkgs chicomecoatl's flake pins
tools=(--inputs-from "$here/.." nixpkgs#clang nixpkgs#llvm)
dotnet=(--inputs-from "$here/.." nixpkgs#dotnet-sdk_8)

# the C library: ASan and UBSan, coverage, and xt_profile_* (B1, R18)
asan="$(cd "$here/native" && nix shell "${tools[@]}" -c bash -c '
  clang -O0 -g -fPIC -shared -fsanitize=address,undefined -shared-libasan \
    -fprofile-instr-generate -fcoverage-mapping -o libxt.so xt.c xt_profile.c
  realpath "$(clang -print-file-name=libclang_rt.asan-x86_64.so)"')"

cp -r "$src"/{lib,main.exs,info.json,pipelines.json,defaults.json,project_env.json} "$work/"

nix develop "$src" -c nix shell "${dotnet[@]}" -c bash -s "$work" "$here" "$embody" "$asan" <<'EOS'
set -euo pipefail
work="$1"; target="$2"; asan="$4"
export XIPE_TOTEC_LSP=off XIPE_TOTEC_EMBODY_DIR="$3" XIPE_TOTEC_RECORDS_DIR="$work/records"
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
x() { elixir "$work/main.exs" "$@" </dev/null; }   # elixir would read the rest of this script from stdin

x choice project "$target"
# the REPL starts with ASan first, the library found, coverage not written at exit
x config "eval.wrap=[\"env\",\"LD_PRELOAD=$asan\",\"ASAN_OPTIONS=detect_leaks=0\",\"LD_LIBRARY_PATH=$target/native\",\"LLVM_PROFILE_FILE=/dev/null\"]"
x scan

# row <function> <args>: mark the function pure and add one calc row. One
# command a row: rows made in the same millisecond are evaluated in no set
# order (their ids are not monotonic), one a command keeps this order
row() {
  x do node/resolve module=Native name="$1" \
    -- effect/set 'id=$0.id' effect=pure \
    -- row/add 'node=$0.id' "args=$2"
}
row add   '[1,2]'
row add   '[3,4]'
row crash '[0]'
row add   '[5,6]'
row oob   '[4]'
row add   '[7,8]'

x eval --record || true   # a pass whose REPL died is not a failure of this script
cp "$work"/records/*.jsonl "$target/../sample_dying.record.jsonl"
cp "$work"/tables/project/*/book.jsonl "$target/../sample_dying.book.jsonl"
EOS

# ecdysis starts the REPL again from the record, while the work copy's kept
# directories are still there
(cd "$ecdysis" && nix develop -c bash -c 'mix escript.build >/dev/null' \
  && nix develop -c nix shell "${dotnet[@]}" -c ./ecdysis "$out/sample_dying.record.jsonl") > "$out/sample_dying.ecdysis.jsonl"
echo "wrote $out/sample_dying.{book,record,ecdysis}.jsonl"
