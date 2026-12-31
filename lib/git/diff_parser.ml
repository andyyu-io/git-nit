open Model
open Types

(* [--raw -z] names each file without quoting; the patch after it has
   one section per file, in the same order, from which each file's hunks are
   kept as text. *)

type raw_entry = {
  status : file_status;
  similarity : int option;
  old : file_version option;
  new_ : file_version option;
}

let status_of_letter = function
  | 'A' -> `Added
  | 'D' -> `Deleted
  | 'M' -> `Modified
  | 'R' -> `Renamed
  | 'C' -> `Copied
  | 'T' -> `Type_changed
  | c -> Format.kasprintf failwith "Git.diff: unexpected status %c" c

(* Raw entries, and the patch text that follows them. *)
let rec parse_raw acc = function
  | "" :: patch -> (List.rev acc, String.concat "\000" patch)
  | meta :: rest -> (
      let fields =
        String.strip_prefix ~prefix:":" meta
        |> Option.map (String.split_on_char ' ')
      in
      match fields with
      | Some [ old_mode; new_mode; old_blob; new_blob; status ] ->
          let letter = status.[0] in
          let similarity =
            String.sub status 1 (String.length status - 1) |> int_of_string_opt
          in
          let old_path, new_path, rest =
            match (letter, rest) with
            | ('R' | 'C'), old_path :: new_path :: rest ->
                (old_path, new_path, rest)
            | _, path :: rest -> (path, path, rest)
            | _, [] -> failwith "Git.diff: a raw entry without a path"
          in
          let entry =
            {
              status = status_of_letter letter;
              similarity;
              old =
                File_version.parse ~mode:old_mode ~blob:old_blob
                  (Path.of_string old_path);
              new_ =
                File_version.parse ~mode:new_mode ~blob:new_blob
                  (Path.of_string new_path);
            }
          in
          parse_raw (entry :: acc) rest
      | _ -> Format.kasprintf failwith "Git.diff: a raw entry %S" meta)
  | [] -> (List.rev acc, "")

let starts_with prefix s = String.starts_with ~prefix s

(* A section's header runs up to its first hunk, or says it is binary. *)
let rec changes = function
  | line :: _ when starts_with "Binary files " line -> `Binary
  | line :: _ as lines when starts_with "@@ " line ->
      `Text (String.concat "\n" lines |> Format.asprintf "%s\n")
  | _ :: rest -> changes rest
  | [] -> `Text ""

let rec sections acc current = function
  | line :: rest when starts_with "diff --git " line ->
      let acc =
        match current with Some c -> List.rev c :: acc | None -> acc
      in
      sections acc (Some []) rest
  | line :: rest -> (
      match current with
      | Some c -> sections acc (Some (line :: c)) rest
      | None ->
          Format.kasprintf failwith "Git.diff: text before a section %S" line)
  | [] ->
      List.rev (match current with Some c -> List.rev c :: acc | None -> acc)

let files out =
  let entries, patch = String.split_on_char '\000' out |> parse_raw [] in
  let sections = String.lines patch |> sections [] None in
  if List.length entries <> List.length sections then
    Format.kasprintf failwith "Git.diff: %d files but %d patch sections"
      (List.length entries) (List.length sections);
  List.map2
    (fun (e : raw_entry) section ->
      {
        status = e.status;
        old = e.old;
        new_ = e.new_;
        similarity = e.similarity;
        changes = changes section;
        generated = false;
      })
    entries sections

(* "@@ -12,3 +14 @@ ..."; a missing count is 1. *)
let hunk_span line : Hunk_span.t option =
  let span s =
    match String.split_on_char ',' s with
    | [ start ] -> Some (int_of_string start, 1)
    | [ start; count ] -> Some (int_of_string start, int_of_string count)
    | _ -> None
  in
  match String.split_on_char ' ' line with
  | "@@" :: old :: new_ :: "@@" :: _ -> (
      let after prefix s = Option.bind (String.strip_prefix ~prefix s) span in
      match (after "-" old, after "+" new_) with
      | Some (old_start, old_count), Some (new_start, new_count) ->
          Some { old_start; old_count; new_start; new_count }
      | _ -> None)
  | _ -> None

let hunk_spans out =
  String.lines out
  |> List.filter (String.starts_with ~prefix:"@@ ")
  |> List.map @@ fun line ->
     match hunk_span line with
     | Some span -> span
     | None -> Format.kasprintf failwith "git diff gave a hunk header %S" line

let renames out =
  let rec pairs = function
    | status :: old_path :: new_path :: rest
      when String.starts_with ~prefix:"R" status ->
        (Path.of_string old_path, Path.of_string new_path) :: pairs rest
    | [] | [ "" ] -> []
    | fields ->
        Format.kasprintf failwith "git diff --name-status gave %S"
          (String.concat "\x00" fields)
  in
  String.split_on_char '\000' out |> pairs
