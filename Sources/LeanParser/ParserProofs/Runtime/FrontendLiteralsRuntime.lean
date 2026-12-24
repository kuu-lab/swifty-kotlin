import ParserProofs.FrontendLexer
import ParserProofs.FrontendLiterals
import ParserProofs.Runtime.FrontendLexerRuntime
import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans
import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.Runtime.ArrayListConstructorPlan

structure Input where
  argumentCount : UInt64
  signatureParameterCount : UInt64
  hasResolvedConstructor : Bool
  signatureParameterIsCollection : Bool
  firstArgumentIsCollection : Bool
  secondArgumentIsCollection : Bool

structure Result where
  dropSyntheticReceiver : Bool
  action : ParserProofs.ArrayListConstructorPlan.Action

-- @describe scalar ParserProofs.Runtime.ArrayListConstructorPlan.run
def run (input : Input) : Result :=
  let decision := ParserProofs.ArrayListConstructorPlan.plan {
    argumentCount := input.argumentCount.toNat
    signatureParameterCount := input.signatureParameterCount.toNat
    hasResolvedConstructor := input.hasResolvedConstructor
    signatureParameterIsCollection := input.signatureParameterIsCollection
    firstArgumentIsCollection := input.firstArgumentIsCollection
    secondArgumentIsCollection := input.secondArgumentIsCollection
  }
  {
    dropSyntheticReceiver := decision.dropSyntheticReceiver
    action := decision.action
  }

end ParserProofs.Runtime.ArrayListConstructorPlan


set_option warningAsError true

namespace TypeArguments.FFI

structure BracketResult where
  accepted : Bool
  endIndex : Nat
  deriving DecidableEq

inductive BracketStep where
  | parseElement (index : Nat)
  | continueAt (index : Nat)
  | closedAt (endIndex : Nat)
  | rejectedAt (endIndex : Nat)

def bracketStart (input : Input) (index : Nat) : BracketStep :=
  match (input.get index).kind with
  | .closeBracket => .closedAt (index + 1)
  | .eof => .rejectedAt index
  | _ => .parseElement index

def bracketAfterElement (input : Input) (element : BracketResult) : BracketStep :=
  if !element.accepted then .rejectedAt element.endIndex
  else
    match (input.get element.endIndex).kind with
    | .comma => .continueAt (element.endIndex + 1)
    | .closeBracket => .closedAt (element.endIndex + 1)
    | _ => .rejectedAt element.endIndex

def scanBracketModel (input : Input) (parseElement : Nat → BracketResult) (index : Nat) : Nat → BracketResult
  | 0 => ⟨false, index⟩
  | fuel + 1 =>
    match bracketStart input index with
    | .closedAt endIndex => ⟨true, endIndex⟩
    | .rejectedAt endIndex => ⟨false, endIndex⟩
    | .continueAt stopIndex => ⟨false, stopIndex⟩
    | .parseElement elementIndex =>
      match bracketAfterElement input (parseElement elementIndex) with
      | .continueAt nextIndex => scanBracketModel input parseElement nextIndex fuel
      | .closedAt endIndex => ⟨true, endIndex⟩
      | .rejectedAt endIndex => ⟨false, endIndex⟩
      | .parseElement stopIndex => ⟨false, stopIndex⟩

def scanBracket (input : Input) (parseElement : Nat → IO BracketResult) (index : Nat) : Nat → IO BracketResult
  | 0 => pure ⟨false, index⟩
  | fuel + 1 => do
    match bracketStart input index with
    | .closedAt endIndex => return ⟨true, endIndex⟩
    | .rejectedAt endIndex => return ⟨false, endIndex⟩
    | .continueAt stopIndex => return ⟨false, stopIndex⟩
    | .parseElement elementIndex =>
      let element ← parseElement elementIndex
      match bracketAfterElement input element with
      | .continueAt nextIndex => scanBracket input parseElement nextIndex fuel
      | .closedAt endIndex => return ⟨true, endIndex⟩
      | .rejectedAt endIndex => return ⟨false, endIndex⟩
      | .parseElement stopIndex => return ⟨false, stopIndex⟩

def scanBracketLiteral (input : Input) (parseElement : Nat → IO BracketResult) (start : Nat) : IO BracketResult :=
  scanBracket input parseElement start (input.count - start + 1)

def bracketInput (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index =>
    match kinds[index]? with
    | some kind => { kind := kind }
    | none => {}⟩

def identifierElement (input : Input) (index : Nat) : BracketResult :=
  if (input.get index).kind == .identifier then ⟨true, index + 1⟩ else ⟨false, index⟩

theorem bracketScanAcceptsEmpty :
    scanBracketModel (bracketInput [.closeBracket]) (fun _ => ⟨false, 0⟩) 0 2 = ⟨true, 1⟩ := by
  decide

theorem bracketScanAcceptsElementsAndTrailingComma :
    scanBracketModel (bracketInput [.identifier, .comma, .identifier, .comma, .closeBracket])
      (identifierElement (bracketInput [.identifier, .comma, .identifier, .comma, .closeBracket])) 0 6 = ⟨true, 5⟩ := by
  decide

theorem bracketScanRejectsEmptyElement :
    scanBracketModel (bracketInput [.comma, .closeBracket])
      (identifierElement (bracketInput [.comma, .closeBracket])) 0 3 = ⟨false, 0⟩ := by
  decide

theorem bracketScanRejectsAdjacentElementsAtSecondElement :
    scanBracketModel (bracketInput [.identifier, .identifier, .closeBracket])
      (identifierElement (bracketInput [.identifier, .identifier, .closeBracket])) 0 4 = ⟨false, 1⟩ := by
  decide

theorem bracketScanStopsAtEOFAfterComma :
    scanBracketModel (bracketInput [.identifier, .comma])
      (identifierElement (bracketInput [.identifier, .comma])) 0 3 = ⟨false, 2⟩ := by
  decide

theorem bracketScanStopsAtMissingCloseAfterElement :
    scanBracketModel (bracketInput [.identifier])
      (identifierElement (bracketInput [.identifier])) 0 2 = ⟨false, 1⟩ := by
  decide

theorem bracketScanConsumesCloseAfterElement :
    scanBracketModel (bracketInput [.identifier, .closeBracket])
      (identifierElement (bracketInput [.identifier, .closeBracket])) 0 3 = ⟨true, 2⟩ := by
  decide

@[extern "kswiftk_lean_parse_bracket_element"]
opaque parseBracketElement (context index : USize) : IO UInt64

def parseBracketElementAt (context : USize) (input : Input) (index : Nat) : IO BracketResult := do
  let raw ← parseBracketElement context index.toUSize
  let endIndex := (raw >>> 1).toNat
  if index ≤ endIndex && endIndex ≤ input.count then
    return ⟨raw &&& 1 != 0, endIndex⟩
  return ⟨false, index⟩

/-- Scan a bracket literal starting at `start` (the token after `[`).
Encodes `(endIndex - start) * 2 + accepted`. -/
@[export kswiftk_lean_scan_bracket_literal]
def scanBracketLiteralFrom (context count start : USize) : IO UInt64 := do
  let input := callbackInput context count
  let result ← scanBracketLiteral input (parseBracketElementAt context input) start.toNat
  return ((result.endIndex - start.toNat) * 2 + (if result.accepted then 1 else 0)).toUInt64

end TypeArguments.FFI


set_option warningAsError true

namespace CharacterLiteralRecovery.FFI

@[extern "kswiftk_lean_character_literal_recovery_byte"]
private opaque byteAt (base count index : USize) : UInt8

@[export kswiftk_lean_character_literal_recovery_scan]
def scanBytes (base count start : USize) : UInt64 :=
  let (endOffset, closed) := scan (fun index => byteAt base count index.toUSize) start.toNat (count.toNat - start.toNat)
  let closedBit : UInt64 := if closed then 1 else 0
  (endOffset.toUInt64 <<< 1) ||| closedBit

end CharacterLiteralRecovery.FFI


set_option warningAsError true

namespace ParserProofs.Runtime.CharacterLiteralScan

open CharacterLiteralRecovery (isLineBreak)
open LexerByteScans (SmallByteSlice scanUnicodeEscape scanUTF8Scalar)

inductive Problem where
  | unterminated
  | empty
  | incompleteEscape
  | invalidEscape
  | invalidUnicode
  | invalidUTF8
  | nonBMP
  | surplus
  deriving DecidableEq, Repr

structure Diagnostic where
  problem : Problem
  start : Nat
  stop : Nat
  deriving DecidableEq, Repr

structure Result where
  value : Fin 65536
  tokenEnd : Nat
  cursor : Nat
  diagnostics : List Diagnostic
  deriving DecidableEq, Repr

private def smallSlice (read : Nat → UInt8) (count start width : Nat) : SmallByteSlice :=
  let size := min width (count - start)
  let byteAt (index : Nat) := if index < size then read (start + index) else 0
  ⟨size, byteAt 0, byteAt 1, byteAt 2, byteAt 3, byteAt 4⟩

private structure Content where
  value : Fin 65536
  cursor : Nat
  diagnostic : Option Diagnostic := none

private def decodeContent (read : Nat → UInt8) (count start cursor : Nat) (first : UInt8) : Content :=
  if first == 0x5C then
    let escape := read (cursor + 1)
    if escape == 0x75 then
      match scanUnicodeEscape (smallSlice read count (cursor + 1) 5) with
      | some result => ⟨result.codeUnit, cursor + 6, none⟩
      | none => ⟨0, cursor + 2, some ⟨.invalidUnicode, cursor, min (cursor + 6) count⟩⟩
    else
      match LexerEscapes.simpleEscape escape.toNat with
      | some value => ⟨value, cursor + 2, none⟩
      | none => ⟨0, cursor + 2, some ⟨.invalidEscape, cursor, cursor + 2⟩⟩
  else if ascii : first.toNat < 128 then
    ⟨⟨first.toNat, by omega⟩, cursor + 1, none⟩
  else
    match scanUTF8Scalar (smallSlice read count cursor 4) with
    | none => ⟨0, cursor + 1, some ⟨.invalidUTF8, cursor, cursor + 1⟩⟩
    | some result =>
      let next := cursor + result.width.byteCount
      if fits : result.scalar < 65536 then
        ⟨⟨result.scalar, fits⟩, next, none⟩
      else
        ⟨0, next, some ⟨.nonBMP, start, min (next + 1) count⟩⟩

private def finish (read : Nat → UInt8) (count start : Nat) (content : Content) : Result :=
  let cursor := content.cursor
  let diagnostics := content.diagnostic.toList
  if cursor >= count || isLineBreak (read cursor) then
    ⟨content.value, cursor, cursor, diagnostics ++ [⟨.unterminated, start, cursor⟩]⟩
  else if read cursor == 0x27 then
    ⟨content.value, cursor + 1, cursor + 1, diagnostics⟩
  else
    let diagnostics := if content.diagnostic.isSome then diagnostics
      else [⟨.surplus, start, cursor + 1⟩]
    let (stop, closed) := CharacterLiteralRecovery.scan read cursor (count - cursor)
    let diagnostics := if closed then diagnostics
      else diagnostics ++ [⟨.unterminated, start, min (stop + 1) count⟩]
    ⟨content.value, stop, stop, diagnostics⟩

def scan (read : Nat → UInt8) (count start : Nat) : Result :=
  let cursor := start + 1
  if cursor >= count then
    ⟨0, cursor, cursor, [⟨.unterminated, start, cursor⟩]⟩
  else
    let first := read cursor
    if isLineBreak first then
      ⟨0, cursor, cursor, [⟨.unterminated, start, cursor⟩]⟩
    else if first == 0x27 then
      ⟨0, cursor + 1, cursor + 1, [⟨.empty, start, cursor + 1⟩]⟩
    else if first == 0x5C && cursor + 1 == count then
      ⟨0, count, cursor, [⟨.incompleteEscape, start, count⟩]⟩
    else
      finish read count start (decodeContent read count start cursor first)

@[extern "kswiftk_lean_char_literal_read_byte"]
private opaque readByte (buffer index : USize) : UInt8

@[extern "kswiftk_lean_char_literal_write_word"]
private opaque writeWord (buffer index : USize) (word : UInt64) : IO Unit

private def Problem.code : Problem → UInt64
  | .unterminated => 1
  | .empty => 2
  | .incompleteEscape => 3
  | .invalidEscape => 4
  | .invalidUnicode => 5
  | .invalidUTF8 => 6
  | .nonBMP => 7
  | .surplus => 8

@[export kswiftk_lean_char_literal_scan]
def scanBuffer (buffer count start output capacity : USize) : IO UInt64 := do
  if start >= count || readByte buffer start != 0x27 then
    return 0
  let read (index : Nat) := if index < count.toNat then readByte buffer index.toUSize else 0
  let result := scan read count.toNat start.toNat
  let written := 3 + 3 * result.diagnostics.length
  if capacity.toNat < written then
    return 0
  writeWord output 0 result.value.val.toUInt64
  writeWord output 1 result.tokenEnd.toUInt64
  writeWord output 2 result.cursor.toUInt64
  let mut index : USize := 3
  for diagnostic in result.diagnostics do
    writeWord output index diagnostic.problem.code
    writeWord output (index + 1) diagnostic.start.toUInt64
    writeWord output (index + 2) diagnostic.stop.toUInt64
    index := index + 3
  return written.toUInt64

end ParserProofs.Runtime.CharacterLiteralScan


set_option warningAsError true

namespace ParserProofs.Runtime.CollectionLiteralOfFFI

open ParserProofs.CollectionLiteralOf

@[export kswiftk_lean_collection_literal_of_invalid_site]
def invalidSite (isCompanionMember : UInt8) : UInt8 :=
  if invalidDeclarationSite (isCompanionMember != 0) then 1 else 0

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def decodeMember (flags : UInt64) : Member :=
  ⟨flags &&& 1 != 0, flags &&& 2 != 0, flags &&& 4 != 0⟩

structure Input where
  words : Array UInt64

structure Result where
  indices : Array UInt64

-- @describe word ParserProofs.Runtime.CollectionLiteralOfFFI.run
def run (input : Input) : Result :=
  ⟨(diagnosticTargets (input.words.toList.map decodeMember)).toArray.map UInt64.ofNat⟩

@[export kswiftk_lean_collection_literal_of_targets]
def targets (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let members : List Member := (List.range inputCount.toNat).map fun index =>
    decodeMember (readInput context (UInt64.ofNat index))
  let indices := diagnosticTargets members
  for (target, offset) in indices.zipIdx do
    writeOutput context (UInt64.ofNat offset) (UInt64.ofNat target)
  return UInt64.ofNat indices.length

end ParserProofs.Runtime.CollectionLiteralOfFFI

namespace ParserProofs.Runtime.CollectionLiteralOfInvalidSite

open ParserProofs.CollectionLiteralOf

structure Input where
  isCompanionMember : Bool

structure Result where
  invalid : Bool

-- @describe scalar ParserProofs.Runtime.CollectionLiteralOfInvalidSite.run
def run (input : Input) : Result :=
  ⟨invalidDeclarationSite input.isCompanionMember⟩

end ParserProofs.Runtime.CollectionLiteralOfInvalidSite

/-
Record-shaped Comparable Char compareTo lowering decision for the generated
scalar binding.
-/

namespace ParserProofs.Runtime.ComparableCharCompareTo

open ParserProofs.ComparableCharCompareTo

structure CompareToScalarInput where
  singleArgument : Bool
  compareToName : Bool
  knownComparableCallee : Bool
  receiverShape : ReceiverShape
  receiverNonEscaping : Bool
  safeCall : Bool
  receiverNullable : Bool

structure CompareToScalarResult where
  route : RewriteRoute
  unwrapReceiver : Bool
  nullableResult : Bool
  deferArgument : Bool

-- @describe scalar ParserProofs.Runtime.ComparableCharCompareTo.run
def run (input : CompareToScalarInput) : CompareToScalarResult :=
  let facts : Facts := {
    singleArgument := input.singleArgument
    compareToName := input.compareToName
    knownComparableCallee := input.knownComparableCallee
    receiverShape := input.receiverShape
    receiverNonEscaping := input.receiverNonEscaping
    safeCall := input.safeCall
    receiverNullable := input.receiverNullable
  }
  {
    route := route facts
    unwrapReceiver := unwrapReceiver facts
    nullableResult := usesNullableResult facts
    deferArgument := defersArgumentEvaluation facts
  }

end ParserProofs.Runtime.ComparableCharCompareTo


set_option warningAsError true

namespace ParserProofs.Runtime.ComparableCharComponents

open ParserProofs.ComparableCharComponents

structure ScanInput where
  bytes : ByteArray
  candidateCount : UInt64
  edgeCount : UInt64
  badCount : UInt64

structure ScanResult where
  words : Array UInt64

private def readU16LE (bytes : ByteArray) (offset : Nat) : Nat :=
  (bytes.get! offset).toNat + (bytes.get! (offset + 1)).toNat * 256

private def findRootCompressed (parents : Array Nat) (x : Nat) : Nat × Array Nat := Id.run do
  let mut curr := x
  let mut steps := 0
  let limit := parents.size + 1
  while steps < limit do
    let p := parents.getD curr curr
    if p == curr then
      break
    curr := p
    steps := steps + 1
  let root := curr
  let mut ps := parents
  curr := x
  steps := 0
  while steps < limit do
    let p := ps.getD curr curr
    if p == curr then
      break
    ps := ps.set! curr root
    curr := p
    steps := steps + 1
  return (root, ps)

-- @describe word ParserProofs.Runtime.ComparableCharComponents.run
def run (input : ScanInput) : ScanResult := Id.run do
  let count := input.candidateCount.toNat
  let edgeCount := input.edgeCount.toNat
  let badCount := input.badCount.toNat
  let bytes := input.bytes
  let totalBytes := bytes.size

  let mut parents : Array Nat := Array.mkEmpty count
  for i in [0:count] do
    parents := parents.push i

  for e in [0:edgeCount] do
    let off := e * 4
    if off + 4 > totalBytes then
      break
    let a := readU16LE bytes off
    let b := readU16LE bytes (off + 2)
    let (rootA, p1) := findRootCompressed parents a
    let (rootB, p2) := findRootCompressed p1 b
    parents := if rootA == rootB then p2 else p2.set! rootB rootA

  let badBase := edgeCount * 4
  let mut badRoots : Std.HashSet Nat := {}
  for bIdx in [0:badCount] do
    let off := badBase + bIdx * 2
    if off + 2 > totalBytes then
      break
    let node := readU16LE bytes off
    if node < count then
      let (root, pNext) := findRootCompressed parents node
      parents := pNext
      badRoots := badRoots.insert root

  let mut selected : Array Nat := #[]
  for i in [0:count] do
    let (root, pNext) := findRootCompressed parents i
    parents := pNext
    if !badRoots.contains root then
      selected := selected.push i

  let mut words : Array UInt64 := Array.mkEmpty (selected.size + 1)
  words := words.push (UInt64.ofNat selected.size)
  for idx in selected do
    words := words.push (UInt64.ofNat idx)
  return ⟨words⟩

end ParserProofs.Runtime.ComparableCharComponents


namespace ParserProofs.Runtime.ComparableCharEscape

open ParserProofs.ComparableCharEscape

structure EscapeInput where
  kind : UInt64
  flags : UInt64
  depth : UInt64
  declarationDepth : UInt64

structure EscapeResult where
  decision : UInt64

def useKinds : Array UseKind := #[
  .value, .statement, .memberReceiver, .equalOperand, .notEqualOperand,
  .lessThanOperand, .lessOrEqualOperand, .greaterThanOperand, .greaterOrEqualOperand,
  .otherBinaryOperand, .typeSubject, .whenSubject, .copySource, .assignmentValue,
  .compoundAssignment
]

-- @describe word ParserProofs.Runtime.ComparableCharEscape.run
def run (input : EscapeInput) : EscapeResult :=
  match useKinds[input.kind.toNat]? with
  | none => ⟨0xffffffffffffffff⟩
  | some kind =>
    let hasFlag := fun mask => (input.flags &&& mask) != 0
    let decision := classify {
      kind
      depth := input.depth.toNat
      declarationDepth := input.declarationDepth.toNat
      namedCompareTo := hasFlag 1
      singleArgument := hasFlag 2
      candidateTarget := hasFlag 4
      charValue := hasFlag 8
    }
    ⟨match decision with
      | .ignore => 0
      | .box => 1
      | .copy => 2⟩

end ParserProofs.Runtime.ComparableCharEscape

/-
Record-shaped flat string argument expansion for the generated word binding.
Input: count, then per-argument isString flag. Output: slot count, then
per-slot [width, array, field] triples.
-/

namespace ParserProofs.Runtime.FlatStringArgument

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  output : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def encodeSlot : FlatSlot → List UInt64
  | .single a => [1, UInt64.ofNat a, 0]
  | .field a f => [4, UInt64.ofNat a, UInt64.ofNat f]

-- @describe word ParserProofs.Runtime.FlatStringArgument.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let isString := (List.range count).map fun index => wordAt words (1 + index) != 0
  let plan := expandArguments isString
  let encoded := plan.flatMap encodeSlot
  ⟨if valid then 1 else 0, ([UInt64.ofNat plan.length] ++ encoded).toArray⟩

end ParserProofs.Runtime.FlatStringArgument

/-
Record-shaped flat string return restore decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.FlatStringReturn

structure RestoreScalarInput where
  resultIsAggregate : Bool
  bridgeable : Bool

structure RestoreScalarResult where
  mode : ParserProofs.RestoreMode

-- @describe scalar ParserProofs.Runtime.FlatStringReturn.run
def run (input : RestoreScalarInput) : RestoreScalarResult :=
  ⟨ParserProofs.restoreMode input.resultIsAggregate input.bridgeable⟩

end ParserProofs.Runtime.FlatStringReturn

/-
Record-shaped integer literal decode for the generated scan binding.
-/

open ParserProofs.IntegerLiteral

namespace ParserProofs.Runtime.IntegerLiteral

structure ScanInput where
  bytes : ByteArray
  kind : UInt8

structure ScanResult where
  outcome : UInt8
  bits : UInt64

-- @describe word ParserProofs.Runtime.IntegerLiteral.run
def run (input : ScanInput) : ScanResult :=
  let spelling := input.bytes.toList
  if input.kind == 4 then
    ⟨if isIntMinMagnitude spelling then 6 else 7, 0⟩
  else match input.kind with
  | 0 | 1 | 2 | 3 =>
    let literalKind : Kind := match input.kind with
      | 0 => .int
      | 1 => .long
      | 2 => .uint
      | _ => .ulong
    match decode literalKind spelling with
    | .int value => ⟨0, value.toInt64.toUInt64⟩
    | .long value => ⟨1, value.toInt64.toUInt64⟩
    | .uint value => ⟨2, UInt64.ofNat value⟩
    | .ulong value => ⟨3, UInt64.ofNat value⟩
    | .invalidMagnitude => ⟨4, 0⟩
    | .signedOverflow => ⟨5, 0⟩
  | _ => ⟨4, 0⟩

end ParserProofs.Runtime.IntegerLiteral


namespace ParserProofs.Runtime.LongBranchLiteralScan

open ParserProofs.LongBranchLiteralCandidates

structure Input where
  kinds : Array UInt64
  pairedCount : UInt64

structure Result where
  valid : Bool
  indices : Array UInt64

private def decodeKind : UInt64 → Option BranchKind
  | 0 => some .long
  | 1 => some .nothing
  | 2 => some .int
  | 3 => some .other
  | _ => none

-- @describe word ParserProofs.Runtime.LongBranchLiteralScan.run
def run (input : Input) : Result :=
  if input.pairedCount.toNat > input.kinds.size then
    ⟨false, #[]⟩
  else
    match input.kinds.toList.mapM decodeKind with
    | none => ⟨false, #[]⟩
    | some kinds => ⟨true, (candidates kinds input.pairedCount.toNat).map UInt64.ofNat |>.toArray⟩

end ParserProofs.Runtime.LongBranchLiteralScan


namespace ParserProofs.Runtime.RawStringLineEndings

structure Input where
  bytes : ByteArray

structure Result where
  byteCount : UInt64
  packedBytes : Array UInt64

-- @describe word ParserProofs.Runtime.RawStringLineEndings.run
def run (input : Input) : Result := Id.run do
  let bytes := _root_.RawStringLineEndings.normalize input.bytes
  let mut words := #[]
  let mut word : UInt64 := 0
  for i in [:bytes.size] do
    word := word ||| (bytes[i]!.toUInt64 <<< UInt64.ofNat (8 * (i % 8)))
    if i % 8 == 7 then
      words := words.push word
      word := 0
  if bytes.size % 8 != 0 then
    words := words.push word
  return ⟨bytes.size.toUInt64, words⟩

end ParserProofs.Runtime.RawStringLineEndings

/-
Record-shaped raw string quote-run body length for the generated scalar binding.
-/

namespace ParserProofs.Runtime.RawStringQuoteRun

open ParserProofs

structure Input where
  length : UInt64

structure Result where
  bodyEnd : UInt64

-- @describe word ParserProofs.Runtime.RawStringQuoteRun.run
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (RawStringQuoteRun.split input.length.toNat).bodyEnd⟩

end ParserProofs.Runtime.RawStringQuoteRun

/-
Record-shaped string-template scan for the generated scan binding.
Events are flattened (type, start, end) triples in the trailing array.
-/

namespace ParserProofs.Runtime.TemplateScan

open ParserProofs

structure Input where
  bytes : ByteArray
  pos : UInt64
  depth : UInt64

structure Result where
  stopReason : UInt64
  depthAtStop : UInt64
  events : Array UInt64

private def flattenEvents (events : List (Nat × Nat × Nat)) : Array UInt64 :=
  (events.map fun (ty, s, e) => [UInt64.ofNat ty, UInt64.ofNat s, UInt64.ofNat e]).flatten.toArray

-- @describe word ParserProofs.Runtime.TemplateScan.run
def run (input : Input) : Result :=
  match tsScanBody input.bytes.data.toList input.pos.toNat input.depth.toNat with
  | .pause d events => ⟨0, UInt64.ofNat d, flattenEvents events⟩
  | .terminal events => ⟨1, 0, flattenEvents events⟩

end ParserProofs.Runtime.TemplateScan
