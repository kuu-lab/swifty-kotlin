import Init.Omega

set_option warningAsError true

namespace ParserProofs.JavaProperties

def javaPropertiesBackslash : Nat := 92
def javaPropertiesLineFeed : Nat := 10
def javaPropertiesCarriageReturn : Nat := 13
def javaPropertiesTab : Nat := 9
def javaPropertiesFormFeed : Nat := 12
def javaPropertiesSpace : Nat := 32
def javaPropertiesColon : Nat := 58
def javaPropertiesEquals : Nat := 61

inductive JavaPropertiesError where
  | malformedUnicodeEscape
  deriving DecidableEq, Repr

structure JavaProperty where
  key : List Nat
  value : List Nat
  deriving DecidableEq, Repr

def javaPropertiesIsWhitespace (unit : Nat) : Bool :=
  unit == javaPropertiesSpace || unit == javaPropertiesTab || unit == javaPropertiesFormFeed

def javaPropertiesIsKeyDelimiter (unit : Nat) : Bool :=
  unit == javaPropertiesEquals || unit == javaPropertiesColon || javaPropertiesIsWhitespace unit

def javaPropertiesDropLeadingWhitespace : List Nat → List Nat
  | [] => []
  | unit :: rest =>
    if javaPropertiesIsWhitespace unit then
      javaPropertiesDropLeadingWhitespace rest
    else
      unit :: rest

/-- Split CR, LF, and CRLF terminated physical lines. As in Swift's
    `split(omittingEmptySubsequences: false)`, a trailing terminator produces
    a final empty physical line. -/
def javaPropertiesSplitLinesLoop : List Nat → List Nat → List (List Nat) → List (List Nat)
  | [], current, completed => (current.reverse :: completed).reverse
  | 13 :: 10 :: rest, current, completed =>
    javaPropertiesSplitLinesLoop rest [] (current.reverse :: completed)
  | 13 :: rest, current, completed =>
    javaPropertiesSplitLinesLoop rest [] (current.reverse :: completed)
  | 10 :: rest, current, completed =>
    javaPropertiesSplitLinesLoop rest [] (current.reverse :: completed)
  | unit :: rest, current, completed =>
    javaPropertiesSplitLinesLoop rest (unit :: current) completed

def javaPropertiesSplitLines (units : List Nat) : List (List Nat) :=
  javaPropertiesSplitLinesLoop units [] []

def javaPropertiesCountLeadingBackslashes : List Nat → Nat
  | [] => 0
  | 92 :: rest => javaPropertiesCountLeadingBackslashes rest + 1
  | _ :: _ => 0

def javaPropertiesTrailingBackslashes (line : List Nat) : Nat :=
  javaPropertiesCountLeadingBackslashes line.reverse

def javaPropertiesHasContinuation (line : List Nat) : Bool :=
  javaPropertiesTrailingBackslashes line % 2 == 1

private def javaPropertiesScanKey : List Nat → Bool → List Nat → List Nat × List Nat
  | [], _, reversedKey => (reversedKey.reverse, [])
  | unit :: rest, escaped, reversedKey =>
    if escaped then
      javaPropertiesScanKey rest false (unit :: reversedKey)
    else if unit == javaPropertiesBackslash then
      javaPropertiesScanKey rest true (unit :: reversedKey)
    else if javaPropertiesIsKeyDelimiter unit then
      (reversedKey.reverse, unit :: rest)
    else
      javaPropertiesScanKey rest false (unit :: reversedKey)

private def javaPropertiesValueStart (units : List Nat) : List Nat :=
  match javaPropertiesDropLeadingWhitespace units with
  | 61 :: rest => javaPropertiesDropLeadingWhitespace rest
  | 58 :: rest => javaPropertiesDropLeadingWhitespace rest
  | other => other

def javaPropertiesHexValue (unit : Nat) : Option Nat :=
  if 48 ≤ unit ∧ unit ≤ 57 then some (unit - 48)
  else if 65 ≤ unit ∧ unit ≤ 70 then some (unit - 55)
  else if 97 ≤ unit ∧ unit ≤ 102 then some (unit - 87)
  else none

/-- Decode the escapes of `java.util.Properties`. A backslash before any other
    character quotes that character; only malformed `\uXXXX` input is an error. -/
def javaPropertiesUnescape : List Nat → Except JavaPropertiesError (List Nat)
  | [] => .ok []
  | [92] => .ok [92]
  | 92 :: 116 :: rest =>
    (javaPropertiesUnescape rest).map (9 :: ·)
  | 92 :: 110 :: rest =>
    (javaPropertiesUnescape rest).map (10 :: ·)
  | 92 :: 114 :: rest =>
    (javaPropertiesUnescape rest).map (13 :: ·)
  | 92 :: 102 :: rest =>
    (javaPropertiesUnescape rest).map (12 :: ·)
  | 92 :: 117 :: first :: second :: third :: fourth :: rest =>
    match javaPropertiesHexValue first, javaPropertiesHexValue second,
        javaPropertiesHexValue third, javaPropertiesHexValue fourth with
    | some high, some upper, some lower, some low =>
      (javaPropertiesUnescape rest).map ((high * 4096 + upper * 256 + lower * 16 + low) :: ·)
    | _, _, _, _ => .error .malformedUnicodeEscape
  | 92 :: 117 :: _ => .error .malformedUnicodeEscape
  | 92 :: unit :: rest =>
    (javaPropertiesUnescape rest).map (unit :: ·)
  | unit :: rest =>
    (javaPropertiesUnescape rest).map (unit :: ·)

def javaPropertiesSplitProperty (line : List Nat) :
    Except JavaPropertiesError JavaProperty := do
  let (rawKey, rest) := javaPropertiesScanKey line false []
  let rawValue := javaPropertiesValueStart rest
  let key ← javaPropertiesUnescape rawKey
  let value ← javaPropertiesUnescape rawValue
  return ⟨key, value⟩

structure JavaPropertiesLogicalScanState where
  current : List Nat
  continuation : Bool
  completed : List (List Nat)

private def javaPropertiesFinishLogical (logical : List Nat) (completed : List (List Nat)) :
    JavaPropertiesLogicalScanState :=
  if javaPropertiesHasContinuation logical then
    ⟨logical.dropLast, true, completed⟩
  else
    ⟨[], false, completed ++ [logical]⟩

private def javaPropertiesConsumePhysicalLine (state : JavaPropertiesLogicalScanState)
    (physical : List Nat) : JavaPropertiesLogicalScanState :=
  if state.continuation then
    javaPropertiesFinishLogical (state.current ++ javaPropertiesDropLeadingWhitespace physical) state.completed
  else
    let line := javaPropertiesDropLeadingWhitespace physical
    match line with
    | [] => state
    | 35 :: _ => state
    | 33 :: _ => state
    | _ => javaPropertiesFinishLogical line state.completed

private def javaPropertiesCollectLogicalLinesLoop :
    List (List Nat) → JavaPropertiesLogicalScanState → JavaPropertiesLogicalScanState
  | [], state => state
  | physical :: rest, state =>
    javaPropertiesCollectLogicalLinesLoop rest (javaPropertiesConsumePhysicalLine state physical)

/-- Assemble logical lines. Comment recognition applies only to the first
    physical line of a property; inside a continuation `#` and `!` are data. -/
def javaPropertiesLogicalLines (units : List Nat) : List (List Nat) :=
  let state := javaPropertiesCollectLogicalLinesLoop (javaPropertiesSplitLines units) ⟨[], false, []⟩
  if state.continuation && !state.current.isEmpty then
    state.completed ++ [state.current]
  else
    state.completed

def javaPropertiesParseLogicalLines : List (List Nat) → Except JavaPropertiesError (List JavaProperty)
  | [] => .ok []
  | line :: rest =>
    match javaPropertiesSplitProperty line with
    | .error error => .error error
    | .ok property =>
      match javaPropertiesParseLogicalLines rest with
      | .error error => .error error
      | .ok properties => .ok (property :: properties)

def javaPropertiesParse (units : List Nat) : Except JavaPropertiesError (List JavaProperty) :=
  javaPropertiesParseLogicalLines (javaPropertiesLogicalLines units)

/-- Encoded word-plan payload for a successful parse. -/
def javaPropertiesEncodePairs (properties : List JavaProperty) : List Nat :=
  [0, properties.length] ++ properties.flatMap fun property =>
    [property.key.length] ++ property.key ++ [property.value.length] ++ property.value

theorem javaPropertiesContinuation_parity (line : List Nat) :
    javaPropertiesHasContinuation line =
      (javaPropertiesTrailingBackslashes line % 2 == 1) := rfl

theorem javaPropertiesTrailingBackslashes_append (line : List Nat) :
    javaPropertiesTrailingBackslashes (line ++ [javaPropertiesBackslash]) =
      javaPropertiesTrailingBackslashes line + 1 := by
  simp [javaPropertiesBackslash, javaPropertiesTrailingBackslashes, javaPropertiesCountLeadingBackslashes]

theorem javaPropertiesContinuation_examples :
    ([[], [javaPropertiesBackslash], [javaPropertiesBackslash, javaPropertiesBackslash],
      [javaPropertiesBackslash, javaPropertiesBackslash, javaPropertiesBackslash]].map
        javaPropertiesHasContinuation) = [false, true, false, true] := by
  decide

theorem javaPropertiesEscapedSeparator_decodes_in_key
    (separator : Nat) (rest tail : List Nat)
    (isSeparator : javaPropertiesIsKeyDelimiter separator = true)
    (restDecoded : javaPropertiesUnescape rest = .ok tail) :
    javaPropertiesUnescape ([javaPropertiesBackslash, separator] ++ rest) = .ok (separator :: tail) := by
  simp [javaPropertiesIsKeyDelimiter, javaPropertiesIsWhitespace, Bool.or_eq_true, beq_iff_eq]
    at isSeparator
  rcases isSeparator with (rfl | rfl) | ((rfl | rfl) | rfl) <;>
    simp [javaPropertiesUnescape, javaPropertiesBackslash, javaPropertiesEquals, javaPropertiesColon,
      javaPropertiesSpace, javaPropertiesTab, javaPropertiesFormFeed, Except.map, restDecoded]

theorem javaPropertiesParseLogicalLines_cons (line : List Nat) (rest : List (List Nat))
    (property : JavaProperty) (properties : List JavaProperty) :
    javaPropertiesParseLogicalLines (line :: rest) = .ok (property :: properties) ↔
      javaPropertiesSplitProperty line = .ok property ∧
        javaPropertiesParseLogicalLines rest = .ok properties := by
  cases head : javaPropertiesSplitProperty line with
  | error error => simp [javaPropertiesParseLogicalLines, head]
  | ok parsed =>
    cases tail : javaPropertiesParseLogicalLines rest with
    | error error => simp [javaPropertiesParseLogicalLines, head, tail]
    | ok parsedTail => simp [javaPropertiesParseLogicalLines, head, tail]

/-- Parsing logical lines is a cons-preserving map, so repeated keys cannot be
    reordered or coalesced by the migration. This instance uses `a=1` then
    `a=2`; both entries remain in exactly that occurrence order. -/
theorem javaPropertiesDuplicateKeys_keepOccurrenceOrder :
    javaPropertiesParseLogicalLines [[97, javaPropertiesEquals, 49], [97, javaPropertiesEquals, 50]] =
      .ok [⟨[97], [49]⟩, ⟨[97], [50]⟩] := by
  rfl

end ParserProofs.JavaProperties
