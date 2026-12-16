type error = string

type row = (string * Yojson.Safe.t) list

let raw_json_column = "__book_json"

(* The names of the columns [create] made from a Book, one row a table and a
   name.  Every other column of that table was added by [add_column].  [put]
   writes only those (the Book's own fields are never written over: R4, R30
   of the old record), and [last_row] gives them beside the Book's line. *)
let book_columns_table = "__book_columns"

(* What each table was declared as at [create]: its key (a JSON list of
   column names) and whether its file is appended to or rewritten. *)
let book_tables_table = "__book_tables"

type mode = Append | Rewrite

let mode_name = function Append -> "append" | Rewrite -> "rewrite"

(* The view of a table's current rows: for an appended file the last line of
   each key, and in either mode no line marked [deleted: true] (xipe_totec's
   tombstone, which takes its id out of the Book).  [put] matches against it. *)
let latest_view table = "__latest__" ^ table

(* A table is named by the caller: one database holds the outputs of several
   tools (each a Book-shaped JSONL file), joined by SQL.  Names starting with "__" are this
   module's own; "sqlite_" ones are SQLite's. *)
let check_table table =
  let lower = String.lowercase_ascii table in
  let starts prefix =
    String.length lower >= String.length prefix
    && String.sub lower 0 (String.length prefix) = prefix
  in
  if table = "" || String.contains table '\000' then invalid_arg "a table name must not be empty or contain NUL"
  else if starts "__" || starts "sqlite_" then
    invalid_arg ("the table name " ^ table ^ " is reserved (\"__\" and \"sqlite_\" names)")

let error_of_caqti error = Caqti_error.show error

let protect f =
  try f () with
  | Sys_error message -> Error message
  | Yojson.Json_error message -> Error message
  | Invalid_argument message -> Error message

let absolute_path path =
  if Filename.is_relative path then Filename.concat (Sys.getcwd ()) path else path

(* Built with [Uri.make], not by parsing ["sqlite3://" ^ path]: parsed, a
   '#' or '?' in the path starts a fragment or a query and the rest is
   dropped, so the database went silently to another file.  [Uri.make]
   encodes '#', '?', blanks and non-ASCII letters, which the sqlite3 driver
   decodes; it takes a '%' as already encoded, so a '%' is written "%25"
   first (else "%41" in a name opened "A"). *)
let db_uri path =
  let path = String.concat "%25" (String.split_on_char '%' (absolute_path path)) in
  Uri.make ~scheme:"sqlite3" ~path ()

let with_connection path f =
  try
    match Caqti_blocking.with_connection (db_uri path) f with
    | Ok value -> Ok value
    | Error error -> Error (error_of_caqti error)
  with
  | Invalid_argument message -> Error message

let with_transaction path f =
  with_connection path (fun (module Db : Caqti_blocking.CONNECTION) ->
      match Db.start () with
      | Error error -> Error error
      | Ok () ->
          (match f (module Db : Caqti_blocking.CONNECTION) with
           | Ok value ->
               (match Db.commit () with
                | Ok () -> Ok value
                | Error error -> Error error)
           | Error error ->
               let _ = Db.rollback () in
               Error error))

let exec_sql (module Db : Caqti_blocking.CONNECTION) sql =
  let request =
    Caqti_request.create Caqti_type.unit Caqti_type.unit Caqti_mult.zero
      (fun _ -> Caqti_query.L sql)
  in
  Db.exec request ()

let execute path request params =
  with_connection path (fun (module Db : Caqti_blocking.CONNECTION) ->
      Db.exec request params)

let read_jsonl path =
  try
      let input = open_in path in
      let close () = close_in_noerr input in
      let rec loop line_number rows =
        match input_line input with
        | line ->
            let rows =
              if String.trim line = "" then rows
              else
                match Yojson.Safe.from_string line with
                | `Assoc fields -> (line_number, fields) :: rows
                | _ ->
                    raise
                      (Invalid_argument
                         (Printf.sprintf "JSONL line %d is not an object" line_number))
            in
            loop (line_number + 1) rows
        | exception End_of_file -> List.rev rows
      in
      Ok (Fun.protect (fun () -> loop 1 []) ~finally:close)
  with
  | Sys_error message -> Error message
  | Yojson.Json_error message -> Error message
  | Invalid_argument message -> Error message

let deduplicate_fields fields =
  List.fold_left
    (fun result (name, value) ->
      let result = List.remove_assoc name result in
      result @ [name, value])
    [] fields

let field_names rows =
  List.fold_left
    (fun names (_, fields) ->
      List.fold_left
        (fun names (name, _) -> if List.mem name names then names else names @ [name])
        names fields)
    [] rows

type affinity = Text | Integer | Real

let affinity_of_json = function
  | `Int _ | `Intlit _ | `Bool _ -> Integer
  | `Float _ -> Real
  | `Null | `String _ | `Assoc _ | `List _ -> Text

let merge_affinity left right =
  match left, right with
  | Text, _ | _, Text -> Text
  | Real, _ | _, Real -> Real
  | Integer, Integer -> Integer

let inferred_affinities rows names =
  List.map
    (fun name ->
      let affinity =
        List.fold_left
          (fun current (_, fields) ->
            match List.assoc_opt name fields with
            | None | Some `Null -> current
            | Some value ->
                let next = affinity_of_json value in
                Some
                  (match current with
                   | None -> next
                   | Some current -> merge_affinity current next))
          None rows
      in
      name, Option.value affinity ~default:Text)
    names

let sql_type = function
  | Text -> "TEXT"
  | Integer -> "INTEGER"
  | Real -> "REAL"

let quote_identifier identifier =
  if identifier = "" || String.contains identifier '\000' then
    invalid_arg "SQLite identifier must not be empty or contain NUL"
  else
    "\"" ^ String.concat "\"\"" (String.split_on_char '"' identifier) ^ "\""

let ensure_user_column name =
  if name = raw_json_column then
    invalid_arg (raw_json_column ^ " is reserved for the original JSON line")

let create_table_sql table affinities =
  let fields =
    (quote_identifier raw_json_column ^ " TEXT NOT NULL")
    :: List.map
         (fun (name, affinity) -> quote_identifier name ^ " " ^ sql_type affinity)
         affinities
  in
  "CREATE TABLE " ^ quote_identifier table ^ " (" ^ String.concat ", " fields ^ ")"

let json_to_string value = Yojson.Safe.to_string value

(* A value bound as a parameter (never written into the SQL text), with the
   caqti type it is bound as.  Values of several types are joined into one
   parameter with [both], in the order of the '?' they fill. *)
type bound = Bound : 'a Caqti_type.t * 'a -> bound

let no_parameters = Bound (Caqti_type.unit, ())

let both (Bound (left_type, left)) (Bound (right_type, right)) =
  Bound (Caqti_type.t2 left_type right_type, (left, right))

let all_bound values = List.fold_left both no_parameters values

let bound_of_json = function
  | `Null -> Bound (Caqti_type.(option string), None)
  | `Int value -> Bound (Caqti_type.int, value)
  | `Intlit value -> Bound (Caqti_type.string, value)
  | `Float value -> Bound (Caqti_type.float, value)
  | `Bool value -> Bound (Caqti_type.int, if value then 1 else 0)
  | `String value -> Bound (Caqti_type.string, value)
  | (`Assoc _ | `List _) as value -> Bound (Caqti_type.string, json_to_string value)

let bound_string value = Bound (Caqti_type.string, value)

let placeholders count = String.concat ", " (List.init count (fun _ -> "?"))

(* The SQL differs by column names, so each request is used once (not kept in
   the driver's cache of prepared statements). *)
let exec_bound (module Db : Caqti_blocking.CONNECTION) sql (Bound (param_type, params)) =
  Db.exec Caqti_request.Infix.((param_type ->. Caqti_type.unit) ~oneshot:true sql) params

let exec_bound_counted (module Db : Caqti_blocking.CONNECTION) sql (Bound (param_type, params)) =
  match
    Db.exec_with_affected_count
      Caqti_request.Infix.((param_type ->. Caqti_type.unit) ~oneshot:true sql)
      params
  with
  | Ok count -> Ok count
  | Error (#Caqti_error.t as error) -> Error error
  | Error `Unsupported ->
      (* the sqlite3 driver always counts; never reached there.  Raised, the
         transaction is not committed: the connection closes without it. *)
      invalid_arg "this database driver does not count the rows an UPDATE changed"

let key_to_string = function
  | `String value -> Some value
  | `Int value -> Some (string_of_int value)
  | `Intlit value -> Some value
  | `Float value -> Some (Printf.sprintf "%.17g" value)
  | `Bool true -> Some "1"
  | `Bool false -> Some "0"
  | `Null | `Assoc _ | `List _ -> None

(* One INSERT a Book line: its JSON as read, and each field in its column.
   Its rowid is its line number in the file (blank lines counted), so a row
   is found again by the same number [put] reports and an editor shows. *)
let insert_line (module Db : Caqti_blocking.CONNECTION) ~table ~line fields =
  let names = raw_json_column :: List.map fst fields in
  let sql =
    "INSERT INTO " ^ quote_identifier table ^ " (rowid, "
    ^ String.concat ", " (List.map quote_identifier names)
    ^ ") VALUES (" ^ placeholders (1 + List.length names) ^ ")"
  in
  let params =
    all_bound
      (Bound (Caqti_type.int, line)
       :: bound_string (Yojson.Safe.to_string (`Assoc fields))
       :: List.map (fun (_, value) -> bound_of_json value) fields)
  in
  exec_bound (module Db : Caqti_blocking.CONNECTION) sql params

let record_book_columns (module Db : Caqti_blocking.CONNECTION) ~table names =
  match
    exec_sql (module Db : Caqti_blocking.CONNECTION)
      ("CREATE TABLE IF NOT EXISTS " ^ quote_identifier book_columns_table
       ^ " (table_name TEXT NOT NULL, name TEXT NOT NULL, PRIMARY KEY (table_name, name))")
  with
  | Error error -> Error error
  | Ok () ->
      let sql =
        "INSERT INTO " ^ quote_identifier book_columns_table ^ " (table_name, name) VALUES (?, ?)"
      in
      let rec loop = function
        | [] -> Ok ()
        | name :: rest ->
            (match
               exec_bound (module Db : Caqti_blocking.CONNECTION) sql
                 (both (bound_string table) (bound_string name))
             with
             | Ok () -> loop rest
             | Error error -> Error error)
      in
      loop names

let check_key key =
  if key = [] then invalid_arg "the key must name at least one column";
  List.iter ensure_user_column key;
  List.iteri
    (fun i name ->
      if List.mem name (List.filteri (fun j _ -> j < i) key) then
        invalid_arg ("the key names " ^ name ^ " twice"))
    key

(* The key's values of one line, as strings; a missing or non-scalar one is
   an error naming the line. *)
let key_values_of ~line key fields =
  List.map
    (fun name ->
      match List.assoc_opt name fields with
      | None | Some `Null -> invalid_arg (Printf.sprintf "JSONL line %d: missing key column %s" line name)
      | Some value ->
          (match key_to_string value with
           | Some value -> value
           | None ->
               invalid_arg (Printf.sprintf "JSONL line %d: the key column %s must be a scalar" line name)))
    key

let create_view_sql ~table ~key ~mode ~has_deleted =
  let latest =
    match mode with
    | Rewrite -> []
    | Append ->
        [ "rowid IN (SELECT max(rowid) FROM " ^ quote_identifier table ^ " GROUP BY "
          ^ String.concat ", " (List.map quote_identifier key) ^ ")" ]
  in
  let live = if has_deleted then [ "coalesce(" ^ quote_identifier "deleted" ^ ", 0) <> 1" ] else [] in
  let where = match latest @ live with [] -> "" | conditions -> " WHERE " ^ String.concat " AND " conditions in
  "CREATE VIEW " ^ quote_identifier (latest_view table) ^ " AS SELECT rowid AS \"__rowid\", * FROM "
  ^ quote_identifier table ^ where

let record_table (module Db : Caqti_blocking.CONNECTION) ~table ~key ~mode =
  match
    exec_sql (module Db : Caqti_blocking.CONNECTION)
      ("CREATE TABLE IF NOT EXISTS " ^ quote_identifier book_tables_table
       ^ " (table_name TEXT PRIMARY KEY NOT NULL, key TEXT NOT NULL, mode TEXT NOT NULL)")
  with
  | Error error -> Error error
  | Ok () ->
      exec_bound (module Db : Caqti_blocking.CONNECTION)
        ("INSERT INTO " ^ quote_identifier book_tables_table ^ " (table_name, key, mode) VALUES (?, ?, ?)")
        (all_bound
           [ bound_string table;
             bound_string (Yojson.Safe.to_string (`List (List.map (fun name -> `String name) key)));
             bound_string (mode_name mode) ])

(* The provenance fields the executor adds to every line of a tool's output:
   the tool's name and which run of it.  A line that has either already is
   refused: the tool (or a stub, which writes only [comment]) never writes
   them, so one there would be overwritten or stand for another run. *)
let with_provenance ~provenance rows =
  match provenance with
  | None -> rows
  | Some (workflow, count) ->
      if String.trim workflow = "" then invalid_arg "the provenance's workflow must not be empty";
      if count < 1 then invalid_arg "the provenance's count starts at 1";
      List.map
        (fun (line, fields) ->
          List.iter
            (fun name ->
              if List.mem_assoc name fields then
                invalid_arg (Printf.sprintf "JSONL line %d already has %s, which the executor adds" line name))
            [ "workflow"; "count" ];
          line, fields @ [ ("workflow", `String workflow); ("count", `Int count) ])
        rows

let create ?provenance ~db ~table ~book ~key ~mode () =
  match read_jsonl book with
  | Error error -> Error error
  | Ok rows ->
      protect (fun () ->
          check_table table;
          check_key key;
          let rows = List.map (fun (line, fields) -> line, deduplicate_fields fields) rows in
          let rows = with_provenance ~provenance rows in
          let names = field_names rows in
          List.iter ensure_user_column names;
          (* every line has the key; a rewritten file has each key once *)
          let seen = Hashtbl.create 64 in
          List.iter
            (fun (line, fields) ->
              let values = key_values_of ~line key fields in
              if mode = Rewrite then begin
                (match Hashtbl.find_opt seen values with
                 | Some first ->
                     invalid_arg
                       (Printf.sprintf "JSONL line %d: the key (%s) is on line %d too, in a rewritten file" line
                          (String.concat ", " values) first)
                 | None -> ());
                Hashtbl.replace seen values line
              end)
            rows;
          let affinities = inferred_affinities rows names in
          with_transaction db (fun (module Db : Caqti_blocking.CONNECTION) ->
              let ( let* ) = Result.bind in
              let* () = exec_sql (module Db : Caqti_blocking.CONNECTION) (create_table_sql table affinities) in
              let* () = record_book_columns (module Db : Caqti_blocking.CONNECTION) ~table names in
              let* () = record_table (module Db : Caqti_blocking.CONNECTION) ~table ~key ~mode in
              let* () =
                exec_sql (module Db : Caqti_blocking.CONNECTION)
                  (create_view_sql ~table ~key ~mode ~has_deleted:(List.mem "deleted" names))
              in
              let rec insert = function
                | [] -> Ok ()
                | (line, fields) :: rest ->
                    let* () = insert_line (module Db : Caqti_blocking.CONNECTION) ~table ~line fields in
                    insert rest
              in
              insert rows))

let valid_sql_type sql_type =
  match String.uppercase_ascii (String.trim sql_type) with
  | "TEXT" | "INTEGER" | "INT" | "REAL" | "BLOB" | "NUMERIC" | "BOOLEAN" -> true
  | _ -> false

let add_column ~db ~table ~name ~sql_type =
  protect (fun () ->
      check_table table;
      ensure_user_column name;
      if not (valid_sql_type sql_type) then invalid_arg "invalid SQLite type name";
      let sql =
        "ALTER TABLE " ^ quote_identifier table ^ " ADD COLUMN " ^ quote_identifier name
        ^ " " ^ sql_type
      in
      execute db (Caqti_request.Infix.((Caqti_type.unit ->. Caqti_type.unit) sql)) ())

let value_for_column column fields =
  match List.assoc_opt column fields with
  | Some value -> Some value
  | None -> List.assoc_opt "value" fields

type put_report = {
  updated_rows : int;
  matched : int;
  unmatched : (int * string list) list;
}

let book_column_names (module Db : Caqti_blocking.CONNECTION) ~table =
  Db.collect_list
    Caqti_request.Infix.
      ((Caqti_type.string ->* Caqti_type.string) ~oneshot:true
         ("SELECT name FROM " ^ quote_identifier book_columns_table ^ " WHERE table_name = ?"))
    table

let table_columns (module Db : Caqti_blocking.CONNECTION) ~table =
  Db.collect_list
    Caqti_request.Infix.((Caqti_type.string ->* Caqti_type.string) "SELECT name FROM pragma_table_info(?)")
    table

(* Returns how many rows the update changed: only the table's current rows
   (its view) are matched.  [key] is the key's columns, [key_values] their
   values in the same order. *)
let update_value (module Db : Caqti_blocking.CONNECTION) ~table ~key ~column value key_values =
  let sql =
    "UPDATE " ^ quote_identifier table ^ " SET " ^ quote_identifier column
    ^ " = ? WHERE rowid IN (SELECT \"__rowid\" FROM " ^ quote_identifier (latest_view table) ^ " WHERE "
    ^ String.concat " AND " (List.map (fun name -> quote_identifier name ^ " = ?") key)
    ^ ")"
  in
  exec_bound_counted (module Db : Caqti_blocking.CONNECTION) sql
    (all_bound (bound_of_json value :: List.map bound_string key_values))

let put ~db ~table ~key ~column ~values =
  match read_jsonl values with
  | Error error -> Error error
  | Ok rows ->
      protect (fun () ->
          check_table table;
          check_key key;
          ensure_user_column column;
          if List.mem column key then invalid_arg (column ^ " is both the key and the column put");
          with_transaction db (fun (module Db : Caqti_blocking.CONNECTION) ->
              match table_columns (module Db : Caqti_blocking.CONNECTION) ~table with
              | Error error -> Error error
              | Ok [] -> invalid_arg ("no table " ^ table)
              | Ok existing ->
              (* SQLite reads a double-quoted name that is no column as a
                 string, so a missing key column would match nothing, silently *)
              (match List.find_opt (fun name -> not (List.mem name existing)) (column :: key) with
               | Some name -> invalid_arg ("no column " ^ name ^ " in the table " ^ table)
               | None -> ());
              match book_column_names (module Db : Caqti_blocking.CONNECTION) ~table with
              | Error error -> Error error
              | Ok book_columns ->
              if List.mem column book_columns then
                invalid_arg
                  (column ^ " is one of the Book's own columns, which are never written over: add a column")
              else
              let rec loop report = function
                | [] ->
                    Ok { report with unmatched = List.rev report.unmatched }
                | (line, fields) :: rest ->
                    let key_values = key_values_of ~line key fields in
                    let value =
                      match value_for_column column fields with
                      | Some value -> value
                      | None -> invalid_arg (Printf.sprintf "JSONL line %d: missing value column %s" line column)
                    in
                    (match update_value (module Db : Caqti_blocking.CONNECTION) ~table ~key ~column value key_values with
                     | Error error -> Error error
                     | Ok 0 -> loop { report with unmatched = (line, key_values) :: report.unmatched } rest
                     | Ok count ->
                         loop
                           { report with
                             updated_rows = report.updated_rows + count;
                             matched = report.matched + 1 }
                           rest)
              in
              loop
                { updated_rows = 0; matched = 0; unmatched = [] }
                (List.map (fun (line, fields) -> line, deduplicate_fields fields) rows)))

let columns ~db ~table =
  let request =
    Caqti_request.Infix.
      ((Caqti_type.string ->* Caqti_type.string)
       "SELECT name FROM pragma_table_info(?) ORDER BY cid")
  in
  match check_table table with
  | exception Invalid_argument message -> Error message
  | () ->
      (match
         with_connection db (fun (module Db : Caqti_blocking.CONNECTION) ->
             Db.collect_list request table)
       with
       | Error error -> Error error
       | Ok [] -> Error ("no table " ^ table)
       | Ok names -> Ok (List.filter (fun name -> name <> raw_json_column) names))

(* One row of [table] chosen by [where] (SQL after FROM, with its own
   parameter): the Book's line as read, then every added column in schema
   order (null when no value was put).  An added column comes back as SQLite
   holds it: a number, a string, or null (a JSON object or list that was put
   is a string). *)
let select_row ~db ~table ~where (Bound (where_type, where_params)) =
  let added_columns_sql =
    "SELECT name FROM pragma_table_info(?) WHERE name <> ? AND name NOT IN (SELECT name FROM "
    ^ quote_identifier book_columns_table ^ " WHERE table_name = ?) ORDER BY cid"
  in
  let result =
    match check_table table with
    | exception Invalid_argument message -> Error message
    | () ->
    with_connection db (fun (module Db : Caqti_blocking.CONNECTION) ->
        match
          Db.collect_list
            Caqti_request.Infix.
              ((Caqti_type.(t3 string string string) ->* Caqti_type.string) added_columns_sql)
            (table, raw_json_column, table)
        with
        | Error error -> Error error
        | Ok added ->
            let object_sql =
              (* json_object(?, "a", ?, "b", …): the names bound, the columns named *)
              "json_object("
              ^ String.concat ", " (List.map (fun name -> "?, " ^ quote_identifier name) added)
              ^ ")"
            in
            let sql =
              "SELECT " ^ quote_identifier raw_json_column ^ ", " ^ object_sql ^ " FROM "
              ^ quote_identifier table ^ " " ^ where
            in
            match both (all_bound (List.map bound_string added)) (Bound (where_type, where_params)) with
            | Bound (param_type, params) ->
                Db.find_opt
                  Caqti_request.Infix.
                    ((param_type ->? Caqti_type.(t2 string string)) ~oneshot:true sql)
                  params)
  in
  match result with
  | Error error -> Error error
  | Ok None -> Ok None
  | Ok (Some (json, added)) ->
      protect (fun () ->
          match Yojson.Safe.from_string json, Yojson.Safe.from_string added with
          | `Assoc row, `Assoc added -> Ok (Some (row @ added))
          | _ -> Error "the stored Book line is not a JSON object")

let last_row ~db ~table = select_row ~db ~table ~where:"ORDER BY rowid DESC LIMIT 1" no_parameters

let row_at ~db ~table ~line =
  select_row ~db ~table ~where:"WHERE rowid = ?" (Bound (Caqti_type.int, line))

let provenance_columns = [ "workflow"; "count" ]

(* Counted in the view, not the table: come adds the provenance fields to
   every line of a tool's output, a tombstone's too, so the last line with
   them may be one that deletes.  A table without the columns is an error,
   not "none": a Book that never got them would otherwise pass silently. *)
let last_provenance_line ~db ~table =
  match check_table table with
  | exception Invalid_argument message -> Error message
  | () ->
      protect (fun () ->
          with_connection db (fun (module Db : Caqti_blocking.CONNECTION) ->
              match table_columns (module Db : Caqti_blocking.CONNECTION) ~table with
              | Error error -> Error error
              | Ok [] -> invalid_arg ("no table " ^ table)
              | Ok existing ->
                  (match List.find_opt (fun name -> not (List.mem name existing)) provenance_columns with
                   | Some name -> invalid_arg ("no column " ^ name ^ " in the table " ^ table)
                   | None -> ());
                  let sql =
                    "SELECT max(\"__rowid\") FROM " ^ quote_identifier (latest_view table) ^ " WHERE "
                    ^ String.concat " AND "
                        (List.map (fun name -> quote_identifier name ^ " IS NOT NULL") provenance_columns)
                  in
                  Db.find
                    Caqti_request.Infix.((Caqti_type.unit ->! Caqti_type.(option int)) ~oneshot:true sql)
                    ()))
