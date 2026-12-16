(** A small synchronous SQLite store for Book-shaped JSONL files (one JSON
    object a line, a key of one or more fields): one database holds several
    tables, one a tool's output, named by the caller.  Table names starting
    with "__" (this module's own) or "sqlite_" are refused. *)

type error = string

type row = (string * Yojson.Safe.t) list

(** How a tool writes its file: appended to (as xipe_totec's Book: the last
    line of a key is its value) or rewritten whole (as seeding's table). *)
type mode = Append | Rewrite

(** The name of [table]'s view of its current rows: for [Append] the last
    line of each key, and in either mode no line marked [deleted: true]
    (xipe_totec's tombstone).  Its columns are ["__rowid"] (the table's
    rowid: the line's number in the file) and the table's own, added ones
    included.  For joins in SQL. *)
val latest_view : string -> string

(** [create ~db ~table ~book ~key ~mode] creates [table] and copies every
    JSON object from [book] into it, each field in its column and the line as
    read in [__book_json].  [key] names the key's columns (one or more) and
    [mode] how the file is written; both are recorded (table
    [__book_tables]), and the view [latest_view table] is made.  Every line
    must have the key (scalars); in a [Rewrite] file each key once.  The
    names of the columns made from the Book (its own) are kept in the table
    [__book_columns] with the table's name.  Existing tables are not
    replaced.  Values are bound as parameters, never written into the SQL
    text.  With [~provenance:(workflow, count)] (the executor importing a
    tool's output) every line gets the fields [workflow] (the tool's name,
    e.g. ["stub crevice"]) and [count] (which run of it, from 1); a line that
    has either already is an error. *)
val create :
  ?provenance:string * int ->
  db:string -> table:string -> book:string -> key:string list -> mode:mode -> unit -> (unit, error) result

(** [add_column ~db ~table ~name ~sql_type] adds one column to [table].
    [sql_type] is a SQLite type name such as ["TEXT"] or ["INTEGER"].
    The SQL intentionally does not use [IF NOT EXISTS], so SQLite reports a
    duplicate column as an error. *)
val add_column : db:string -> table:string -> name:string -> sql_type:string -> (unit, error) result

(** What [put] did.  [updated_rows] counts rows changed (only current rows:
    one a key when [put]'s key is the table's own); [matched] counts JSONL lines
    whose key was found; [unmatched] lists, in file order, the JSONL line
    number and the key's values (in the order of [key]) of every line whose
    key matched no current row (an older line of a key, a deleted id or no
    line at all).  An unmatched key is not an error: the caller decides what
    it means. *)
type put_report = {
  updated_rows : int;
  matched : int;
  unmatched : (int * string list) list;
}

(** [put ~db ~table ~key ~column ~values] reads objects from [values].  [key]
    names the key's columns: one, or several that together are the key (as
    crevice's [source] and [name]).  Each object must have every column of
    [key] (scalars) and either [column] or ["value"].  A row matches when all
    the key's columns are equal, among the table's current rows (its view:
    not an older line of the key, not a deleted id).  [column] and every
    column of [key] must be in the table (an error otherwise).  Matching
    rows receive the value in [column]; older lines of a key keep theirs.  [column]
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
    string).  [None] for an empty table.  The line a tombstone too, when it
    was the last: for the last line that tells progress, see
    [last_provenance_line]. *)
val last_row : db:string -> table:string -> (row option, error) result

(** [row_at ~db ~table ~line] returns the row read from line [line] of the
    file (counted from 1, blank lines counted: a row's rowid is its line
    number), in the same shape as [last_row], whether or not it is a current
    row.  [None] when no row came from that line. *)
val row_at : db:string -> table:string -> line:int -> (row option, error) result

(** [last_provenance_line ~db ~table] returns the line number of the last
    current row (in [latest_view table]: no older line of a key, no deleted
    line) whose provenance fields [workflow] and [count] are both set, for
    [row_at].  An error when the table lacks either column; [None] when no
    current row has both. *)
val last_provenance_line : db:string -> table:string -> (int option, error) result
