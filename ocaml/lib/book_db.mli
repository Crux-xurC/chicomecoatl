(** A small synchronous SQLite store for Book-shaped JSONL files (one JSON
    object a line, a key of one or more fields): one database holds several
    tables, one a tool's output, named by the caller.  Table names starting with "__" (this module's own) or
    "sqlite_" are refused. *)

type error = string

type row = (string * Yojson.Safe.t) list

(** [create ~db ~table ~book] creates [table] and copies every JSON object
    from [book] into it, each field in its column and the line as read in
    [__book_json].  The names of these columns (the Book's own) are kept in
    the table [__book_columns] with the table's name.  Existing tables are not replaced.  Values are
    bound as parameters, never written into the SQL text. *)
val create : db:string -> table:string -> book:string -> (unit, error) result

(** [add_column ~db ~table ~name ~sql_type] adds one column to [table].
    [sql_type] is a SQLite type name such as ["TEXT"] or ["INTEGER"].
    The SQL intentionally does not use [IF NOT EXISTS], so SQLite reports a
    duplicate column as an error. *)
val add_column : db:string -> table:string -> name:string -> sql_type:string -> (unit, error) result

(** What [put] did.  [updated_rows] counts Book rows changed (a key appears on
    as many rows as the Book has lines for it); [matched] counts JSONL lines
    whose key was found; [unmatched] lists, in file order, the JSONL line
    number and the key's values (in the order of [key]) of every line whose
    key matched no Book row.  An
    unmatched key is not an error: the caller decides what it means. *)
type put_report = {
  updated_rows : int;
  matched : int;
  unmatched : (int * string list) list;
}

(** [put ~db ~table ~key ~column ~values] reads objects from [values].  [key]
    names the key's columns: one, or several that together are the key (as
    crevice's [source] and [name]).  Each object must have every column of
    [key] (scalars) and either [column] or ["value"].  A row matches when all
    the key's columns are equal.  Matching
    Book rows receive the value in [column].  All rows with the same key are
    updated, which preserves the append-only Book representation.  [column]
    must be one [add_column] added: a column of the Book's own is refused
    (the Book's fields are never written over).  Values and keys are bound as
    parameters. *)
val put :
  db:string ->
  table:string ->
  key:string list ->
  column:string ->
  values:string ->
  (put_report, error) result

(** Returns the columns of [table] in schema order (the Book's, then the
    added ones), or an error when there is no such table. *)
val columns : db:string -> table:string -> (string list, error) result

(** Returns the last inserted Book line: its fields as read from the Book,
    then every column [add_column] added, in schema order ([`Null] where no
    value was put).  An added column comes back as SQLite holds it: a number,
    a string or null (a JSON object or list that was put comes back as a
    string).  [None] for an empty table. *)
val last_row : db:string -> table:string -> (row option, error) result
