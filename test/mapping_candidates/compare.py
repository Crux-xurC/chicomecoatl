"""compare.py OUTDIR: OCaml's value beside each Lean candidate's, from OUTDIR/ocaml.out and OUTDIR/lean.out."""
import sys, os
from collections import OrderedDict

def rows(path):
    out = []
    for line in open(path, encoding="utf-8", errors="backslashreplace"):  # OCaml strings are bytes
        parts = line.rstrip("\n").split("|")
        if len(parts) == 4:
            out.append(parts)
    return out

d = sys.argv[1]
ocaml = {(c, i): v for c, k, i, v in rows(os.path.join(d, "ocaml.out"))}
lean = rows(os.path.join(d, "lean.out"))
version = next((v for c, k, i, v in lean if c == "lean"), "?")
print(f"Lean {version}")
table = OrderedDict()
for c, k, i, v in lean:
    if c == "lean":
        continue
    table.setdefault((c, k), []).append((i, ocaml.get((c, i), "?"), v))
for (c, k), cells in table.items():
    agree = sum(o == v for _, o, v in cells)
    print(f"\n{c} :: {k}  {agree}/{len(cells)}")
    for i, o, v in cells:
        print(f"  {'==' if o == v else '!='} {i}  ocaml={o}  lean={v}")
