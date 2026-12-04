import ParserProofs.JSONRPCFrame

set_option warningAsError true

namespace ParserProofs.LayoutKeySlots

open ParserProofs.JSONRPCFrame

def atSign : UInt8 := 0x40
def plusByte : UInt8 := 0x2B
def minusByte : UInt8 := 0x2D

/-- Foundation `.whitespacesAndNewlines`: the whitespace set already modeled
    for JSON-RPC plus ASCII line/page controls, NEL, LS and PS. -/
def whitespaceAndNewlineWidthAt (bytes : ByteInput) (index : Nat) : Nat :=
  let whitespace := unicodeWhitespaceWidthAt bytes index
  if whitespace != 0 then whitespace
  else if byteIs bytes index 10 || byteIs bytes index 13 ||
      byteIs bytes index 11 || byteIs bytes index 12 then 1
  else if byteSeq2 bytes index 0xC2 0x85 then 2
  else if byteSeq3 bytes index 0xE2 0x80 0xA8 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0xA9 then 3
  else if byteSeq3 bytes index 0xE2 0x80 0x8B then 3
  else 0

def whitespaceAndNewlineWidthBefore (bytes : ByteInput) (start finish : Nat) : Nat :=
  if start + 3 ≤ finish &&
      whitespaceAndNewlineWidthAt bytes (finish - 3) == 3 then 3
  else if start + 2 ≤ finish &&
      whitespaceAndNewlineWidthAt bytes (finish - 2) == 2 then 2
  else if start < finish &&
      (byteIs bytes (finish - 1) 32 || byteIs bytes (finish - 1) 9 ||
        byteIs bytes (finish - 1) 10 || byteIs bytes (finish - 1) 13 ||
        byteIs bytes (finish - 1) 11 || byteIs bytes (finish - 1) 12) then 1
  else 0

def trimSlotStart (bytes : ByteInput) (start finish : Nat) : Nat → Nat
  | 0 => start
  | fuel + 1 =>
    let width := whitespaceAndNewlineWidthAt bytes start
    if start < finish && width != 0 && start + width ≤ finish then
      trimSlotStart bytes (start + width) finish fuel
    else
      start

def trimSlotEnd (bytes : ByteInput) (start finish : Nat) : Nat → Nat
  | 0 => finish
  | fuel + 1 =>
    let width := whitespaceAndNewlineWidthBefore bytes start finish
    if start < finish && width != 0 then
      trimSlotEnd bytes start (finish - width) fuel
    else
      finish

def trimmedRange (bytes : ByteInput) : Nat × Nat :=
  let start := trimSlotStart bytes 0 bytes.size (bytes.size + 1)
  let finish := trimSlotEnd bytes start bytes.size (bytes.size - start + 1)
  (start, finish)

/-- Scan separated non-empty ranges in reverse order. Empty pieces produced by
    adjacent or edge separators are omitted, matching Swift's split default. -/
def splitScan (bytes : ByteInput) (separator : UInt8) (pos finish pieceStart : Nat)
    (acc : List (Nat × Nat)) : Nat → List (Nat × Nat)
  | 0 => acc.reverse
  | fuel + 1 =>
    if pos < finish then
      if byteIs bytes pos separator then
        let acc1 := if pieceStart < pos then (pieceStart, pos) :: acc else acc
        splitScan bytes separator (pos + 1) finish (pos + 1) acc1 fuel
      else
        splitScan bytes separator (pos + 1) finish pieceStart acc fuel
    else
      let acc1 := if pieceStart < finish then (pieceStart, finish) :: acc else acc
      acc1.reverse

def splitEntries (bytes : ByteInput) (separator : UInt8) (start finish : Nat) : List (Nat × Nat) :=
  splitScan bytes separator start finish start [] (finish - start + 1)

/-- Last `@` in the byte range, or none. -/
def findLastAtFrom (bytes : ByteInput) (pos finish : Nat) (current : Option Nat) : Nat → Option Nat
  | 0 => current
  | fuel + 1 =>
    if pos < finish then
      findLastAtFrom bytes (pos + 1) finish
        (if byteIs bytes pos atSign then some pos else current) fuel
    else
      current

def findLastAt (bytes : ByteInput) (start finish : Nat) : Option Nat :=
  findLastAtFrom bytes start finish none (finish - start + 1)

def decimalDigitValue (byte : Nat) : Option Nat :=
  if 0x30 ≤ byte && byte ≤ 0x39 then some (byte - 0x30) else none

def swiftIntPositiveLimit : Nat := 9223372036854775807
def swiftIntNegativeLimit : Nat := 9223372036854775808

/-- Decimal magnitude scan bounded at the positive or negative `Int` limit. -/
def scanSlotMagnitude (bytes : ByteInput) (pos finish limit accumulated : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if pos < finish then
      match decimalDigitValue (bytes.read pos).toNat with
      | none => none
      | some digit =>
        if accumulated > (limit - digit) / 10 then
          none
        else
          scanSlotMagnitude bytes (pos + 1) finish limit (accumulated * 10 + digit) fuel
    else
      some accumulated

inductive SlotInteger where
  | value (integer : Int)
  | failure
  deriving DecidableEq, Repr

/-- Swift `Int` decimal spelling: ASCII digits with one optional leading sign. -/
def parseSlotInteger (bytes : ByteInput) (start finish : Nat) : SlotInteger :=
  if start < finish then
    let first := bytes.read start
    let negative := first == minusByte
    let digitStart := if first == plusByte || first == minusByte then start + 1 else start
    if digitStart < finish then
      let limit := if negative then swiftIntNegativeLimit else swiftIntPositiveLimit
      match scanSlotMagnitude bytes digitStart finish limit 0 (finish - digitStart + 1) with
      | some magnitude =>
        if negative then .value (-(Int.ofNat magnitude)) else .value (Int.ofNat magnitude)
      | none => .failure
    else
      .failure
  else
    .failure

inductive SlotWarningReason where
  | missingAt
  | trailingAt
  | integerConversion
  | emptyKey
  deriving DecidableEq, Repr

structure KeySlotPair where
  keyStart : Nat
  keyEnd : Nat
  negative : Bool
  magnitude : Nat
  deriving DecidableEq, Repr

structure KeySlotWarning where
  entryStart : Nat
  entryEnd : Nat
  reason : SlotWarningReason
  deriving DecidableEq, Repr

structure KeySlotPlan where
  pairs : List KeySlotPair
  warnings : List KeySlotWarning
  deriving DecidableEq, Repr

def emptyPlan : KeySlotPlan := ⟨[], []⟩

def classifyEntry (bytes : ByteInput) (start finish : Nat) : KeySlotPlan :=
  match findLastAt bytes start finish with
  | none => ⟨[], [⟨start, finish, .missingAt⟩]⟩
  | some separatorIndex =>
    if separatorIndex + 1 ≥ finish then
      ⟨[], [⟨start, finish, .trailingAt⟩]⟩
    else
      match parseSlotInteger bytes (separatorIndex + 1) finish with
      | .failure => ⟨[], [⟨start, finish, .integerConversion⟩]⟩
      | .value integer =>
        if separatorIndex == start then
          ⟨[], [⟨start, finish, .emptyKey⟩]⟩
        else if integer < 0 then
          ⟨[⟨start, separatorIndex, true, integer.natAbs⟩], []⟩
        else
          ⟨[⟨start, separatorIndex, false, integer.natAbs⟩], []⟩

def mergeEntryPlan (acc addition : KeySlotPlan) : KeySlotPlan :=
  ⟨acc.pairs ++ addition.pairs, acc.warnings ++ addition.warnings⟩

def parseEntries (bytes : ByteInput) : List (Nat × Nat) → KeySlotPlan
  | [] => emptyPlan
  | (start, finish) :: rest =>
    mergeEntryPlan (classifyEntry bytes start finish) (parseEntries bytes rest)

/-- Parse a trimmed slot-token byte string into ordered valid pairs and ordered
    malformed-entry warnings. Keys are byte ranges so leading `@` characters in
    the key are preserved exactly. -/
def parseKeySlots (bytes : ByteInput) (separator : UInt8) : KeySlotPlan :=
  let (start, finish) := trimmedRange bytes
  if start ≥ finish then
    emptyPlan
  else
    parseEntries bytes (splitEntries bytes separator start finish)

theorem split_empty_is_empty :
    parseKeySlots ⟨0, fun _ => 0⟩ 0x2C = emptyPlan := by
  native_decide

end ParserProofs.LayoutKeySlots
