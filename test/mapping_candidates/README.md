# Mapping table candidates (A'5-3)

OCaml's standard library beside candidate Lean counterparts, over boundary inputs: `gen.py OUTDIR` writes `cases.ml` and
`cases.lean`, each printing `case|candidate|input|value` (an OCaml exception and a Lean `Option`'s `none` both print `ERR`);
`compare.py OUTDIR` prints the table. `table.txt` is its output of 2026-12-09 (OCaml 5.4.1 and Lean 4.29.0 of the flake).

    python3 -I gen.py OUT && (cd OUT && ocaml cases.ml > ocaml.out && lean cases.lean > lean.out) && python3 -I compare.py OUT

Not a test of this repository. The results are Chicomecoatl's notes.
