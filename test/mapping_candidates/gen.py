"""A'5-3: OCaml's value beside each Lean candidate's, over boundary inputs.

gen.py OUTDIR writes OUTDIR/cases.ml (run with `ocaml`) and OUTDIR/cases.lean (run with `lean`); each prints lines
`case|candidate|input|value`. An OCaml exception prints ERR; a Lean Option's none prints ERR.
compare.py OUTDIR reads both outputs and prints the table."""
import json, os, sys

MIN, MAX = -4611686018427387904, 4611686018427387903

def oi(v):  # OCaml int literal
    return f"({v})" if v < 0 else str(v)
def li(v):  # Lean Int literal
    return f"({v} : Int)"
def ol(l):
    return "[" + "; ".join(oi(x) for x in l) + "]"
def ll(l):
    return "([" + ", ".join(str(x) for x in l) + "] : List Int)"
def of(v):
    return {"nan": "nan", "inf": "infinity"}.get(v, f"({float(v)!r})")
def lf(v):
    return {"nan": "(0.0/0.0 : Float)", "inf": "(1.0/0.0 : Float)"}.get(v, f"({float(v)!r} : Float)")
def os_(s):
    return json.dumps(s, ensure_ascii=False)
def ls(s):
    return json.dumps(s, ensure_ascii=False)

CASES = []
def case(name, inputs, ocaml, lean):
    """ocaml(*inp) -> OCaml string expr; lean: {candidate: f(*inp) -> Lean String expr}"""
    CASES.append((name, inputs, ocaml, lean))

# --- exceptions vs totality
case("List.nth", [([10, 20, 30], 1), ([10, 20, 30], 5), ([10, 20, 30], -1)],
     lambda l, n: f"s_int (List.nth {ol(l)} {oi(n)})",
     {"opt: l[n]?": lambda l, n: f"sOpt (if {li(n)} < 0 then none else {ll(l)}[({li(n)}).toNat]?)",
      "getD 0": lambda l, n: f"toString ({ll(l)}.getD ({li(n)}).toNat 0)",
      "l[n]!": lambda l, n: f"toString ({ll(l)}[({li(n)}).toNat]!)"})
case("List.hd", [([],), ([1, 2],)],
     lambda l: f"s_int (List.hd {ol(l)})",
     {"head?": lambda l: f"sOpt {ll(l)}.head?", "head!": lambda l: f"toString {ll(l)}.head!"})
case("List.assoc", [(2,), (9,)],
     lambda k: f"List.assoc {oi(k)} [(1, \"a\"); (2, \"b\")]",
     {"lookup": lambda k: f"sOpt (([(1, \"a\"), (2, \"b\")] : List (Int × String)).lookup {li(k)})"})
# --- integers
DIV = [(7, 2), (-7, 2), (7, -2), (-7, -2), (1, 0)]
case("( / )", DIV, lambda a, b: f"s_int ({oi(a)} / {oi(b)})",
     {"Int /": lambda a, b: f"toString ({li(a)} / {li(b)})",
      "Int.tdiv": lambda a, b: f"toString (Int.tdiv {li(a)} {li(b)})",
      "tdiv, b=0 ERR": lambda a, b: f"(if {li(b)} = 0 then \"ERR\" else toString (Int.tdiv {li(a)} {li(b)}))"})
case("( mod )", DIV, lambda a, b: f"s_int ({oi(a)} mod {oi(b)})",
     {"Int %": lambda a, b: f"toString ({li(a)} % {li(b)})",
      "Int.tmod": lambda a, b: f"toString (Int.tmod {li(a)} {li(b)})",
      "tmod, b=0 ERR": lambda a, b: f"(if {li(b)} = 0 then \"ERR\" else toString (Int.tmod {li(a)} {li(b)}))"})
ADD = [(1, 2), (MAX, 1), (MIN, -1)]
case("( + )", ADD, lambda a, b: f"s_int ({oi(a)} + {oi(b)})",
     {"Int": lambda a, b: f"toString ({li(a)} + {li(b)})",
      "BitVec 63": lambda a, b: f"toString ((BitVec.ofInt 63 {li(a)} + BitVec.ofInt 63 {li(b)}).toInt)",
      "Int64": lambda a, b: f"toString ((Int64.ofInt {li(a)} + Int64.ofInt {li(b)}).toInt)"})
case("( * )", [(6, 7), (3037000500, 3037000500)], lambda a, b: f"s_int ({oi(a)} * {oi(b)})",
     {"Int": lambda a, b: f"toString ({li(a)} * {li(b)})",
      "BitVec 63": lambda a, b: f"toString ((BitVec.ofInt 63 {li(a)} * BitVec.ofInt 63 {li(b)}).toInt)",
      "Int64": lambda a, b: f"toString ((Int64.ofInt {li(a)} * Int64.ofInt {li(b)}).toInt)"})
case("abs", [(-5,), (MIN,)], lambda a: f"s_int (abs {oi(a)})",
     {"Int.natAbs": lambda a: f"toString ({li(a)}).natAbs",
      "BitVec 63 abs": lambda a: f"toString ((BitVec.ofInt 63 {li(a)}).abs.toInt)"})
case("lsl / asr", [(1, 62), (-7, 1)], lambda a, b: f"s_int ({oi(a)} lsl {b}) ^ \" \" ^ s_int ({oi(a)} asr {b})",
     {"Int <<< >>>": lambda a, b: f"toString ({li(a)} <<< ({b} : Nat)) ++ \" \" ++ toString ({li(a)} >>> ({b} : Nat))",
      "BitVec 63": lambda a, b: f"toString ((BitVec.ofInt 63 {li(a)} <<< ({b} : Nat)).toInt) ++ \" \" ++ toString ((BitVec.ofInt 63 {li(a)}).sshiftRight {b}).toInt"})
# --- compare
case("compare (int)", [(1, 2), (2, 2), (3, 2)], lambda a, b: f"s_int (compare {oi(a)} {oi(b)})",
     {"Ord": lambda a, b: f"toString (ordInt (compare {li(a)} {li(b)}))"})
case("compare (list)", [([1, 2], [1, 3]), ([1, 2], [1]), ([], [0])],
     lambda a, b: f"s_int (compare {ol(a)} {ol(b)})",
     {"Ord (List)": lambda a, b: f"toString (ordInt (compare {ll(a)} {ll(b)}))"})
case("compare (float)", [("nan", "nan"), ("nan", 1.0), (1.0, 2.0)], lambda a, b: f"s_int (compare {of(a)} {of(b)})",
     {"< then ==": lambda a, b: f"toString (if {lf(a)} < {lf(b)} then -1 else if {lf(a)} == {lf(b)} then 0 else (1 : Int))",
      "nan first": lambda a, b: f"toString (ocamlFloatCompare {lf(a)} {lf(b)})"})
case("( = ) (float)", [("nan", "nan"), (0.0, -0.0)], lambda a, b: f"string_of_bool ({of(a)} = {of(b)})",
     {"==": lambda a, b: f"toString ({lf(a)} == {lf(b)})"})
# --- floats
case("( +. ) bits", [(0.1, 0.2), (1e308, 1e308)], lambda a, b: f"Int64.to_string (Int64.bits_of_float ({of(a)} +. {of(b)}))",
     {"Float +": lambda a, b: f"toString ({lf(a)} + {lf(b)}).toBits"})
case("string_of_float", [(0.1,), (2.0,)], lambda a: f"string_of_float {of(a)}",
     {"toString": lambda a: f"toString {lf(a)}"})
case("int_of_float", [(2.7,), (-2.7,), ("nan",)], lambda a: f"s_int (int_of_float {of(a)})",
     {"Float.toInt64": lambda a: f"toString ({lf(a)}).toInt64.toInt"})
# --- strings and chars
case("String.length", [("abc",), ("aあ",)], lambda s: f"s_int (String.length {os_(s)})",
     {"length": lambda s: f"toString ({ls(s)}).length", "utf8ByteSize": lambda s: f"toString ({ls(s)}).utf8ByteSize"})
case("String.sub", [("abcdef", 1, 2), ("aあい", 1, 3), ("abc", 2, 5), ("aあい", 1, 2)], lambda s, i, n: f"String.sub {os_(s)} {i} {n}",
     {"drop/take": lambda s, i, n: f"((({ls(s)}).drop {i}).take {n}).toString",
      "bytes": lambda s, i, n: f"ocamlSub {ls(s)} {i} {n}"})
case("Char.chr", [(97,), (300,), (200,)], lambda n: f"String.make 1 (Char.chr {n})",
     {"Char.ofNat": lambda n: f"(Char.ofNat {n}).toString",
      "< 256 else ERR": lambda n: f"(if {n} < 256 then (Char.ofNat {n}).toString else \"ERR\")"})
# --- lists
case("List.fold_left", [([1, 2, 3],)], lambda l: f"s_int (List.fold_left (fun a x -> a - x) 0 {ol(l)})",
     {"foldl": lambda l: f"toString ({ll(l)}.foldl (fun a x => a - x) 0)"})
case("List.fold_right", [([1, 2, 3],)], lambda l: f"s_int (List.fold_right (fun x a -> x - a) {ol(l)} 0)",
     {"foldr": lambda l: f"toString ({ll(l)}.foldr (fun x a => x - a) 0)"})
case("List.stable_sort", [(0,)],
     lambda _: "String.concat \",\" (List.map snd (List.stable_sort (fun (a, _) (b, _) -> compare a b) [(1, \"a\"); (0, \"b\"); (1, \"c\"); (0, \"d\")]))",
     {"mergeSort": lambda _: "\",\".intercalate ((([(1, \"a\"), (0, \"b\"), (1, \"c\"), (0, \"d\")] : List (Int × String)).mergeSort (fun p q => p.1 <= q.1)).map (·.2))"})
# --- mutation and aliasing
case("array aliasing", [(0,)], lambda _: "let a = [|1; 2|] in let b = a in b.(0) <- 9; s_int a.(0)",
     {"Array.set!": lambda _: "(let a := #[(1 : Int), 2]; let b := a; let _b := b.set! 0 9; toString a[0]!)"})

def main(out):
    os.makedirs(out, exist_ok=True)
    ml = ["let s_int = string_of_int",
          "let p c k i v = print_endline (String.concat \"|\" [c; k; i; v])",
          "let guard f = try f () with _ -> \"ERR\""]
    lean = ["def sOpt {α} [ToString α] : Option α → String | none => \"ERR\" | some v => toString v",
            "def ordInt : Ordering → Int | .lt => -1 | .eq => 0 | .gt => 1",
            "-- OCaml's compare on floats: nan equal to itself and below every other float",
            "def ocamlFloatCompare (a b : Float) : Int := if a.isNaN then (if b.isNaN then 0 else -1) else if b.isNaN then 1 else if a < b then -1 else if a == b then 0 else 1",
            "-- OCaml's String.sub: bytes; ERR when out of range; a result that is not UTF-8 cannot be a Lean String",
            "def ocamlSub (s : String) (i n : Nat) : String := if i + n > s.utf8ByteSize then \"ERR\" else match String.fromUTF8? (s.toUTF8.extract i (i + n)) with | some t => t | none => \"NOT-UTF8\"",
            "#eval IO.println s!\"lean|version|-|{Lean.versionString} {Lean.githash}\""]
    for name, inputs, ocaml, cands in CASES:
        for inp in inputs:
            label = json.dumps(list(inp), ensure_ascii=False).replace("|", "/")
            ml.append(f"let () = p {json.dumps(name, ensure_ascii=False)} \"ocaml\" {json.dumps(label, ensure_ascii=False)} (guard (fun () -> {ocaml(*inp)}))")
            for cname, f in cands.items():
                lean.append(f"#eval IO.println (String.intercalate \"|\" [{json.dumps(name, ensure_ascii=False)}, {json.dumps(cname, ensure_ascii=False)}, {json.dumps(label, ensure_ascii=False)}, {f(*inp)}])")
    open(os.path.join(out, "cases.ml"), "w", encoding="utf-8").write("\n".join(ml) + "\n")
    open(os.path.join(out, "cases.lean"), "w", encoding="utf-8").write("\n".join(lean) + "\n")

if __name__ == "__main__":
    main(sys.argv[1])
