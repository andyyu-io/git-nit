include Stdlib.String

let strip_prefix ~prefix s =
  if starts_with ~prefix s then
    let n = length prefix in
    Some (sub s n (length s - n))
  else None
