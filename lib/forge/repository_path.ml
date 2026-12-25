type t = string

let of_string = String.lowercase_ascii

let is_at ~url t =
  let url =
    if Filename.check_suffix url ".git" then Filename.chop_suffix url ".git"
    else url
  in
  String.lowercase_ascii url
  |> String.map (function ':' -> '/' | c -> c)
  |> String.ends_with ~suffix:(Format.asprintf "/%s" t)
