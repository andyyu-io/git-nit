let contains s sub =
  let n = String.length sub in
  let rec from i =
    i + n <= String.length s
    && (String.equal (String.sub s i n) sub || from (i + 1))
  in
  from 0
