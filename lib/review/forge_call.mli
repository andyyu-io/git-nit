(** Calls over the network, given up on when they take too long:
    {!Model.Error.Forge_timed_out}. *)

open Model
open Types

val ask :
  Context.t ->
  forge_kind ->
  ((module Forge.Provider.S) -> Forge.Provider.proc -> dir:Path.t -> 'a) ->
  'a
(** Ask a forge, as the clone we're in. *)

val fetch : Context.t -> (unit -> 'a) -> 'a
(** Have git fetch, which can take longer. *)
