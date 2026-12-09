(* A'5-2: combinations -- state across rows, and top-level effects *)

let state = ref 0
let () = state := 100
let k1 x = !state + x

module Counter (X : sig end) = struct
  let c = ref 0
  let next () = incr c; !c
end

module C1 = Counter (struct end)

let k2 () = C1.next ()

let k4 = Ctrl.q24 ~scale:3

let lzx = lazy (failwith "once")
let k5 () = try Lazy.force lzx with Failure _ -> (try Lazy.force lzx with Failure _ -> 1 | Lazy.Undefined -> 2)
