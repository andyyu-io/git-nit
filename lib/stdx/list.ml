include Stdlib.List

let fold ~init f xs = fold_left f init xs

let rec last_opt = function
  | [] -> None
  | [ last ] -> Some last
  | _ :: rest -> last_opt rest
