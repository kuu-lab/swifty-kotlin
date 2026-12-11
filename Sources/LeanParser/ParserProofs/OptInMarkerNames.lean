import Std.Data.HashSet

namespace ParserProofs.OptInMarkerNames

private def isNameStart (char : Char) : Bool :=
  ('A' ≤ char && char ≤ 'Z') || ('a' ≤ char && char ≤ 'z') || char == '_'

private def isNameContinuation (char : Char) : Bool :=
  isNameStart char || ('0' ≤ char && char ≤ '9') || char == '.'

private def isRegexWhitespace (char : Char) : Bool :=
  let value := char.toNat
  (9 ≤ value && value ≤ 13) || (0x2000 ≤ value && value ≤ 0x200A) ||
    [0x20, 0x85, 0xA0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000].contains value

private def afterClassSuffix (chars : List Char) : Option (List Char) :=
  match chars.dropWhile isRegexWhitespace with
  | ':' :: ':' :: rest =>
    match rest.dropWhile isRegexWhitespace with
    | 'c' :: 'l' :: 'a' :: 's' :: 's' :: tail => some tail
    | _ => none
  | _ => none

private def scan (fuel : Nat) (chars : List Char) (seen : Std.HashSet String)
    (names : Array String) : Array String :=
  match fuel, chars with
  | fuel + 1, char :: rest =>
    if isNameStart char then
      let (continuation, suffix) := rest.span isNameContinuation
      match afterClassSuffix suffix with
      | none => scan fuel suffix seen names
      | some tail =>
        let name := String.ofList (char :: continuation)
        if seen.contains name then scan fuel tail seen names
        else scan fuel tail (seen.insert name) (names.push name)
    else
      scan fuel rest seen names
  | _, _ => names

def markerNames (text : String) : Array String :=
  scan text.length text.toList {} #[]

end ParserProofs.OptInMarkerNames
