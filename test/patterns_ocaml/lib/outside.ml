(* A'5-2: code outside top-level functions *)

let table = Array.init 4 (fun i -> if i > 1 then i * i else i)

let () = if Array.length table > 10 then prerr_endline "big"

module Inner = struct
  let twice x = if x > 0 then 2 * x else 0
end

let o3 x = Inner.twice x

module Make (X : sig val k : int end) = struct
  let scale v = if v > X.k then v * X.k else v
end

module M3 = Make (struct let k = 3 end)
module M5 = Make (struct let k = 5 end)

let o4 v = M3.scale v + M5.scale v

let add a b = if a > b then a + b else b + a
let o5 = add 1

let o6 = function 0 -> "zero" | n when n < 0 -> "neg" | _ -> "pos"

let rec even n = if n = 0 then true else odd (n - 1)
and odd n = if n = 0 then false else even (n - 1)

let o8 x =
  let helper y = if y > 2 then y else 0 in
  helper x + helper (x + 1)

let lz = lazy (if Array.length table > 2 then 7 else 0)
let o9 () = Lazy.force lz

let o11 x =
  let o = object method get = if x > 0 then x else 0 end in
  o#get

let ( +! ) a b = if a > b then a else b
let o12 a b = a +! b
