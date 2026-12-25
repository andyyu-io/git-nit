open Model
open Types

let head_ref n = Format.asprintf "refs/pull/%d/head" n

(* The repository in a pull request's URL,
   [https://github.com/OWNER/NAME/pull/N]. *)
let repository_of_url url =
  match String.split_on_char '/' url |> List.rev with
  | _ :: "pull" :: name :: owner :: _ ->
      Repository_path.of_string (Format.asprintf "%s/%s" owner name)
  | _ -> Format.kasprintf failwith "gh gave a pull request the URL %s" url

let details_of_json json : Provider.details =
  let open Yojson.Safe.Util in
  let text name json = json |> member name |> to_string in
  let author = member "author" json in
  let url = text "url" json in
  {
    pull_request =
      { forge = `Github; url; number = json |> member "number" |> to_int };
    repository = repository_of_url url;
    title = text "title" json;
    body = text "body" json;
    author =
      {
        name = Author.of_string (text "login" author);
        kind =
          (match author |> member "is_bot" |> to_bool_option with
          | Some true -> `Agent
          | Some false | None -> `Person);
      };
    base = text "baseRefName" json;
  }

let pull_request proc ~dir n =
  Provider.run_in proc ~dir
    [
      "gh";
      "pr";
      "view";
      string_of_int n;
      "--json";
      "number,url,title,body,author,baseRefName";
    ]
  |> Yojson.Safe.from_string |> details_of_json
