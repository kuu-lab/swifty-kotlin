set_option warningAsError true

namespace ParserProofs.MavenPOMExpansion

abbrev MPBytes := List UInt8
abbrev MPProperty := MPBytes × MPBytes

def mpDollar : UInt8 := 0x24
def mpOpenBrace : UInt8 := 0x7B
def mpCloseBrace : UInt8 := 0x7D
def mpMaxSteps : Nat := 8

/-- Finds the first literal `${`. The returned lists are the bytes before the
marker and the bytes after it. -/
def mpFindOpenLoop : List UInt8 → List UInt8 → Option (MPBytes × MPBytes)
  | [], _ => none
  | byte :: rest, reversedPrefix =>
    if byte == mpDollar then
      match rest with
      | [] => none
      | next :: tail =>
        if next == mpOpenBrace then
          some (reversedPrefix.reverse, tail)
        else
          mpFindOpenLoop rest (byte :: reversedPrefix)
    else
      mpFindOpenLoop rest (byte :: reversedPrefix)

def mpFindOpen (bytes : MPBytes) : Option (MPBytes × MPBytes) :=
  mpFindOpenLoop bytes []

/-- Finds the first `}` after an opening marker. The first result component is
the key and the second is the suffix after the close brace. -/
def mpScanCloseLoop : List UInt8 → List UInt8 → Option (MPBytes × MPBytes)
  | [], _ => none
  | byte :: rest, reversedKey =>
    if byte == mpCloseBrace then
      some (reversedKey.reverse, rest)
    else
      mpScanCloseLoop rest (byte :: reversedKey)

def mpScanClose (bytes : MPBytes) : Option (MPBytes × MPBytes) :=
  mpScanCloseLoop bytes []

def mpLookup (key : MPBytes) : List MPProperty → Option MPBytes
  | [] => none
  | entry :: rest =>
    if entry.1 == key then some entry.2 else mpLookup key rest

/-- One expansion step replaces only the first complete, defined `${...}`
placeholder. `none` models Swift's early break for no marker, an unclosed
marker, or an unknown key. -/
def mpExpandStep (text : MPBytes) (properties : List MPProperty) : Option MPBytes :=
  match mpFindOpen text with
  | none => none
  | some (beforeOpen, afterOpen) =>
    match mpScanClose afterOpen with
    | none => none
    | some (key, suffix) =>
      match mpLookup key properties with
      | none => none
      | some value => some (beforeOpen ++ value ++ suffix)

def mpExpandFuel : Nat → MPBytes → List MPProperty → MPBytes
  | 0, text, _ => text
  | fuel + 1, text, properties =>
    match mpExpandStep text properties with
    | some next => mpExpandFuel fuel next properties
    | none => text

def mpExpand (text : MPBytes) (properties : List MPProperty) : MPBytes :=
  mpExpandFuel mpMaxSteps text properties

def mpBytes (text : String) : MPBytes := text.toUTF8.toList
def mpProp (key value : String) : MPProperty := (mpBytes key, mpBytes value)

theorem mpStep_replaces_only_first_placeholder :
    mpExpandStep (mpBytes "a${x}b${y}c") [mpProp "x" "X", mpProp "y" "Y"] =
      some (mpBytes "aXb${y}c") := by
  native_decide

theorem mpUnknown_key_stops_before_later_known_key :
    mpExpand (mpBytes "${missing}${x}") [mpProp "x" "X"] = mpBytes "${missing}${x}" := by
  native_decide

theorem mpUnclosed_marker_returns_current_text :
    mpExpand (mpBytes "a${x") [mpProp "x" "X"] = mpBytes "a${x" := by
  native_decide

theorem mpChain_length_eight_completes_and_length_nine_stops_at_budget :
    mpExpand (mpBytes "${a0}") [
      mpProp "a0" "${a1}", mpProp "a1" "${a2}", mpProp "a2" "${a3}",
      mpProp "a3" "${a4}", mpProp "a4" "${a5}", mpProp "a5" "${a6}",
      mpProp "a6" "${a7}", mpProp "a7" "z"
    ] = mpBytes "z" ∧
    mpExpand (mpBytes "${a0}") [
      mpProp "a0" "${a1}", mpProp "a1" "${a2}", mpProp "a2" "${a3}",
      mpProp "a3" "${a4}", mpProp "a4" "${a5}", mpProp "a5" "${a6}",
      mpProp "a6" "${a7}", mpProp "a7" "${a8}", mpProp "a8" "z"
    ] = mpBytes "${a8}" := by
  native_decide

theorem mpSelf_and_mutual_cycles_stop_at_budget :
    mpExpand (mpBytes "${a}") [mpProp "a" "${a}"] = mpBytes "${a}" ∧
    mpExpand (mpBytes "${a}") [mpProp "a" "${b}", mpProp "b" "${a}"] = mpBytes "${a}" := by
  native_decide

end ParserProofs.MavenPOMExpansion
