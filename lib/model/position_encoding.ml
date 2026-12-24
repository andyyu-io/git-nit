type t = Utf8 | Utf16 | Utf32

let all = [ Utf8; Utf16; Utf32 ]

let to_string = function
  | Utf8 -> "utf-8"
  | Utf16 -> "utf-16"
  | Utf32 -> "utf-32"

(* How much a decoded character counts for. A byte that isn't UTF-8 decodes to
   U+FFFD, but is still one byte. *)
let units encoding decoded =
  match encoding with
  | Utf8 -> Uchar.utf_decode_length decoded
  | Utf16 -> Uchar.utf_16_byte_length (Uchar.utf_decode_uchar decoded) / 2
  | Utf32 -> 1

(* An offset in a line of UTF-8 text, counted in another encoding. *)
let convert_offset ~from ~to_ line offset =
  let rec at byte ~before ~converted =
    if before = offset then Some converted
    else if before > offset || byte >= String.length line then None
    else
      let decoded = String.get_utf_8_uchar line byte in
      at
        (byte + Uchar.utf_decode_length decoded)
        ~before:(before + units from decoded)
        ~converted:(converted + units to_ decoded)
  in
  at 0 ~before:0 ~converted:0

let convert ~from ~to_ lines ({ line; character } : Api_t.code_position) :
    Api_t.code_position option =
  let index = Ids.Line.to_index line in
  if index >= Array.length lines then None
  else
    let offset =
      convert_offset ~from ~to_ lines.(index) (Ids.Col.to_index character)
    in
    Option.map
      (fun character : Api_t.code_position -> { line; character })
      (Option.bind offset Ids.Col.of_zero_based)
