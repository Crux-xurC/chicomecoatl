(* A'5-2: the control shapes of A'5-1's C patterns, in OCaml (the same numbers) *)

let q01 lo hi x = if x < lo then lo else if x > hi then hi else x

let q02 a b =
  if a > b then
    let x = a - b in
    let y = b * 2 in
    if x > 10 then -1 else x + y
  else a + b

let q03 n =
  let s = ref 0 in
  for i = 0 to n - 1 do
    if i mod 3 = 0 then s := !s + i else s := !s - 1
  done;
  !s

let q04 n =
  let s = ref 0 and i = ref 0 in
  (try
     while !i < n do
       incr i;
       if !i = 7 then raise Exit;
       if !i mod 2 = 0 then s := !s + !i
     done
   with Exit -> ());
  !s

let q05 n =
  let rec go n s =
    let s = s + n in
    if n - 1 > 0 then go (n - 1) s else s
  in
  if n > 0 then go n 0 else 0

let q06 k = match k with 1 -> 10 | 2 -> 20 | _ -> -1

let q07 k x = match k with 1 | 2 -> (if k = 1 then x + 1 else x) * 2 | _ -> 0

let q08 a b = if a > 0 && b > 0 then 1 else 0

let q09 c a b =
  let r = if c then a * 2 else b * 3 in
  r

let q10 a b =
  let x, y = if a > b then (a - b, b * 2) else (a, b) in
  (x * 100) + y

let q11 a =
  try
    if a > 5 then raise Not_found;
    if a < 0 then 1 + 2 else 0
  with Not_found -> 2

let q12 x = if false then x * 7 else x

let rec q13 n = if n > 0 then q13 (n - 1) + 1 else 0

let q14 a = (a * a) + 1

let q15 a b = if b > 0 then a + b else a

let q16 a = if Int32.compare a 10l > 0 then Int32.mul a 3l else a

let q17 d = if d > 0.5 then d *. 2.0 else 0.

let q18 a =
  let s = ref 0 in
  Array.iter (fun v -> if v > 0 then s := !s + v) a;
  !s

type p = { x : int; y : int }

let q19 p = if p.x > 0 then p.x + p.y else 0

let q20 i =
  let t = [| 1; 2; 3; 4 |] in
  if i >= 0 && i < 4 then (
    t.(i) <- t.(i) * 10;
    t.(i))
  else 0

let counter = ref 0

let q21 a =
  if a > 0 then counter := !counter + a;
  !counter

let q22 x =
  if x < 0 then (
    prerr_string "neg";
    -x)
  else x

let clamp0 v = if v < 0 then 0 else v
let q23a v = clamp0 v + 1
let q23b v = clamp0 (v * 2)

let q24 ?(scale = 1) n = if n > 0 then n * scale else 0

let q25 x =
  try
    if x > 3 then failwith "boom";
    0
  with Failure _ -> x * 10

let q26 k =
  let t = [| (fun () -> 1); (fun () -> 2) |] in
  if k < 0 || k > 1 then -1 else t.(k) ()

let q27 n =
  if n > 0 then (
    let v = Array.make n 0 in
    for i = 0 to n - 1 do
      v.(i) <- i
    done;
    v.(n - 1))
  else 0

let q28 c =
  let i = ref 0 in
  (try
     while true do
       if !i >= c then raise Exit;
       incr i
     done
   with Exit -> ());
  !i
