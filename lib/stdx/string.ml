include Stdlib.String

let strip_prefix ~prefix s =
  if starts_with ~prefix s then
    let n = length prefix in
    Some (sub s n (length s - n))
  else None

let lines s =
  match split_on_char '\n' s |> List.rev with
  | "" :: rest -> List.rev rest
  | all -> List.rev all
