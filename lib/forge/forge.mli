(** The sites that host repositories and their pull requests. *)

open Model
open Types
module Github = Github
module Provider = Provider
module Repository_path = Repository_path

val provider : forge_kind -> (module Provider.S)
