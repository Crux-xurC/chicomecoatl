// The F# side of the dying sample. libxt.so is found on LD_LIBRARY_PATH,
// which make_record.sh sets through the project's eval.wrap.
open System.Runtime.InteropServices

[<DllImport("libxt.so")>]
extern int xt_add(int a, int b)

[<DllImport("libxt.so")>]
extern int xt_crash(int a)

[<DllImport("libxt.so")>]
extern int xt_oob(int n)

let add (a: int) (b: int) = xt_add (a, b)
let crash (a: int) = xt_crash a
let oob (n: int) = xt_oob n
