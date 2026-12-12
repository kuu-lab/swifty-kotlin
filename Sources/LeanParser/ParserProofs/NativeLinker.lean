import ParserProofs.LSPDiagnostics
import Init.Omega
import Init
import Std.Data.HashSet.Basic

set_option warningAsError true

section
namespace ParserProofs

def maskWordCount (paramCount : Nat) : Nat := (paramCount + 31) / 32

def maskBitOf (index : Nat) : Nat × Nat := (index / 32, index % 32)

theorem mask_bit_injective (i j : Nat) (h : maskBitOf i = maskBitOf j) : i = j := by
  unfold maskBitOf at h
  simp at h
  have hi : i = 32 * (i / 32) + i % 32 := (Nat.div_add_mod i 32).symm
  have hj : j = 32 * (j / 32) + j % 32 := (Nat.div_add_mod j 32).symm
  omega

theorem mask_word_in_range (index : Nat) : (maskBitOf index).1 ≤ maskWordCount (index + 1) := by
  unfold maskBitOf maskWordCount
  simp
  omega

theorem mask_bit_width (index : Nat) : (maskBitOf index).2 < 32 := by
  unfold maskBitOf
  simp
  exact Nat.mod_lt index (by omega)


theorem mask_word_strictly_in_range (index paramCount : Nat) (h : index < paramCount) :
    (maskBitOf index).1 < maskWordCount paramCount := by
  unfold maskBitOf maskWordCount
  simp
  omega

end ParserProofs

end

section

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

end

section

set_option warningAsError true

namespace ParserProofs.LinkerForceLoadPlan

abbrev LFArgument := List UInt8

def lfForceLoadFlag : LFArgument := "-force_load".toUTF8.toList
def lfSlash : UInt8 := 0x2F

def lfIsAbsolutePath (argument : LFArgument) : Bool :=
  argument.head? == some lfSlash

structure LFPlan where
  valid : Bool
  forceLoadedPaths : List LFArgument
  keptArguments : List LFArgument
  deriving Repr, DecidableEq

/-- One-pass form of the two macOS linker queries. A complete `-force_load`
pair is always removed from the kept arguments; the path is extracted only
when it is absolute. A trailing flag therefore remains in `keptArguments`,
while a complete relative pair does not. -/
def lfPlan : List LFArgument → LFPlan
  | [] => ⟨true, [], []⟩
  | argument :: rest =>
    if argument == lfForceLoadFlag then
      match rest with
      | [] => ⟨false, [], [argument]⟩
      | path :: tail =>
        let subplan := lfPlan tail
        let absolute := lfIsAbsolutePath path
        ⟨subplan.valid && absolute,
         if absolute then path :: subplan.forceLoadedPaths else subplan.forceLoadedPaths,
         subplan.keptArguments⟩
    else
      let subplan := lfPlan rest
      ⟨subplan.valid, subplan.forceLoadedPaths, argument :: subplan.keptArguments⟩

def lfBytes (text : String) : LFArgument := text.toUTF8.toList

theorem lfKept_arguments_preserve_input_order (arguments : List LFArgument) :
    (lfPlan arguments).keptArguments.Sublist arguments := by
  induction arguments using lfPlan.induct with
  | case1 => exact .slnil
  | case2 path isFlag =>
      have flag : path = lfForceLoadFlag := by simpa using isFlag
      simp [lfPlan, flag]
  | case3 path isFlag path₁ tail ih =>
      have flag : path = lfForceLoadFlag := by simpa using isFlag
      simp [lfPlan, flag]
      exact .cons lfForceLoadFlag (.cons path₁ ih)
  | case4 path tail notFlag ih =>
      cases tail with
      | nil =>
          rw [lfPlan.eq_2, ite_eq_right notFlag]
          simp [lfPlan]
      | cons path₁ tail₁ =>
          rw [lfPlan.eq_3, ite_eq_right notFlag]
          exact .cons_cons path ih

theorem lfEmpty_arguments_are_valid :
    lfPlan [] = ⟨true, [], []⟩ := by
  rfl

theorem lfConsecutive_pairs_are_extracted_once_in_order :
    lfPlan [lfBytes "a.o", lfForceLoadFlag, lfBytes "/a.a", lfForceLoadFlag, lfBytes "/b.a", lfBytes "-dead_strip"] =
      ⟨true, [lfBytes "/a.a", lfBytes "/b.a"], [lfBytes "a.o", lfBytes "-dead_strip"]⟩ := by
  native_decide

theorem lfTrailing_flag_is_invalid_but_kept :
    lfPlan [lfBytes "a.o", lfForceLoadFlag] =
      ⟨false, [], [lfBytes "a.o", lfForceLoadFlag]⟩ := by
  native_decide

theorem lfRelative_pair_is_invalid_and_removed :
    lfPlan [lfForceLoadFlag, lfBytes "relative.a", lfBytes "-dead_strip"] =
      ⟨false, [], [lfBytes "-dead_strip"]⟩ := by
  native_decide

theorem lfNon_pair_arguments_keep_input_order :
    lfPlan [lfBytes "one.o", lfBytes "-Xlinker", lfBytes "-dead_strip", lfBytes "-o", lfBytes "out"] =
      ⟨true, [], [lfBytes "one.o", lfBytes "-Xlinker", lfBytes "-dead_strip", lfBytes "-o", lfBytes "out"]⟩ := by
  native_decide

end ParserProofs.LinkerForceLoadPlan

end

section

set_option warningAsError true

namespace ParserProofs.LinkerArgumentShape

open ParserProofs.LinkerForceLoadPlan (LFArgument lfBytes lfSlash)

def outputFollowsFirstOption (marker : LFArgument) (arguments : List LFArgument) : Bool :=
  let optionAndRest := arguments.dropWhile (· != lfBytes "-o")
  optionAndRest[1]? == some marker

def accepts (executableInitial : UInt8) (pathComponent marker argumentInitials : LFArgument)
    (fromDriver : Bool) (arguments : List LFArgument) : Bool :=
  executableInitial == lfSlash &&
    pathComponent == lfBytes "clang" &&
    arguments.count marker == 1 &&
    arguments.count (lfBytes "/dev/null") == (if fromDriver then 1 else 0) &&
    !argumentInitials.contains 0x40 &&
    outputFollowsFirstOption marker arguments

theorem accepted_has_unique_marker (executableInitial : UInt8)
    (pathComponent marker argumentInitials : LFArgument) (fromDriver : Bool)
    (arguments : List LFArgument)
    (accepted : accepts executableInitial pathComponent marker argumentInitials fromDriver arguments = true) :
    arguments.count marker = 1 := by
  simp [accepts, Bool.and_eq_true] at accepted
  exact accepted.1.1.1.2

theorem first_output_option_controls_acceptance :
    outputFollowsFirstOption (lfBytes "marker")
      (["-o", "other", "-o", "marker"].map lfBytes) = false ∧
    outputFollowsFirstOption (lfBytes "marker")
      (["-o", "marker", "-o", "other"].map lfBytes) = true := by
  native_decide

end ParserProofs.LinkerArgumentShape

end

section

set_option warningAsError true

namespace ParserProofs.LinkerArgumentTokenize

def ltBackslash : UInt8 := 0x5C
def ltSingleQuoteByte : UInt8 := 0x27
def ltDoubleQuoteByte : UInt8 := 0x22
def ltNoQuote : Nat := 0
def ltDoubleQuoteState : Nat := 1
def ltSingleQuoteState : Nat := 2

structure LTState where
  tokens : List (List UInt8)
  current : List UInt8
  quote : Nat
  escaped : Bool
  started : Bool
  deriving Repr, DecidableEq

def ltInitial : LTState := ⟨[], [], ltNoQuote, false, false⟩

def ltIsWhitespace (byte : UInt8) : Bool :=
  byte.toNat == 32 || (byte.toNat >= 9 && byte.toNat <= 13)

def ltStep (state : LTState) (byte : UInt8) : LTState :=
  if state.escaped then
    { state with current := byte :: state.current, escaped := false }
  else if byte == ltBackslash && state.quote != ltSingleQuoteState then
    { state with escaped := true, started := true }
  else if state.quote != ltNoQuote then
    if (state.quote == ltDoubleQuoteState && byte == ltDoubleQuoteByte) ||
       (state.quote == ltSingleQuoteState && byte == ltSingleQuoteByte) then
      { state with quote := ltNoQuote }
    else
      { state with current := byte :: state.current }
  else if byte == ltDoubleQuoteByte then
    { state with quote := ltDoubleQuoteState, started := true }
  else if byte == ltSingleQuoteByte then
    { state with quote := ltSingleQuoteState, started := true }
  else if ltIsWhitespace byte then
    if state.started then
      { state with tokens := state.current.reverse :: state.tokens, current := [], started := false }
    else
      state
  else
    { state with current := byte :: state.current, started := true }

def ltScan : List UInt8 → LTState → LTState
  | [], state => state
  | byte :: rest, state => ltScan rest (ltStep state byte)

def ltFinish (state : LTState) : Option (List (List UInt8)) :=
  if state.quote != ltNoQuote || state.escaped then
    none
  else
    let tokens :=
      if state.started then
        state.current.reverse :: state.tokens
      else
        state.tokens
    some tokens.reverse

def ltTokenize (bytes : List UInt8) : Option (List (List UInt8)) :=
  ltFinish (ltScan bytes ltInitial)

def ltLE32 (value : Nat) : List UInt8 :=
  [UInt8.ofNat value, UInt8.ofNat (value / 256), UInt8.ofNat (value / 65536), UInt8.ofNat (value / 16777216)]

def ltEncodeToken (bytes : List UInt8) : List UInt8 :=
  ltLE32 bytes.length ++ bytes

def ltEncodeSuccess (tokens : List (List UInt8)) : List UInt8 :=
  [1] ++ ltLE32 tokens.length ++ tokens.flatMap ltEncodeToken

def ltEncodeResult : Option (List (List UInt8)) → List UInt8
  | some tokens => ltEncodeSuccess tokens
  | none => [0]

private def ltBytes (text : String) : List UInt8 := text.toUTF8.toList

theorem ltTerminal_rejects_open_quote (state : LTState) (h : state.quote ≠ ltNoQuote) :
    ltFinish state = none := by
  simp [ltFinish, h]

theorem ltTerminal_rejects_trailing_escape (state : LTState) (h : state.escaped = true) :
    ltFinish state = none := by
  simp [ltFinish, h]

theorem ltTerminal_accepts_closed_unescaped (state : LTState)
    (quoteClosed : state.quote = ltNoQuote) (notEscaped : state.escaped = false) :
    (ltFinish state).isSome := by
  simp [ltFinish, quoteClosed, notEscaped]

theorem ltWhitespace_splits_only_outside_quotes :
    ltTokenize (ltBytes "a b") = some [ltBytes "a", ltBytes "b"] ∧
    ltTokenize (ltBytes "'a b'") = some [ltBytes "a b"] ∧
    ltTokenize (ltBytes "\"a b\"") = some [ltBytes "a b"] := by
  native_decide

theorem ltEmpty_and_adjacent_quotes_are_preserved :
    ltTokenize (ltBytes "''") = some [[]] ∧
    ltTokenize (ltBytes "\"\"") = some [[]] ∧
    ltTokenize (ltBytes "'a'\"b\"") = some [ltBytes "ab"] := by
  native_decide

theorem ltBackslash_state_dependence :
    ltTokenize (ltBytes "'\\x'") = some [ltBytes "\\x"] ∧
    ltTokenize (ltBytes "\"\\x\"") = some [ltBytes "x"] ∧
    ltTokenize (ltBytes "\\x") = some [ltBytes "x"] := by
  native_decide

theorem ltTerminal_error_examples :
    ltTokenize (ltBytes "'unfinished") = none ∧
    ltTokenize (ltBytes "\"unfinished") = none ∧
    ltTokenize (ltBytes "unfinished\\") = none := by
  native_decide

end ParserProofs.LinkerArgumentTokenize

end

section

set_option warningAsError true

namespace ParserProofs.LinkPhaseObjectSelection

def units (value : String) : List Nat := value.toList.map Char.toNat

def matchesNonEmpty (actual expected : Option (List Nat)) : Bool :=
  match actual, expected with
  | some actualUnits, some expectedUnits =>
    !actualUnits.isEmpty && !expectedUnits.isEmpty && actualUnits == expectedUnits
  | _, _ => false

structure Input where
  manifestObjectsPresent : Bool
  manifestFormatVersion : Option Nat
  libraryKind : Option (List Nat)
  stdlibManifestHash : Option (List Nat)
  expectedStdlibManifestHash : Option (List Nat)
  compilerVersion : Option (List Nat)
  expectedCompilerVersion : Option (List Nat)
  prelinkedCompilerVersion : Option (List Nat)
  prelinkedFormatVersion : Option Nat
  prelinkedObjectIncludesRuntime : Bool
  prelinkedObjectIsUsable : Bool
  prelinkedRuntimeFingerprint : Option (List Nat)
  expectedRuntimeFingerprint : Option (List Nat)
  prelinkedLinkPlanKey : Option (List Nat)
  expectedLinkPlanKey : Option (List Nat)
  manifestTarget : Option (List Nat)
  expectedTarget : Option (List Nat)
  manifestObjectCount : Nat
  directoryObjectCount : Nat
  deriving DecidableEq, Repr

inductive Source where
  | none
  | prelinkedRuntime
  | manifestObjects
  | directoryObjects
  deriving DecidableEq, Repr

def hasCompatiblePrelinkedRuntime (input : Input) : Bool :=
  input.manifestObjectsPresent &&
    input.manifestFormatVersion == some 2 &&
    input.libraryKind == some (units "stdlib") &&
    matchesNonEmpty input.stdlibManifestHash input.expectedStdlibManifestHash &&
    matchesNonEmpty input.compilerVersion input.expectedCompilerVersion &&
    matchesNonEmpty input.prelinkedCompilerVersion input.expectedCompilerVersion &&
    input.prelinkedFormatVersion == some 1 &&
    input.prelinkedObjectIncludesRuntime &&
    input.prelinkedObjectIsUsable &&
    matchesNonEmpty input.prelinkedRuntimeFingerprint input.expectedRuntimeFingerprint &&
    matchesNonEmpty input.prelinkedLinkPlanKey input.expectedLinkPlanKey &&
    matchesNonEmpty input.manifestTarget input.expectedTarget

def selectSource (input : Input) : Source :=
  if hasCompatiblePrelinkedRuntime input then
    .prelinkedRuntime
  else if input.manifestObjectsPresent && input.manifestObjectCount > 0 then
    .manifestObjects
  else if input.directoryObjectCount > 0 then
    .directoryObjects
  else
    .none

end ParserProofs.LinkPhaseObjectSelection

end

section

namespace ParserProofs.NativeAssignmentTargets

inductive Instruction where
  | other
  | result (target : UInt32)
  | call (result thrownResult : Option UInt32)
  | virtualCall (result thrownResult : Option UInt32)
  | copy (target : UInt32)
  deriving Repr, BEq

def assignedTargets : Instruction → List UInt32
  | .other => []
  | .result target => [target]
  | .call result thrownResult => result.toList ++ thrownResult.toList
  | .virtualCall result thrownResult => result.toList ++ thrownResult.toList
  | .copy target => [target]

private def appendFirst (state : Std.HashSet UInt32 × List UInt32) (target : UInt32) :
    Std.HashSet UInt32 × List UInt32 :=
  let (seen, reversed) := state
  if seen.contains target then state else (seen.insert target, target :: reversed)

def plan (instructions : List Instruction) : List UInt32 :=
  let (_, reversed) := instructions.foldl
    (fun state instruction => (assignedTargets instruction).foldl appendFirst state)
    ({}, [])
  reversed.reverse

theorem call_target_order :
    assignedTargets (.call (some 4) (some 9)) = [4, 9] := rfl

theorem virtual_call_target_order :
    assignedTargets (.virtualCall (some 6) (some 10)) = [6, 10] := rfl

theorem first_target_order_survives_copy_and_throw_duplicates :
    plan [
      .result 4,
      .call (some 9) (some 12),
      .copy 9,
      .virtualCall (some 4) (some 15),
      .copy 12
    ] = [4, 9, 12, 15] := by
  native_decide

theorem assignment_targets_preserve_duplicates_within_instruction :
    assignedTargets (.call (some 4) (some 4)) = [4, 4] := rfl

end ParserProofs.NativeAssignmentTargets

end

section
set_option warningAsError true

namespace ParserProofs.NativeCFunctionSymbol

structure NameScalar where
  char : Char
  isLetter : Bool
  isAlphanumeric : Bool

def selectJvmName (arguments : List (List UInt8)) : Option (List UInt8) :=
  arguments.findSome? fun argument =>
    let trimmed := ((argument.dropWhile (· == 34)).reverse.dropWhile (· == 34)).reverse
    if trimmed.isEmpty then none else some trimmed

private def sanitize (scalars : List NameScalar) : String :=
  match scalars with
  | [] => "_"
  | first :: rest =>
    let leading :=
      if first.isLetter || first.char == '_' then [first.char]
      else if first.isAlphanumeric then ['_', first.char]
      else ['_']
    String.ofList (leading ++ rest.map fun scalar =>
      if scalar.isAlphanumeric || scalar.char == '_' then scalar.char else '_')

private def hexDigit (value : Nat) : Char :=
  Char.ofNat (if value < 10 then 48 + value else 87 + value)

def encodeNamespaceComponent (bytes : List UInt8) : String :=
  toString bytes.length ++ "x" ++ String.ofList (bytes.flatMap fun byte =>
    [hexDigit (byte.toNat / 16), hexDigit (byte.toNat % 16)])

def cFunctionSymbol (id : Int32) (declaredName jvmName facade : List NameScalar)
    (namespaceComponents : List (List UInt8)) : String :=
  let name := if jvmName.isEmpty then declaredName else jvmName
  let leading := if facade.isEmpty then "" else sanitize facade ++ "_"
  let suffix := if id < 0 then "s" ++ toString id.toInt.natAbs else toString id.toInt
  let encodedNamespace := String.intercalate "_" (namespaceComponents.map encodeNamespaceComponent)
  "kk_fn_" ++ leading ++ sanitize name ++ "_" ++ suffix ++ "__" ++ encodedNamespace

theorem first_nonempty_jvm_name_after_trimming_quotes :
    selectJvmName [[], [34, 34], [34, 120, 34], [121]] = some [120] := by
  decide

theorem renders_facade_and_jvm_name_for_minimum_symbol_id :
    cFunctionSymbol (-2147483648) [⟨'a', true, true⟩]
      [⟨'٣', false, true⟩, ⟨'́', true, true⟩, ⟨'😀', false, false⟩]
      [⟨'-', false, false⟩, ⟨'名', true, true⟩]
      [[], [0xC3, 0xA9]] = "kk_fn__名__٣́__s2147483648__0x_2xc3a9" := by
  decide

theorem namespace_punctuation_has_distinct_encodings :
    encodeNamespaceComponent [97, 45, 98] ≠ encodeNamespaceComponent [97, 95, 98] := by
  decide

end ParserProofs.NativeCFunctionSymbol

end

section
set_option warningAsError true

namespace ParserProofs.NativeNameMangling

abbrev NMBytes := List UInt8

structure NMComponent where
  bytes : NMBytes
  characterCount : Nat
  deriving DecidableEq

structure NMInput where
  moduleName : NMBytes
  fqComponents : List NMComponent
  symbolKind : Nat
  declKind : Nat
  signature : NMBytes
  deriving DecidableEq

private def ascii (c : Char) : UInt8 :=
  UInt8.ofNat c.toNat

private def asciiBytes (s : String) : NMBytes :=
  s.toUTF8.toList

private def decimalBytes (n : Nat) : NMBytes :=
  asciiBytes (Nat.repr n)

private def nmJoin (separator : UInt8) : List NMBytes → NMBytes
  | [] => []
  | [part] => part
  | part :: rest => part ++ [separator] ++ nmJoin separator rest

private def nmEncodeComponent (component : NMComponent) : NMBytes :=
  decimalBytes component.characterCount ++ component.bytes

private def nmKindBytes (symbolKind declKind : Nat) : NMBytes :=
  match declKind with
  | 1 => asciiBytes "G"
  | 2 => asciiBytes "S"
  | _ =>
    match symbolKind with
    | 0 => asciiBytes "N"
    | 1 => asciiBytes "C"
    | 2 => asciiBytes "I"
    | 3 => asciiBytes "O"
    | 4 => asciiBytes "E"
    | 5 => asciiBytes "A"
    | 6 => asciiBytes "T"
    | 7 => asciiBytes "F"
    | 8 => asciiBytes "K"
    | 9 => asciiBytes "P"
    | 10 => asciiBytes "D"
    | 11 => asciiBytes "BF"
    | 12 => asciiBytes "Y"
    | 13 => asciiBytes "V"
    | 14 => asciiBytes "L"
    | _ => asciiBytes "B"

def nmBase (input : NMInput) : NMBytes :=
  asciiBytes "_KK_" ++ input.moduleName ++ asciiBytes "__" ++
    nmJoin (ascii '_') (input.fqComponents.map nmEncodeComponent) ++
    asciiBytes "__" ++ nmKindBytes input.symbolKind input.declKind ++
    asciiBytes "__" ++ input.signature

private def fnvStep (hash : UInt32) (byte : UInt8) : UInt32 :=
  (hash ^^^ UInt32.ofNat byte.toNat) * UInt32.ofNat 16777619

def nmFnv1a32 (bytes : NMBytes) : UInt32 :=
  bytes.foldl fnvStep (UInt32.ofNat 2166136261)

private def nmHexNibble (value : Nat) : UInt8 :=
  if value < 10 then UInt8.ofNat (48 + value) else UInt8.ofNat (87 + value)

private def nmHexByte (hash : Nat) (index : Nat) : UInt8 :=
  nmHexNibble (Nat.land (Nat.shiftRight hash ((7 - index) * 4)) 15)

def nmFnv1a32Hex (bytes : NMBytes) : NMBytes :=
  let hash := (nmFnv1a32 bytes).toNat
  (List.range 8).map (nmHexByte hash)

def nmMangle (input : NMInput) : NMBytes :=
  let base := nmBase input
  base ++ asciiBytes "__" ++ nmFnv1a32Hex base

theorem nmMangle_suffix_is_fnv1a32_of_base (input : NMInput) :
    nmMangle input = nmBase input ++ asciiBytes "__" ++ nmFnv1a32Hex (nmBase input) := by
  simp [nmMangle]

theorem nmGetter_component_kind_and_hash_layout :
    nmMangle {
      moduleName := asciiBytes "M"
      fqComponents := [⟨asciiBytes "p", 1⟩]
      symbolKind := 9
      declKind := 1
      signature := asciiBytes "_"
    } =
      asciiBytes "_KK_M__1p__G_____8cc42f6d" := by
  native_decide

theorem nmCombining_character_uses_supplied_character_count :
    nmBase {
      moduleName := asciiBytes "M"
      fqComponents := [⟨[0x65, 0xCC, 0x81], 1⟩]
      symbolKind := 7
      declKind := 0
      signature := asciiBytes "_"
    } = asciiBytes "_KK_M__1é__F___" := by
  native_decide

end ParserProofs.NativeNameMangling

end

section
namespace ParserProofs.NativeSymbolRefResolution

inductive Candidate where
  | zero
  | parameter
  | internalFunction
  | global
  | externalFunction
  deriving DecidableEq, Repr

inductive FailureAction where
  | continueSearch
  | returnZero
  deriving DecidableEq, Repr

def select (hasParameter hasInternalFunction hasGlobal hasExternalFunction : Bool) : Candidate :=
  if hasParameter then .parameter
  else if hasInternalFunction then .internalFunction
  else if hasGlobal then .global
  else if hasExternalFunction then .externalFunction
  else .zero

def failureAction : Candidate → FailureAction
  | .internalFunction => .continueSearch
  | _ => .returnZero

theorem parameter_has_highest_priority (hasInternalFunction hasGlobal hasExternalFunction : Bool) :
    select true hasInternalFunction hasGlobal hasExternalFunction = .parameter := rfl

theorem internal_function_precedes_global_and_external (hasGlobal hasExternalFunction : Bool) :
    select false true hasGlobal hasExternalFunction = .internalFunction := rfl

theorem global_precedes_external (hasExternalFunction : Bool) :
    select false false true hasExternalFunction = .global := rfl

theorem external_function_is_last_candidate :
    select false false false true = .externalFunction := rfl

theorem unavailable_candidates_resolve_to_zero :
    select false false false false = .zero := rfl

theorem failed_internal_function_continues_search :
    failureAction .internalFunction = .continueSearch := rfl

theorem failed_global_returns_zero :
    failureAction .global = .returnZero := rfl

theorem failed_external_function_returns_zero :
    failureAction .externalFunction = .returnZero := rfl

end ParserProofs.NativeSymbolRefResolution

end

section
set_option warningAsError true

namespace ParserProofs.NativeVTableRootABI

structure Candidate where
  vtableSlot : Nat
  nominalDistance : Option Nat
  symbolID : Nat
  hasRecoverableABI : Bool
  deriving BEq, Repr

def eligible (slot : Nat) (candidate : Candidate) : Bool :=
  candidate.vtableSlot == slot && candidate.nominalDistance.isSome && candidate.hasRecoverableABI

def outranks (candidate incumbent : Candidate) : Bool :=
  match candidate.nominalDistance, incumbent.nominalDistance with
  | some candidateDistance, some incumbentDistance =>
      candidateDistance > incumbentDistance ||
        (candidateDistance == incumbentDistance && candidate.symbolID > incumbent.symbolID)
  | some _, none => true
  | _, _ => false

private def consider (slot : Nat) (best : Option (Candidate × Nat))
    (entry : Candidate × Nat) : Option (Candidate × Nat) :=
  let (candidate, _) := entry
  if !eligible slot candidate then
    best
  else
    match best with
    | none => some entry
    | some (incumbent, _) => if outranks candidate incumbent then some entry else best

def selectRootCandidateIndex (slot : Nat) (candidates : List Candidate) : Option Nat :=
  (candidates.zipIdx.foldl (consider slot) none).map Prod.snd

end ParserProofs.NativeVTableRootABI

end

section
-- KUU-4899: nominal subtype alignment. Aligning a concrete class type to a
-- target constructor succeeds only along a valid inheritance path: identical
-- symbols align directly, reachable symbols through the lifted substitution,
-- and unreachable targets never align.

namespace ParserProofs

/-- The alignment decision for a nominal subtype/target pair. -/
inductive Alignment where
  /-- same class symbol: the type itself -/
  | direct
  /-- target reachable through inheritance: the lifted substitution -/
  | lifted
  /-- no valid path: alignment fails -/
  | reject

/-- The alignment decision mirroring `alignNominalSubtype`: nullability must
    be compatible first, then identity beats inheritance, and unreachable
    targets are rejected. -/
def alignNominal (nullabilityOk sameSymbol reachable : Bool) : Alignment :=
  if !nullabilityOk then .reject
  else if sameSymbol then .direct
  else if reachable then .lifted
  else .reject

/-- Unreachable types never align. -/
theorem unreachable_rejected (nullabilityOk sameSymbol : Bool) :
    alignNominal nullabilityOk sameSymbol false = .reject ∨ sameSymbol = true := by
  cases nullabilityOk <;> cases sameSymbol <;> simp [alignNominal]

/-- Incompatible nullability is always rejected, even for identical symbols. -/
theorem nullability_rejected (sameSymbol reachable : Bool) :
    alignNominal false sameSymbol reachable = .reject := rfl

/-- Identical symbols align directly without consulting reachability. -/
theorem same_symbol_direct (reachable : Bool) :
    alignNominal true true reachable = .direct := rfl

/-- Lifted alignment requires both reachability and distinct symbols. -/
theorem lifted_requires (nullabilityOk sameSymbol reachable : Bool)
    (h : alignNominal nullabilityOk sameSymbol reachable = .lifted) :
    nullabilityOk = true ∧ sameSymbol = false ∧ reachable = true := by
  cases nullabilityOk <;> cases sameSymbol <;> cases reachable <;> simp [alignNominal] at h ⊢

end ParserProofs

end
