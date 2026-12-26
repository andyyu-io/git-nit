open Model
open Storage
open Types

(* A fence longer than any run of backticks in the text. *)
let fence text =
  let longest, _ =
    String.fold_left
      (fun (longest, run) c ->
        let run = if c = '`' then run + 1 else 0 in
        (max longest run, run))
      (0, 0) text
  in
  String.make (max 3 (longest + 1)) '`'

(* No lines at all is an empty block, which removes the lines it is on. *)
let suggested = function
  | "" -> ""
  | lines when String.ends_with ~suffix:"\n" lines -> lines
  | lines -> Format.asprintf "%s\n" lines

let with_suggestion ~body = function
  | None -> body
  | Some lines ->
      let fence = fence lines in
      Format.asprintf {|%s

%ssuggestion
%s%s|} body fence (suggested lines)
        fence

let text : Store.Drafts.action -> string option = function
  | `Start_thread { thread = { body; suggestion; _ }; quoted = _ }
  | `Reply { body; suggestion; thread = _ } ->
      Some (with_suggestion ~body suggestion)
  | `Set_state { body; _ } -> body

let clear_entry tx rid ~author (sent : Store.Forge_drafts.entry) =
  Store.Drafts.find tx rid ~author sent.id
  |> Option.iter @@ fun (e : Store.Drafts.row) ->
     if Option.equal String.equal (text e.action) (Some sent.text) then
       match e.action with
       | `Start_thread _ | `Reply _ ->
           ignore (Store.Drafts.delete tx rid ~author e.id : bool)
       | `Set_state _ -> Store.Drafts.clear_text tx rid ~author e.id

let clear tx rid ~author =
  Store.Forge_drafts.entries tx rid ~author
  |> List.iter (clear_entry tx rid ~author)

let settle tx rid (contents : Forge.Provider.contents) =
  let is_published id =
    contents.reviews
    |> List.exists @@ fun (r : Forge.Provider.review) ->
       Forge_review_id.equal r.id id
  in
  Store.Forge_drafts.all tx rid
  |> List.iter @@ fun (d : Store.Forge_drafts.row) ->
     match d with
     | { forge_id = Some id; published_at = None; author; _ }
       when is_published id ->
         clear tx rid ~author;
         Store.Forge_drafts.set_published tx rid ~author (Time.now ())
     | { forge_id = Some _ | None; _ } -> ()
