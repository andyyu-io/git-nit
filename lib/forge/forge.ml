open Model
open Types
module Github = Github
module Provider = Provider
module Repository_path = Repository_path

let provider : forge_kind -> (module Provider.S) = function
  | `Github -> (module Github)
