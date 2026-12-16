let fail message = failwith message

let check condition message = if not condition then fail message

let unwrap = function
  | Ok value -> value
  | Error message -> fail message

let write path contents =
  let output = open_out path in
  Fun.protect (fun () -> output_string output contents) ~finally:(fun () -> close_out output)

let mkdir directory =
  try Unix.mkdir directory 0o755 with Unix.Unix_error (Unix.EEXIST, _, _) -> ()

let remove path = try Sys.remove path with Sys_error _ -> ()

let () =
  let directory = Filename.concat (Filename.get_temp_dir_name ()) "chicomecoatl-book-db-test" in
  mkdir directory;
  let book = Filename.concat directory "book.jsonl" in
  let values = Filename.concat directory "values.jsonl" in
  let db = Filename.concat directory "book.sqlite3" in
  remove db;
  write book
    "{\"id\":\"a\",\"round\":1}\n{\"id\":\"b\",\"round\":2,\"note\":\"it's; DROP TABLE book; --\",\"args\":[1,{\"k\":true}],\"ok\":false,\"x\":1.5,\"gone\":null}\n{\"id\":\"a\",\"round\":3}\n";
  write values "{\"id\":\"a\",\"value\":\"done\"}\n{\"id\":\"zz\",\"value\":\"lost\"}\n{\"id\":\"b\",\"value\":\"half\"}\n";
  unwrap (Book_db.create ~db ~table:"book" ~book ~key:["id"] ~mode:Book_db.Append ());
  check
    (unwrap (Book_db.columns ~db ~table:"book") = ["id"; "round"; "note"; "args"; "ok"; "x"; "gone"])
    "initial columns";
  unwrap (Book_db.add_column ~db ~table:"book" ~name:"status" ~sql_type:"TEXT");
  (* put: "a" is on two Book lines (only the last is current), "zz" on none *)
  let report = unwrap (Book_db.put ~db ~table:"book" ~key:["id"] ~column:"status" ~values) in
  check (report.Book_db.updated_rows = 2) "put: only current rows updated";
  check (report.Book_db.matched = 2) "put: lines matched";
  check (report.Book_db.unmatched = [ (2, ["zz"]) ]) "put: unmatched line and key";
  (match unwrap (Book_db.last_row ~db ~table:"book") with
   | Some row ->
       check (List.assoc "id" row = `String "a") "last row id";
       check (List.assoc "round" row = `Int 3) "last row round";
       check (List.assoc_opt "status" row = Some (`String "done")) "last row: the added column's value"
   | None -> fail "last row is missing");
  (* a column added after the last put is there, null *)
  unwrap (Book_db.add_column ~db ~table:"book" ~name:"count" ~sql_type:"INTEGER");
  (match unwrap (Book_db.last_row ~db ~table:"book") with
   | Some row ->
       check (List.assoc_opt "count" row = Some `Null) "last row: an added column without a value is null";
       check
         (List.map fst row = ["id"; "round"; "status"; "count"])
         "last row: the Book's fields, then the added columns in order"
   | None -> fail "last row is missing");
  (* values of each JSON type are bound as parameters *)
  write values
    "{\"id\":\"b\",\"value\":7}\n{\"id\":\"a\",\"value\":null}\n";
  let report = unwrap (Book_db.put ~db ~table:"book" ~key:["id"] ~column:"count" ~values) in
  check (report.Book_db.updated_rows = 2 && report.Book_db.unmatched = []) "put: an int and a null";
  (match unwrap (Book_db.last_row ~db ~table:"book") with
   | Some row -> check (List.assoc_opt "count" row = Some `Null) "last row: the null put"
   | None -> fail "last row is missing");
  (* a key with a quote and SQL in it is matched as a value *)
  write values "{\"note\":\"it's; DROP TABLE book; --\",\"value\":5}\n";
  let report = unwrap (Book_db.put ~db ~table:"book" ~key:["note"] ~column:"count" ~values) in
  check (report.Book_db.matched = 1 && report.Book_db.updated_rows = 1) "put: a key with a quote";
  (* the Book's own columns are never written over *)
  write values "{\"id\":\"a\",\"value\":99}\n";
  (match Book_db.put ~db ~table:"book" ~key:["id"] ~column:"round" ~values with
   | Ok _ -> fail "put wrote over a Book column"
   | Error _ -> ());
  (match unwrap (Book_db.last_row ~db ~table:"book") with
   | Some row -> check (List.assoc "round" row = `Int 3) "the Book column is unchanged"
   | None -> fail "last row is missing");
  (match Book_db.add_column ~db ~table:"book" ~name:"status" ~sql_type:"TEXT" with
   | Ok () -> fail "duplicate column was accepted"
   | Error message ->
       let needle = "duplicate column name" in
       let n = String.length needle in
       let rec has i = i + n <= String.length message && (String.sub message i n = needle || has (i + 1)) in
       check (has 0) ("duplicate column error: " ^ message));
  (* '#', '?', '%', a blank and non-ASCII letters in the path are part of the
     file name, not a URI fragment, query or escape *)
  let odd = Filename.concat directory "a #b?c%41d 日本" in
  mkdir odd;
  let odd_db = Filename.concat odd "x#y.sqlite3" in
  let truncated = Filename.concat directory "a " in
  remove odd_db;
  remove truncated;
  unwrap (Book_db.create ~db:odd_db ~table:"book" ~book ~key:["id"] ~mode:Book_db.Append ());
  check (Sys.file_exists odd_db) "a database at a path with '#' is where it was asked";
  check (not (Sys.file_exists truncated)) "nothing written at the path cut at '#'";
  check (unwrap (Book_db.columns ~db:odd_db ~table:"book") = ["id"; "round"; "note"; "args"; "ok"; "x"; "gone"]) "columns read back from the odd path";
  (* a second table in the same database, with a key of two columns (as
     crevice's source and name) *)
  let functions = Filename.concat directory "functions.jsonl" in
  write functions
    "{\"source\":\"a.ml\",\"name\":\"f\",\"line\":1}\n{\"source\":\"b.ml\",\"name\":\"f\",\"line\":9}\n{\"source\":\"a.ml\",\"name\":\"g\",\"line\":5}\n";
  unwrap (Book_db.create ~db ~table:"crevice" ~book:functions ~key:["source"; "name"] ~mode:Book_db.Rewrite ());
  check (unwrap (Book_db.columns ~db ~table:"crevice") = ["source"; "name"; "line"]) "second table: columns";
  check
    (List.mem "status" (unwrap (Book_db.columns ~db ~table:"book")))
    "the first table keeps its added column";
  unwrap (Book_db.add_column ~db ~table:"crevice" ~name:"end_line" ~sql_type:"INTEGER");
  write values
    "{\"source\":\"b.ml\",\"name\":\"f\",\"value\":12}\n{\"source\":\"c.ml\",\"name\":\"f\",\"value\":3}\n";
  let report = unwrap (Book_db.put ~db ~table:"crevice" ~key:["source"; "name"] ~column:"end_line" ~values) in
  check (report.Book_db.updated_rows = 1 && report.Book_db.matched = 1) "composite key: only b.ml's f";
  check (report.Book_db.unmatched = [ (2, ["c.ml"; "f"]) ]) "composite key: the unmatched pair";
  (match unwrap (Book_db.last_row ~db ~table:"crevice") with
   | Some row ->
       check (List.assoc "name" row = `String "g") "second table: last row";
       check (List.assoc_opt "end_line" row = Some `Null) "second table: its own added column";
       check (List.assoc_opt "status" row = None) "second table: not the first table's added column"
   | None -> fail "second table: last row is missing");
  (* "line" is crevice's own column; "status" of the book table is not one *)
  write values "{\"source\":\"a.ml\",\"name\":\"f\",\"value\":2}\n";
  (match Book_db.put ~db ~table:"crevice" ~key:["source"; "name"] ~column:"line" ~values with
   | Ok _ -> fail "put wrote over the second table's Book column"
   | Error _ -> ());
  (* names refused *)
  (match Book_db.create ~db ~table:"__book_columns" ~book:functions ~key:["name"] ~mode:Book_db.Rewrite () with
   | Ok () -> fail "a reserved table name was accepted"
   | Error _ -> ());
  (match Book_db.create ~db ~table:"crevice" ~book:functions ~key:["source"; "name"] ~mode:Book_db.Rewrite () with
   | Ok () -> fail "an existing table was replaced"
   | Error _ -> ());
  (match Book_db.put ~db ~table:"crevice" ~key:[] ~column:"end_line" ~values with
   | Ok _ -> fail "an empty key was accepted"
   | Error _ -> ());
  (match Book_db.columns ~db ~table:"nothing" with
   | Ok _ -> fail "columns of a missing table"
   | Error _ -> ());
  (* a key column the table does not have is an error, not "nothing matched"
     (SQLite would read the quoted name as a string) *)
  write values "{\"source\":\"lib/calc.ml\",\"name\":\"f\",\"value\":1}\n";
  (match Book_db.put ~db ~table:"book" ~key:["source"; "name"] ~column:"status" ~values with
   | Ok _ -> fail "a missing key column matched nothing, silently"
   | Error message -> check (message = "no column source in the table book") ("missing key column: " ^ message));
  (match Book_db.put ~db ~table:"book" ~key:["id"] ~column:"nosuch" ~values with
   | Ok _ -> fail "a missing column put was accepted"
   | Error _ -> ());
  (* a deleted id (xipe_totec's tombstone) and an older line are not current *)
  let tombstones = Filename.concat directory "tombstones.jsonl" in
  write tombstones
    "{\"id\":\"p\",\"v\":1}\n{\"id\":\"q\",\"v\":1}\n{\"id\":\"p\",\"v\":2}\n{\"id\":\"q\",\"deleted\":true}\n";
  unwrap (Book_db.create ~db ~table:"marks" ~book:tombstones ~key:["id"] ~mode:Book_db.Append ());
  unwrap (Book_db.add_column ~db ~table:"marks" ~name:"seen" ~sql_type:"INTEGER");
  write values "{\"id\":\"p\",\"value\":1}\n{\"id\":\"q\",\"value\":1}\n";
  let report = unwrap (Book_db.put ~db ~table:"marks" ~key:["id"] ~column:"seen" ~values) in
  check (report.Book_db.updated_rows = 1) "tombstone: only p's last line updated";
  check (report.Book_db.unmatched = [ (2, ["q"]) ]) "tombstone: the deleted id is unmatched";
  (* the key on every line; once each in a rewritten file *)
  write tombstones "{\"id\":\"p\"}\n{\"v\":1}\n";
  (match Book_db.create ~db ~table:"nokey" ~book:tombstones ~key:["id"] ~mode:Book_db.Append () with
   | Ok () -> fail "a line without the key was accepted"
   | Error message -> check (message = "JSONL line 2: missing key column id") ("line without key: " ^ message));
  write tombstones "{\"id\":\"p\"}\n{\"id\":\"p\"}\n";
  (match Book_db.create ~db ~table:"twice" ~book:tombstones ~key:["id"] ~mode:Book_db.Rewrite () with
   | Ok () -> fail "a repeated key in a rewritten file was accepted"
   | Error _ -> ());
  unwrap (Book_db.create ~db ~table:"twice" ~book:tombstones ~key:["id"] ~mode:Book_db.Append ());
  check (Book_db.latest_view "twice" = "__latest__twice") "the view's name";
  (* row_at and last_provenance_line: a row's number is its line in the file
     (blank lines counted); the last line is a tombstone that carries the
     provenance fields too, so only the view tells progress *)
  write tombstones
    ("{\"id\":\"p\",\"v\":1,\"workflow\":\"stub crevice\",\"count\":1}\n\n"
     ^ "{\"id\":\"q\",\"v\":1,\"workflow\":\"stub crevice\",\"count\":1}\n"
     ^ "{\"id\":\"r\",\"v\":1}\n"
     ^ "{\"id\":\"q\",\"deleted\":true,\"workflow\":\"stub crevice\",\"count\":2}\n");
  unwrap (Book_db.create ~db ~table:"progress" ~book:tombstones ~key:["id"] ~mode:Book_db.Append ());
  (match unwrap (Book_db.last_row ~db ~table:"progress") with
   | Some row -> check (List.assoc_opt "deleted" row = Some (`Bool true)) "last_row: the tombstone, as before"
   | None -> fail "last_row: missing");
  check (unwrap (Book_db.last_provenance_line ~db ~table:"progress") = Some 1)
    "last_provenance_line: p's line (q deleted, r without provenance)";
  (match unwrap (Book_db.row_at ~db ~table:"progress" ~line:3) with
   | Some row -> check (List.assoc "id" row = `String "q" && List.assoc "count" row = `Int 1) "row_at: line 3 after a blank line"
   | None -> fail "row_at: line 3 missing");
  check (unwrap (Book_db.row_at ~db ~table:"progress" ~line:2) = None) "row_at: a blank line has no row";
  check (unwrap (Book_db.row_at ~db ~table:"progress" ~line:99) = None) "row_at: past the end";
  (* rowids are line numbers, so the report's line and row_at agree *)
  write values "{\"id\":\"p\",\"value\":1}\n";
  unwrap (Book_db.add_column ~db ~table:"progress" ~name:"seen" ~sql_type:"INTEGER");
  ignore (unwrap (Book_db.put ~db ~table:"progress" ~key:["id"] ~column:"seen" ~values));
  (match unwrap (Book_db.row_at ~db ~table:"progress" ~line:1) with
   | Some row -> check (List.assoc "seen" row = `Int 1) "row_at: with the added column"
   | None -> fail "row_at: line 1 missing");
  (* no provenance columns: an error, not None; columns but no row: None *)
  (match Book_db.last_provenance_line ~db ~table:"marks" with
   | Ok _ -> fail "last_provenance_line on a table without workflow"
   | Error message -> check (message = "no column workflow in the table marks") ("no provenance: " ^ message));
  write tombstones "{\"id\":\"p\",\"workflow\":null,\"count\":null}\n";
  unwrap (Book_db.create ~db ~table:"unrecorded" ~book:tombstones ~key:["id"] ~mode:Book_db.Append ());
  check (unwrap (Book_db.last_provenance_line ~db ~table:"unrecorded") = None) "last_provenance_line: none set";
  (* provenance added at create: every line gets workflow and count *)
  write tombstones "{\"id\":\"p\"}\n{\"id\":\"q\",\"comment\":\"stub\"}\n";
  unwrap (Book_db.create ~provenance:("stub crevice", 2) ~db ~table:"stamped" ~book:tombstones ~key:["id"] ~mode:Book_db.Append ());
  check (unwrap (Book_db.last_provenance_line ~db ~table:"stamped") = Some 2) "provenance: every line stamped";
  (match unwrap (Book_db.row_at ~db ~table:"stamped" ~line:1) with
   | Some row ->
       check (List.assoc "workflow" row = `String "stub crevice" && List.assoc "count" row = `Int 2) "provenance: the values"
   | None -> fail "provenance: line 1 missing");
  write tombstones "{\"id\":\"p\",\"count\":1}\n";
  (match Book_db.create ~provenance:("stub crevice", 1) ~db ~table:"stamped2" ~book:tombstones ~key:["id"] ~mode:Book_db.Append () with
   | Ok () -> fail "a line with its own count was stamped over"
   | Error message -> check (message = "JSONL line 1 already has count, which the executor adds") ("provenance clash: " ^ message));
  (match Book_db.create ~provenance:("stub crevice", 0) ~db ~table:"stamped3" ~book:tombstones ~key:["id"] ~mode:Book_db.Append () with
   | Ok () -> fail "count 0 was accepted"
   | Error _ -> ());
  (match Book_db.last_provenance_line ~db ~table:"nothing" with
   | Ok _ -> fail "last_provenance_line on a missing table"
   | Error _ -> ())
