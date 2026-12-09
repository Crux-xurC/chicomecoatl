(* A'5-2: a top-level binding by a pattern (embody drops it on loading) *)

let lo_default, hi_default = (0, 10)
let o10 x = if x < lo_default then lo_default else min x hi_default

