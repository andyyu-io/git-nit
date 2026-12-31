(** What of a draft here has been sent to a forge. *)

open Model
open Storage
open Types

val text : Store.Drafts.action -> string option
(** An entry's text as a forge is sent it, a suggestion in a block of its own. A
    state change may have none. *)

val clear : Store.tx -> Review_id.t -> author:Author.t -> unit
(** Clear what an author's draft on the forge published, except state changes,
    which lose only their text. An entry edited since it was sent stays. *)

val settle : Store.tx -> Review_id.t -> Forge.Provider.contents -> unit
(** {!clear} each draft that turns out published, and record that it was. *)
