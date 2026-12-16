(* come-db: book_db from the command line, for come's commands to call.
   One subcommand an operation; results as JSON on stdout, errors on stderr
   with exit 1.  A key of several columns is written comma-separated. *)

let usage =
  {|usage:
  come_db create DB TABLE BOOK KEY[,KEY...] append|rewrite [WORKFLOW COUNT]
  come_db columns DB TABLE
  come_db last-row DB TABLE
  come_db row-at DB TABLE LINE
  come_db last-provenance-line DB TABLE
  come_db add-column DB TABLE NAME SQL_TYPE
  come_db put DB TABLE KEY[,KEY...] COLUMN VALUES|}

let fail msg =
  prerr_endline ("come_db: " ^ msg);
  exit 1

let keys s = String.split_on_char ',' s |> List.filter (fun k -> k <> "")

let mode = function
  | "append" -> Book_db.Append
  | "rewrite" -> Book_db.Rewrite
  | m -> fail ("mode must be append or rewrite, not " ^ m)

let print json = print_endline (Yojson.Safe.to_string json)

let ok = function Ok v -> v | Error e -> fail e

let () =
  match List.tl (Array.to_list Sys.argv) with
  | "create" :: db :: table :: book :: key :: m :: provenance ->
      let provenance =
        match provenance with
        | [] -> None
        | [ workflow; count ] -> (
            match int_of_string_opt count with
            | Some count -> Some (workflow, count)
            | None -> fail ("COUNT must be a number, not " ^ count))
        | _ -> fail usage
      in
      ok (Book_db.create ?provenance ~db ~table ~book ~key:(keys key) ~mode:(mode m) ());
      print (`Assoc [ ("table", `String table); ("view", `String (Book_db.latest_view table)) ])
  | [ "columns"; db; table ] ->
      print (`List (List.map (fun c -> `String c) (ok (Book_db.columns ~db ~table))))
  | [ "last-row"; db; table ] -> (
      match ok (Book_db.last_row ~db ~table) with
      | None -> print `Null
      | Some row -> print (`Assoc row))
  | [ "row-at"; db; table; line ] -> (
      let line = match int_of_string_opt line with Some n -> n | None -> fail ("LINE must be a number, not " ^ line) in
      match ok (Book_db.row_at ~db ~table ~line) with
      | None -> print `Null
      | Some row -> print (`Assoc row))
  | [ "last-provenance-line"; db; table ] -> (
      match ok (Book_db.last_provenance_line ~db ~table) with
      | None -> print `Null
      | Some line -> print (`Int line))
  | [ "add-column"; db; table; name; sql_type ] ->
      ok (Book_db.add_column ~db ~table ~name ~sql_type);
      print (`Assoc [ ("table", `String table); ("added", `String name) ])
  | [ "put"; db; table; key; column; values ] ->
      let r = ok (Book_db.put ~db ~table ~key:(keys key) ~column ~values) in
      print
        (`Assoc
          [
            ("updated_rows", `Int r.updated_rows);
            ("matched", `Int r.matched);
            ( "unmatched",
              `List
                (List.map
                   (fun (line, ks) ->
                     `Assoc [ ("line", `Int line); ("key", `List (List.map (fun k -> `String k) ks)) ])
                   r.unmatched) );
          ])
  | _ -> fail usage
