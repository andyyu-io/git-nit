open Response

let media_of_path path =
  match Filename.extension path with
  | ".html" -> Html
  | ".js" -> Javascript
  | ".css" -> Css
  | ".svg" -> Svg
  | ".wasm" -> Wasm
  | ".json" -> Json
  | _ -> Binary

let index () =
  match Assets.read "index.html" with
  | Some body -> { status = `OK; media = Html; caching = No_store; body }
  | None -> failwith "Static.index: the web UI has no index.html"

(* A path that names no file is one of the app's own pages, which index.html
   draws. Vite names the files under [assets/] by their hash, so a name never
   means other content. *)
let asset path =
  let name = String.concat "/" path in
  match (Assets.read name, path) with
  | Some body, "assets" :: _ ->
      { status = `OK; media = media_of_path name; caching = Immutable; body }
  | Some body, _ ->
      { status = `OK; media = media_of_path name; caching = No_store; body }
  | None, _ -> index ()
