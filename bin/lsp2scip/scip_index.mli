(** A code index as a SCIP index. *)

val make :
  version:string -> root:Fs.Path.t -> Indexer.Code_index.t -> Scip_proto.index
(** Of the repository in [root]. A symbol is named by where it is defined, so it
    means nothing in another index. A declaration is a forward definition of the
    symbol it declares. *)
