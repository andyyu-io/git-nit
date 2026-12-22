type t = { mutable shown : string option }

let create () = { shown = None }
let erase = "\r\027[K"

let put text =
  prerr_string text;
  flush stderr

let show t text =
  t.shown <- Some text;
  put (Format.asprintf "%s%s" erase text)

let clear t =
  if Option.is_some t.shown then put erase;
  t.shown <- None

let print_above t line =
  match t.shown with
  | None -> put (Format.asprintf "%s\n" line)
  | Some text -> put (Format.asprintf "%s%s\n%s" erase line text)
