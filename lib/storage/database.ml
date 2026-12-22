type t = { db : Db.t; lock : Eio.Mutex.t }

let open_ ~sw ~stdenv file last migrations =
  let db = Db.open_ ~sw ~stdenv file in
  let target = List.length migrations in
  match Migrator.run db last ~target migrations with
  | Ok () -> { db; lock = Eio.Mutex.create () }
  | Error problems ->
      Db.close db;
      Model.Error.fail (Schema_mismatch problems)

let locked t f = Eio.Mutex.use_ro t.lock (fun () -> f t.db)
let close t = Eio.Cancel.protect (fun () -> locked t Db.close)
let read t f = locked t (fun db -> Db.deferred db (fun () -> f db))
let write t f = locked t (fun db -> Db.immediate db (fun () -> f db))
