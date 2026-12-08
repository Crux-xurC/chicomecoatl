(* The POC's target: non-recursive pure functions with a few branches each. *)

let clamp lo hi x =
  if x < lo then lo
  else if x > hi then hi
  else x

let sign x =
  match compare x 0 with
  | -1 -> "neg"
  | 0 -> "zero"
  | _ -> "pos"

let safe_div a b = if b = 0 then None else Some (a / b)

let first_or d l =
  match l with
  | [] -> d
  | x :: _ -> x

let max3 a b c = max (max a b) c
