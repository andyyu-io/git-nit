type t = Utf8 | Utf16 | Utf32

(* How much a decoded character counts for. A byte that isn't UTF-8 decodes to
   U+FFFD, but is still one byte. *)
let units encoding decoded =
  match encoding with
  | Utf8 -> Uchar.utf_decode_length decoded
  | Utf16 -> Uchar.utf_16_byte_length (Uchar.utf_decode_uchar decoded) / 2
  | Utf32 -> 1

let to_utf16 encoding line offset =
  let rec from byte ~before ~utf16 =
    if before = offset then Some utf16
    else if before > offset || byte >= String.length line then None
    else
      let decoded = String.get_utf_8_uchar line byte in
      from
        (byte + Uchar.utf_decode_length decoded)
        ~before:(before + units encoding decoded)
        ~utf16:(utf16 + units Utf16 decoded)
  in
  from 0 ~before:0 ~utf16:0
