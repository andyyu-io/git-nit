(* A repository with a base branch [main] and a branch [feature] that changes
   a.txt, checked out. *)

let sh dir cmd =
  let full =
    Format.asprintf
      "cd %s && GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
       GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t \
       GIT_COMMITTER_EMAIL=t@t %s > /dev/null 2>&1"
      (Filename.quote dir) cmd
  in
  if Sys.command full <> 0 then Alcotest.failf "setup failed: %s" cmd

let write dir path text =
  Out_channel.with_open_text (Filename.concat dir path) (fun oc ->
      output_string oc text)

let with_repo f =
  let dir = Filename.temp_dir "git-nit-test" "" in
  Fun.protect
    ~finally:(fun () ->
      ignore (Sys.command (Format.asprintf "rm -rf %s" (Filename.quote dir))))
    (fun () ->
      sh dir "git init -q -b main";
      write dir "a.txt" {|one
two
three
|};
      write dir "b.txt" {|bee
|};
      sh dir "git add -A && git commit -q -m base";
      sh dir "git checkout -q -b feature";
      write dir "a.txt" {|one
two changed
three
four
|};
      sh dir "git commit -q -am change";
      f dir)

(* A field of a JSON object, written as JSON. *)
let field name fields =
  match List.assoc_opt name fields with
  | Some v -> Yojson.Safe.to_string v
  | None -> Alcotest.failf "no field %s" name

let json_object text =
  match Yojson.Safe.from_string text with
  | `Assoc fields -> fields
  | _ -> Alcotest.failf "expected a JSON object, got %s" text
