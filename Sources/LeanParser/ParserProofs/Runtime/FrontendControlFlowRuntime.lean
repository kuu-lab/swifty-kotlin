import ParserProofs.FrontendControlFlow
import ParserProofs.Runtime.GenuineDeclarations
import ParserProofs.Runtime.TypeArgumentScans
import Std.Data.HashMap

-- Original module: ParserProofs.Runtime.BlockDispatch

set_option warningAsError true

namespace TypeArguments.FFI

inductive BlockDispatch where
  | eof | close | statement | constructor | declaration | recover
  deriving DecidableEq

structure BlockDispatchContext where
  isClassBody : Bool
  atBlockStart : Bool
  previous : Kind

def blockPriorityDispatch (input : Input) (index : Nat) (scope : BlockDispatchContext) :
    Option BlockDispatch :=
  let token := input.get index
  if token.kind = .eof then some .eof
  else if token.kind = .closeBrace then some .close
  else if labelStartsAt input index then some .statement
  else if scope.isClassBody && token.constructorKeyword then some .constructor
  else none

def blockNeedsPrefix (kind : Kind) (isClassBody : Bool) : Bool :=
  kind == .context || (!isClassBody && kind == .at)

def blockDeclarationBoundary (input : Input) (index : Nat) (scope : BlockDispatchContext) : Bool :=
  let token := input.get index
  token.newline || scope.atBlockStart || scope.previous == .semicolon || scope.previous == .closeBrace ||
    (scope.isClassBody && token.companionKeyword && (input.get (index + 1)).kind == .objectKeyword)

def blockDispatchAfterPrefix (input : Input) (index : Nat) (scope : BlockDispatchContext)
    (prefixVerdict : GenuineVerdict) : BlockDispatch :=
  let token := input.get index
  if isBareDeclarationStart token.kind && prefixVerdict == .declaration &&
      !objectExpressionAt input index && !anonymousFunctionAt input index &&
      blockDeclarationBoundary input index scope then .declaration
  else if shouldStopStatementBefore true token.newline token.kind then .recover
  else .statement

-- A missing result requests the existing declaration-prefix scan and its effects.
def blockDispatch (input : Input) (index : Nat) (scope : BlockDispatchContext)
    (prefixVerdict : Option GenuineVerdict) : Option BlockDispatch :=
  match blockPriorityDispatch input index scope with
  | some action => some action
  | none =>
    if blockNeedsPrefix (input.get index).kind scope.isClassBody then
      prefixVerdict.map (blockDispatchAfterPrefix input index scope)
    else some (blockDispatchAfterPrefix input index scope .declaration)

theorem blockDispatchAtEOF (terminal : (input.get index).kind = .eof) :
    blockDispatch input index scope prefixVerdict = some .eof := by
  simp [blockDispatch, blockPriorityDispatch, terminal]

theorem blockDispatchAtCloseBrace (terminal : (input.get index).kind = .closeBrace) :
    blockDispatch input index scope prefixVerdict = some .close := by
  simp [blockDispatch, blockPriorityDispatch, terminal]

theorem blockDispatchAfterRequestedProbe (requested : blockDispatch input index scope none = none) :
    blockDispatch input index scope (some verdict) =
      some (blockDispatchAfterPrefix input index scope verdict) := by
  cases priority : blockPriorityDispatch input index scope with
  | some action => simp [blockDispatch, priority] at requested
  | none =>
    by_cases needsPrefix : blockNeedsPrefix (input.get index).kind scope.isClassBody
    · simp [blockDispatch, priority, needsPrefix]
    · simp [blockDispatch, priority, needsPrefix] at requested

theorem blockDeclarationBoundaryIff :
    blockDeclarationBoundary input index scope = true ↔
      (input.get index).newline = true ∨ scope.atBlockStart = true ∨
      scope.previous = .semicolon ∨ scope.previous = .closeBrace ∨
      (scope.isClassBody = true ∧ (input.get index).companionKeyword = true ∧
        (input.get (index + 1)).kind = .objectKeyword) := by
  simp [blockDeclarationBoundary, Bool.or_assoc, Bool.and_assoc]

def encodeBlockDispatch : BlockDispatch → UInt64
  | .eof => 0
  | .close => 1
  | .statement => 2
  | .constructor => 3
  | .declaration => 4
  | .recover => 5

@[export kswiftk_lean_block_dispatch]
def blockDispatchFrom (context count start : USize) (flags : UInt8) (workLimit : UInt32) :
    IO UInt64 := do
  let input := callbackInput context count
  let index := start.toNat
  let scope : BlockDispatchContext :=
    ⟨flags &&& 1 != 0, flags &&& 2 != 0, decodeKind (flags >>> 2)⟩
  if let some action := blockDispatch input index scope none then
    return encodeBlockDispatch action
  let prefixVerdict ← runGenuineDeclarationAt context input index workLimit.toNat
  return encodeBlockDispatch (blockDispatchAfterPrefix input index scope prefixVerdict)

end TypeArguments.FFI

-- Original module: ParserProofs.Runtime.BlockNormalization
/-
Record-shaped block normalization plan for the generated scan binding.
Input words are the instruction kind bytes; the entry plan is emitted in
the trailing array. An empty plan (count zero) is reported with valid = 0
to match the original nil-on-empty contract.
-/

namespace ParserProofs.Runtime.BlockNormalization

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  entries : Array UInt64

private def decodeKind (byte : UInt64) : ParserProofs.BlockNormalization.InstructionKind :=
  match byte.toNat with
  | 0 => .beginBlock
  | 1 => .endBlock
  | 2 => .returnUnit
  | 3 => .returnValue
  | _ => .other

-- @describe word ParserProofs.Runtime.BlockNormalization.run
def run (input : Input) : Result :=
  let kinds := input.words.toList.map decodeKind
  let plan := ParserProofs.BlockNormalization.outputEntries kinds
  if plan.isEmpty then
    ⟨0, #[]⟩
  else
    ⟨1, (plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.BlockNormalization

-- Original module: ParserProofs.Runtime.CatchParameter
/-
Record-shaped catch parameter boundary scan for the generated scan binding.
-/

namespace ParserProofs.Runtime.CatchParameter

open ParserProofs

structure Input where
  tokens : Array UInt64
  annotationWidth : UInt64
  typeWidth : UInt64
  typeSuccess : UInt64

structure Result where
  hasOpenParen : Bool
  namePresent : Bool
  colonPresent : Bool
  diagDeclare : Bool
  diagExpectColon : Bool
  diagExpectType : Bool
  diagExpectClose : Bool
  consumed : UInt64

-- @describe word ParserProofs.Runtime.CatchParameter.run
def run (input : Input) : Result :=
  let outcome := catchParamScan {
    tokens := input.tokens.toList.map UInt64.toNat
    annotationWidth := input.annotationWidth.toNat
    typeWidth := input.typeWidth.toNat
    typeSuccess := input.typeSuccess != 0
  }
  ⟨outcome.hasOpenParen, outcome.namePresent, outcome.colonPresent,
   outcome.diagDeclare, outcome.diagExpectColon, outcome.diagExpectType,
   outcome.diagExpectClose, UInt64.ofNat outcome.consumed⟩

end ParserProofs.Runtime.CatchParameter

-- Original module: ParserProofs.Runtime.ContinuationBoundary

namespace ParserProofs.Runtime.ContinuationBoundary

structure Request where
  previous : List Nat
  nextFirst : UInt64
  nextSecond : UInt64
  oracle : UInt64

structure Decision where
  continues : Bool

-- @describe word ParserProofs.Runtime.ContinuationBoundary.run
@[inline] def run (request : Request) : Decision :=
  let scan := ParserProofs.cbScanPrevious request.previous
  ⟨ParserProofs.cbDecideWithUnclosed scan.last scan.penultimate scan.hasUnclosed scan.hasDoWhilePrefix
    request.nextFirst.toNat request.nextSecond.toNat request.oracle.toNat⟩

end ParserProofs.Runtime.ContinuationBoundary

-- Original module: ParserProofs.Runtime.ControlFlowBlocks
/-
Record-shaped control flow block assignment scan for the generated scan binding.
-/

namespace ParserProofs.Runtime.ControlFlowBlocks

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

private def natAt (values : Array UInt64) (index : Nat) : Nat :=
  (values.getD index 0).toNat

private def kindAt (values : Array UInt64) (index : Nat) : Nat :=
  natAt values (1 + index * 2)

private def targetAt (values : Array UInt64) (index : Nat) : Nat :=
  natAt values (2 + index * 2)

private def endsFallthrough (kind : Nat) : Bool :=
  kind == 2 || kind == 3 || kind == 4

private def kindFromNat (kind : Nat) : ParserProofs.ControlFlowBlocks.FlowKind :=
  match kind with
  | 1 => .label
  | 2 => .jump
  | 3 => .conditionalJump
  | 4 => .terminal
  | 5 => .blockMarker
  | _ => .other

def instructionAt (values : Array UInt64) (index : Nat) : ParserProofs.ControlFlowBlocks.FlowInstruction :=
  {
    kind := kindFromNat (natAt values (1 + index * 2))
    target := natAt values (2 + index * 2)
  }

/-- Linear-time implementation of the proof-level control-flow scan. Label lookups use
    a hash map and edges are appended directly instead of rebuilding list accumulators. -/
-- @describe word ParserProofs.Runtime.ControlFlowBlocks.run
def run (input : Input) : Result := Id.run do
  if input.words.size < 1 then
    return ⟨#[0, 0]⟩
  let instructionCount := natAt input.words 0
  if input.words.size != 1 + instructionCount * 2 then
    return ⟨#[0, 0]⟩
  if instructionCount == 0 then
    return ⟨#[0, 0]⟩

  let mut labelMap : Std.HashMap Nat Nat := {}
  for index in [0:instructionCount] do
    if kindAt input.words index == 1 then
      labelMap := labelMap.insert (targetAt input.words index) index

  let mut assignments := Array.mkEmpty instructionCount
  let mut current := 0
  for index in [0:instructionCount] do
    let assigned :=
      if index == 0 then 0
      else if kindAt input.words index == 1 || endsFallthrough (kindAt input.words (index - 1)) then current + 1
      else current
    assignments := assignments.push assigned
    current := assigned
  let totalBlocks := current + 1

  let mut edgeSources : Array UInt64 := #[]
  let mut edgeTargets : Array UInt64 := #[]
  for index in [0:instructionCount] do
    let block := assignments.getD index 0
    let isEnd := index + 1 == instructionCount || assignments.getD (index + 1) 0 != block
    if isEnd then
      let kind := kindAt input.words index
      let target := targetAt input.words index
      let targetBlock? : Option Nat := do
        let targetIndex ← labelMap[target]?
        if targetIndex < instructionCount then assignments[targetIndex]? else none
      if kind == 2 then
        if let some targetBlock := targetBlock? then
          edgeSources := edgeSources.push (UInt64.ofNat block)
          edgeTargets := edgeTargets.push (UInt64.ofNat targetBlock)
      else if kind == 3 then
        if let some targetBlock := targetBlock? then
          edgeSources := edgeSources.push (UInt64.ofNat block)
          edgeTargets := edgeTargets.push (UInt64.ofNat targetBlock)
        if block + 1 < totalBlocks then
          if targetBlock? != some (block + 1) then
            edgeSources := edgeSources.push (UInt64.ofNat block)
            edgeTargets := edgeTargets.push (UInt64.ofNat (block + 1))
      else if kind != 4 && block + 1 < totalBlocks then
        edgeSources := edgeSources.push (UInt64.ofNat block)
        edgeTargets := edgeTargets.push (UInt64.ofNat (block + 1))

  let mut output := Array.mkEmpty (2 + instructionCount + edgeSources.size * 2)
  output := output.push (UInt64.ofNat totalBlocks)
  output := output.push (UInt64.ofNat edgeSources.size)
  for assignment in assignments do
    output := output.push (UInt64.ofNat assignment)
  for index in [0:edgeSources.size] do
    output := output.push (edgeSources.getD index 0)
    output := output.push (edgeTargets.getD index 0)
  return ⟨output⟩

end ParserProofs.Runtime.ControlFlowBlocks

-- Original module: ParserProofs.Runtime.ControlFlowBodyDispatch

namespace TypeArguments.FFI

inductive ControlFlowBodyDispatch where
  | inlineBody | block | ifStatement | whenStatement | tryStatement | loop
  deriving DecidableEq

def dispatchControlFlowBody : Kind → ControlFlowBodyDispatch
  | .openBrace => .block
  | .ifKeyword => .ifStatement
  | .whenKeyword => .whenStatement
  | .tryKeyword => .tryStatement
  | .forKeyword | .whileKeyword | .doKeyword => .loop
  | _ => .inlineBody

theorem dispatchControlFlowBodyIff (kind : Kind) (dispatch : ControlFlowBodyDispatch) :
    dispatchControlFlowBody kind = dispatch ↔
      match dispatch with
      | .block => kind = .openBrace
      | .ifStatement => kind = .ifKeyword
      | .whenStatement => kind = .whenKeyword
      | .tryStatement => kind = .tryKeyword
      | .loop => kind ∈ [.forKeyword, .whileKeyword, .doKeyword]
      | .inlineBody =>
        kind ∉ [.openBrace, .ifKeyword, .whenKeyword, .tryKeyword,
          .forKeyword, .whileKeyword, .doKeyword] := by
  cases kind <;> cases dispatch <;> simp [dispatchControlFlowBody]

@[export kswiftk_lean_dispatch_control_flow_body]
def dispatchControlFlowBodyFrom (kind : UInt8) : UInt8 :=
  match dispatchControlFlowBody (decodeKind kind) with
  | .inlineBody => 0
  | .block => 1
  | .ifStatement => 2
  | .whenStatement => 3
  | .tryStatement => 4
  | .loop => 5

end TypeArguments.FFI

namespace ParserProofs.Runtime.ParserControlFlowBody

structure Input where
  kind : UInt8

structure Result where
  dispatch : UInt8

-- @describe scalar ParserProofs.Runtime.ParserControlFlowBody.run
def run (input : Input) : Result :=
  ⟨TypeArguments.FFI.dispatchControlFlowBodyFrom input.kind⟩

end ParserProofs.Runtime.ParserControlFlowBody

-- Original module: ParserProofs.Runtime.ControlFlowStatementEnd

namespace ParserProofs.Runtime.ControlFlowStatementEnd

open TypeArguments.FFI

def pendingIfsAfter (depth : GroupDepth) (kind : Kind) (pendingIfs : Nat) : Nat :=
  if depth.isNested then pendingIfs
  else match kind with
    | .ifKeyword => pendingIfs + 1
    | .elseKeyword => pendingIfs - 1
    | _ => pendingIfs

def scan (read : Nat → Kind) (index : Nat) (depth : GroupDepth) (pendingIfs : Nat) :
    Nat → Nat
  | 0 => index
  | fuel + 1 =>
    let kind := read index
    if !depth.isNested && kind == .elseKeyword && pendingIfs == 0 then index
    else scan read (index + 1) (depth.step kind) (pendingIfsAfter depth kind pendingIfs) fuel

theorem scanBounds (read : Nat → Kind) (index : Nat) (depth : GroupDepth)
    (pendingIfs fuel : Nat) :
    index ≤ scan read index depth pendingIfs fuel ∧
    scan read index depth pendingIfs fuel ≤ index + fuel := by
  induction fuel generalizing index depth pendingIfs with
  | zero => simp [scan]
  | succ fuel ih =>
    simp only [scan]
    split
    · omega
    · have bounds := ih (index + 1) (depth.step (read index))
          (pendingIfsAfter depth (read index) pendingIfs)
      exact ⟨by omega, by omega⟩

structure Input where
  tokens : Array UInt64

structure Result where
  endIndex : UInt64

-- @describe word ParserProofs.Runtime.ControlFlowStatementEnd.run
def run (input : Input) : Result :=
  let read i := decodeKind (input.tokens[i]?.getD 0).toUInt8
  ⟨(scan read 0 {} 0 input.tokens.size).toUInt64⟩

end ParserProofs.Runtime.ControlFlowStatementEnd

-- Original module: ParserProofs.Runtime.DoBodyScan
/-
Record-shaped brace-less do-body scan for the generated scan binding.
-/

namespace ParserProofs.Runtime.DoBodyScan

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  consumed : UInt64

-- @describe word ParserProofs.Runtime.DoBodyScan.run
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (dbsScanBody (input.tokens.toList.map UInt64.toNat))⟩

end ParserProofs.Runtime.DoBodyScan

/- One scalar inquiry for the three facts used while packing a brace-less
do body. Use the same label, boundary, and newline policies as the public
individual queries. -/
namespace ParserProofs.Runtime.DoBodyTokenFacts

open TypeArguments.FFI

structure Input where
  boundaryKind : UInt8
  splitKind : UInt8
  leadingNewline : Bool
  identifierLike : Bool
  nextAt : Bool

structure Result where
  stops : Bool
  splits : Bool

-- @describe scalar ParserProofs.Runtime.DoBodyTokenFacts.run
def run (input : Input) : Result :=
  let labelInput : TypeArguments.FFI.Input := {
    count := 2
    read := fun index =>
      if index = 0 then { identifierLike := input.identifierLike }
      else if index == 1 && input.nextAt then { kind := .at }
      else {}
  }
  ⟨!(labelStartsAt labelInput 0) &&
      shouldStopStatementBefore true input.leadingNewline (decodeKind input.boundaryKind),
    shouldSplitStatementOnNewline (decodeKind input.splitKind)⟩

end ParserProofs.Runtime.DoBodyTokenFacts

-- Original module: ParserProofs.Runtime.DoWhileScan
/-
Record-shaped do-while keyword scan for the generated word binding.
Input is the token-class array (the generated scan framing carries the count).
-/

namespace ParserProofs.Runtime.DoWhileScan

open ParserProofs

structure Input where
  tokens : Array UInt64
  startIndex : UInt64

structure Result where
  encoded : UInt64

-- @describe word ParserProofs.Runtime.DoWhileScan.run
def run (input : Input) : Result :=
  let classes : Nat → Nat := fun i =>
    if h : i < input.tokens.size then (input.tokens[i]).toNat else 0
  let result := dwsFindWhile classes input.tokens.size input.startIndex.toNat
  ⟨match result with
   | some i => UInt64.ofNat (i + 1)
   | none => 0⟩

end ParserProofs.Runtime.DoWhileScan

-- Original module: ParserProofs.Runtime.ExceptionGuard
/-
Record-shaped exception table planning for the generated word binding.
Input: count, then per-handler 7 words (startPc present/value, endPc present/value,
handlerPc present/value, typeIndex). Output: status header then entries —
[1] when unplannable, [0, count, per-entry start end handler type] otherwise.
-/

namespace ParserProofs.Runtime.ExceptionGuard

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  output : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def optional (words : Array UInt64) (presentIndex valueIndex : Nat) : Option Nat :=
  if wordAt words presentIndex != 0 then some (wordAt words valueIndex).toNat else none

private def readHandlers (words : Array UInt64) (count : Nat) : List ExceptionHandlerInput :=
  (List.range count).map fun i =>
    let base := 1 + i * 7
    { startPc := optional words base (base + 1)
      endPc := optional words (base + 2) (base + 3)
      handlerPc := optional words (base + 4) (base + 5)
      typeIndex := (wordAt words (base + 6)).toNat }

private def encodeEntry (entry : ExceptionTableEntry) : List UInt64 :=
  [UInt64.ofNat entry.startPc, UInt64.ofNat entry.endPc, UInt64.ofNat entry.handlerPc, UInt64.ofNat entry.typeIndex]

-- @describe word ParserProofs.Runtime.ExceptionGuard.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count * 7
  let handlers := readHandlers words count
  let output := match planTable handlers with
    | none => [1]
    | some entries => [0, UInt64.ofNat entries.length] ++ entries.flatMap encodeEntry
  ⟨if valid then 1 else 0, output.toArray⟩

end ParserProofs.Runtime.ExceptionGuard

-- Original module: ParserProofs.Runtime.FileLoop

set_option warningAsError true

namespace TypeArguments.FFI

inductive TopLevelDispatch where
  | packageHeader | importHeader | declaration | statement | eof
  deriving DecidableEq

def encodeTopLevelDispatch : TopLevelDispatch → UInt8
  | .packageHeader => 0
  | .importHeader => 1
  | .declaration => 2
  | .statement => 3
  | .eof => 4

def directTopLevelDispatch : Kind → TopLevelDispatch
  | .packageKeyword => .packageHeader
  | .importKeyword => .importHeader
  | .eof => .eof
  | kind => if isBareDeclarationStart kind then .declaration else .statement

def topLevelDispatchAfterLookahead (kind : Kind) (verdict : GenuineVerdict) : TopLevelDispatch :=
  if kind = .context then
    if verdict = .declaration then .declaration else .statement
  else if verdict = .overBudget then .statement else .declaration

def topLevelDispatch (kind : Kind) (probe : IO GenuineVerdict) : IO TopLevelDispatch := do
  if isAmbiguousDeclarationPrefix kind then
    return topLevelDispatchAfterLookahead kind (← probe)
  else
    return directTopLevelDispatch kind

theorem topLevelContextIsDeclarationIff :
    topLevelDispatchAfterLookahead .context verdict = .declaration ↔ verdict = .declaration := by
  cases verdict <;> simp [topLevelDispatchAfterLookahead]

theorem topLevelContextIsStatementIff :
    topLevelDispatchAfterLookahead .context verdict = .statement ↔ verdict ≠ .declaration := by
  cases verdict <;> simp [topLevelDispatchAfterLookahead]

theorem topLevelOtherAmbiguousIsStatementIff (notContext : kind ≠ .context) :
    topLevelDispatchAfterLookahead kind verdict = .statement ↔ verdict = .overBudget := by
  cases verdict <;> simp [topLevelDispatchAfterLookahead, notContext]

theorem topLevelDispatchUsesLookahead (ambiguous : isAmbiguousDeclarationPrefix kind = true) :
    topLevelDispatch kind probe = (do return topLevelDispatchAfterLookahead kind (← probe)) := by
  simp [topLevelDispatch, ambiguous]

theorem topLevelDispatchSkipsLookahead (unambiguous : isAmbiguousDeclarationPrefix kind = false) :
    topLevelDispatch kind probe = pure (directTopLevelDispatch kind) := by
  simp [topLevelDispatch, unambiguous]

theorem topLevelDispatchStopsAtEOF {input : Input} {index : Nat} (terminal : (input.get index).kind = .eof) :
    topLevelDispatch (input.get index).kind probe = pure .eof := by
  simp [terminal, topLevelDispatch, isAmbiguousDeclarationPrefix, directTopLevelDispatch]

theorem fileEOFLeavesCursorAndFinishesImports {input : Input} {index : Nat}
    (terminal : (input.get index).kind = .eof) (probe : IO GenuineVerdict) (parseItem : IO (Nat × Nat)) :
    (do
      let dispatch ← topLevelDispatch (input.get index).kind probe
      if dispatch = TopLevelDispatch.eof then
        return (index, countFinishedImportGroups pending [.eof])
      else parseItem) = pure (index, if pending then 1 else 0) := by
  simp [topLevelDispatchStopsAtEOF terminal, fileEOFFinishesExactlyPendingGroup] <;> rfl

theorem topLevelOverBudgetIsStatement (ambiguous : isAmbiguousDeclarationPrefix kind = true) :
    topLevelDispatch kind (pure .overBudget) = pure .statement := by
  rw [topLevelDispatchUsesLookahead ambiguous]
  by_cases context : kind = .context <;> simp [topLevelDispatchAfterLookahead, context] <;> rfl

def enumBodyStartsDeclaration (input : Input) (index : Nat) (probe : IO GenuineVerdict) : IO Bool := do
  let token := input.get index
  if token.constructorKeyword then return true
  match token.kind with
  | .at => return !enumEntryAfterAnnotations input index
  | .context => return (← probe) == .declaration
  | .modifier => return isBareDeclarationStart (input.get (index + 1)).kind
  | kind => return isBareDeclarationStart kind

theorem enumBodyConstructorStartsDeclaration (constructor : (input.get index).constructorKeyword = true) :
    enumBodyStartsDeclaration input index probe = pure true := by
  simp [enumBodyStartsDeclaration, constructor]

theorem enumBodyAnnotationDispatch (annotation : (input.get index).kind = .at)
    (notConstructor : (input.get index).constructorKeyword = false) :
    enumBodyStartsDeclaration input index probe = pure (!enumEntryAfterAnnotations input index) := by
  simp [enumBodyStartsDeclaration, annotation, notConstructor] <;> rfl

theorem enumBodyContextDispatch (context : (input.get index).kind = .context)
    (notConstructor : (input.get index).constructorKeyword = false) :
    enumBodyStartsDeclaration input index (pure verdict) = pure (verdict == .declaration) := by
  simp [enumBodyStartsDeclaration, context, notConstructor] <;> rfl

theorem enumBodyModifierDispatch (modifier : (input.get index).kind = .modifier)
    (notConstructor : (input.get index).constructorKeyword = false) :
    enumBodyStartsDeclaration input index probe = pure (isBareDeclarationStart (input.get (index + 1)).kind) := by
  simp [enumBodyStartsDeclaration, modifier, notConstructor] <;> rfl

inductive EnumBodyAction where
  | enumEntry | declaration | statement | separator | close | eof
  deriving DecidableEq

structure EnumBodyPlan where
  action : EnumBodyAction
  cursor : Nat
  entryListEnded : Bool
  deriving DecidableEq

def enumBodyActionCode : EnumBodyAction → Nat
  | .enumEntry => 0
  | .declaration => 1
  | .statement => 2
  | .separator => 3
  | .close => 4
  | .eof => 5

def encodeEnumBodyPlan (plan : EnumBodyPlan) : Nat :=
  enumBodyActionCode plan.action * 2 + (if plan.entryListEnded then 1 else 0)

inductive EnumBodyBoundary where
  | comma | semicolon | closeBrace
  deriving DecidableEq

def enumBodyBoundary : Kind → Option EnumBodyBoundary
  | .comma => some .comma
  | .semicolon => some .semicolon
  | .closeBrace => some .closeBrace
  | _ => none

def enumBodyPlanModel (input : Input) (index : Nat) (entryListEnded declarationStarts : Bool) : EnumBodyPlan :=
  let token := input.get index
  let boundary := enumBodyBoundary token.kind
  let result : EnumBodyAction × Bool :=
    if token.kind == .eof then (.eof, entryListEnded)
    else if boundary == some .closeBrace then (.close, entryListEnded)
    else if declarationStarts then (.declaration, entryListEnded)
    else if !entryListEnded && (token.identifierLike || enumEntryAfterAnnotations input index) then
      (.enumEntry, entryListEnded)
    else if boundary.isSome then
      (.separator, entryListEnded || boundary == some .semicolon)
    else
      (.statement, entryListEnded)
  ⟨result.1, index, result.2⟩

def enumBodyItemPlan (input : Input) (index : Nat) (entryListEnded : Bool)
    (probe : IO GenuineVerdict) : IO EnumBodyPlan := do
  let token := input.get index
  if token.kind == .eof || enumBodyBoundary token.kind == some .closeBrace then
    return enumBodyPlanModel input index entryListEnded false
  let declarationStarts ← enumBodyStartsDeclaration input index probe
  return enumBodyPlanModel input index entryListEnded declarationStarts

theorem enumBodyItemPlanStopsAtCloseBrace (close : (input.get index).kind = .closeBrace) :
    enumBodyItemPlan input index entryListEnded probe =
      pure ⟨.close, index, entryListEnded⟩ := by
  simp [enumBodyItemPlan, enumBodyPlanModel, close, enumBodyBoundary]

theorem enumBodyItemPlanStopsAtEOF (eof : (input.get index).kind = .eof) :
    enumBodyItemPlan input index entryListEnded probe =
      pure ⟨.eof, index, entryListEnded⟩ := by
  simp [enumBodyItemPlan, enumBodyPlanModel, eof]

theorem enumBodyPlanKeepsCursor (input : Input) (index : Nat) (entryListEnded declarationStarts : Bool) :
    (enumBodyPlanModel input index entryListEnded declarationStarts).cursor = index := by
  rfl

theorem enumBodyPlanStopsAtCloseBrace (close : (input.get index).kind = .closeBrace) :
    let plan := enumBodyPlanModel input index entryListEnded declarationStarts
    plan.action = .close ∧ plan.cursor = index ∧ plan.entryListEnded = entryListEnded := by
  simp [enumBodyPlanModel, close, enumBodyBoundary]

theorem enumBodyPlanStopsAtEOF (eof : (input.get index).kind = .eof) :
    let plan := enumBodyPlanModel input index entryListEnded declarationStarts
    plan.action = .eof ∧ plan.cursor = index ∧ plan.entryListEnded = entryListEnded := by
  simp [enumBodyPlanModel, eof]

theorem enumBodySemicolonEndsEntryList
    (semicolon : (input.get index).kind = .semicolon)
    (notIdentifier : (input.get index).identifierLike = false)
    (notDeclaration : declarationStarts = false) :
    let plan := enumBodyPlanModel input index entryListEnded declarationStarts
    plan.action = .separator ∧ plan.cursor = index ∧ plan.entryListEnded = true := by
  simp [enumBodyPlanModel, enumBodyBoundary, semicolon, notIdentifier, notDeclaration, enumEntryAfterAnnotations]

theorem enumBodyCommaPreservesEntryList
    (comma : (input.get index).kind = .comma)
    (notIdentifier : (input.get index).identifierLike = false)
    (notDeclaration : declarationStarts = false) :
    let plan := enumBodyPlanModel input index entryListEnded declarationStarts
    plan.action = .separator ∧ plan.cursor = index ∧ plan.entryListEnded = entryListEnded := by
  simp [enumBodyPlanModel, enumBodyBoundary, comma, notIdentifier, notDeclaration, enumEntryAfterAnnotations]

theorem enumBodyNamedIdentifierStartsEntry
    (identifier : (input.get index).kind = .identifier)
    (identifierLike : (input.get index).identifierLike = true)
    (notDeclaration : declarationStarts = false) :
    (enumBodyPlanModel input index false declarationStarts).action = .enumEntry := by
  simp [enumBodyPlanModel, enumBodyBoundary, identifier, identifierLike, notDeclaration, enumEntryAfterAnnotations]

theorem enumBodyIdentifierAfterEntryListIsStatement
    (identifier : (input.get index).kind = .identifier)
    (identifierLike : (input.get index).identifierLike = true)
    (notDeclaration : declarationStarts = false) :
    let plan := enumBodyPlanModel input index true declarationStarts
    plan.action = .statement ∧ plan.cursor = index ∧ plan.entryListEnded := by
  simp [enumBodyPlanModel, enumBodyBoundary, identifier, identifierLike, notDeclaration, enumEntryAfterAnnotations]

theorem enumBodyCompanionObjectStartsDeclaration
    (companion : (input.get index).kind = .companionKeyword)
    (notConstructor : (input.get index).constructorKeyword = false) :
    enumBodyStartsDeclaration input index probe = pure true := by
  simp [enumBodyStartsDeclaration, companion, notConstructor, isBareDeclarationStart] <;> rfl

@[export kswiftk_lean_genuine_declaration]
def genuineDeclarationFrom (context count start : USize) (mode : UInt8) (workLimit : UInt32) : IO UInt64 := do
  let input := callbackInput context count
  let scan := runGenuineDeclarationAt context input start.toNat workLimit.toNat
  if mode == 4 || mode == 5 then
    let plan ← enumBodyItemPlan input start.toNat (mode == 5) scan
    return (encodeEnumBodyPlan plan).toUInt64
  if mode == 3 then
    return if ← enumBodyStartsDeclaration input start.toNat scan then 1 else 0
  if mode != 0 then
    let stops ← genuineDeclarationBoundary input start.toNat scan
    return if stops then 1 else 0
  return match ← scan with
  | .notDeclaration => 0
  | .declaration => 1
  | .overBudget => 2

def fileItemAfterDispatch (dispatch : TopLevelDispatch) (kind : UInt8) : FileItem :=
  match dispatch with
  | .packageHeader => .directPackage
  | .importHeader => .importHeader
  | .declaration => topLevelDeclarationItem (decodeDeclarationNodeKind kind)
  | .statement => .topLevelStatement
  | .eof => .eof

def nextFileCursor (before expected actual limit : Nat) : Option Nat :=
  if actual = expected ∧ before < actual ∧ actual ≤ limit then some actual else none

theorem fileLoopContinuesOnlyWithProgress :
    nextFileCursor before expected actual limit = some next ↔
      next = actual ∧ actual = expected ∧ before < actual ∧ actual ≤ limit := by
  by_cases valid : actual = expected ∧ before < actual ∧ actual ≤ limit
  · rw [nextFileCursor, ite_eq_left valid, Option.some.injEq]
    exact ⟨fun same => ⟨same.symm, valid⟩, fun result => result.1.symm⟩
  · rw [nextFileCursor, ite_eq_right valid]
    constructor
    · intro impossible
      cases impossible
    · intro result
      exact (valid result.2).elim

theorem fileLoopStopsOnStalledCursor :
    nextFileCursor cursor expected cursor limit = none := by
  simp [nextFileCursor]

structure FileLoopCallbacks where
  probe : Nat → IO GenuineVerdict
  parse : TopLevelDispatch → IO (Nat × UInt8)
  emit : UInt8 → Nat → IO Nat

def finishFileLoop (flags : UInt8) (failed : Bool := false) : UInt64 :=
  (advanceFilePlacementFlags flags .eof).toUInt64 + if failed then 256 else 0

inductive FileLoopStep (cursor limit : Nat) where
  | done (result : UInt64)
  | advance (next : Nat) (flags : UInt8) (progress : cursor < next) (bounded : next ≤ limit)

@[noinline]
def fileLoopStep (input : Input) (callbacks : FileLoopCallbacks) (cursor : Nat) (flags : UInt8) :
    IO (FileLoopStep cursor input.count) := do
  let dispatch ← topLevelDispatch (input.get cursor).kind (callbacks.probe cursor)
  if dispatch = .eof then return .done (finishFileLoop flags)
  let (afterItem, kind) ← callbacks.parse dispatch
  if afterItem < cursor || input.count < afterItem then return .done (finishFileLoop flags true)
  let item := fileItemAfterDispatch dispatch kind
  let action := advanceFilePlacementFlags flags item
  let expected := fileSeparatorEnd input item afterItem
  let afterSeparators ← callbacks.emit action (expected - afterItem)
  let nextFlags := action &&& 15
  return match valid : nextFileCursor cursor expected afterSeparators input.count with
  | none => .done (finishFileLoop nextFlags true)
  | some next =>
    let ⟨same, _, progress, bounded⟩ := fileLoopContinuesOnlyWithProgress.mp valid
    .advance next nextFlags (same.symm ▸ progress) (same.symm ▸ bounded)

def runFileLoop (input : Input) (callbacks : FileLoopCallbacks) (cursor : Nat) (flags : UInt8) : Nat → IO UInt64
  | 0 => pure (finishFileLoop flags true)
  | remaining + 1 => do
    match ← fileLoopStep input callbacks cursor flags with
    | .done result => return result
    | .advance next nextFlags _ _ => runFileLoop input callbacks next nextFlags remaining

theorem fileLoopAtEOFDoesNotCallParseOrEmit {input : Input} {cursor : Nat}
    (terminal : (input.get cursor).kind = .eof) :
    runFileLoop input callbacks cursor flags (remaining + 1) = pure (finishFileLoop flags) := by
  simp [runFileLoop, fileLoopStep, topLevelDispatchStopsAtEOF terminal] <;> rfl

@[export kswiftk_lean_parse_file]
def parseFileFrom (context count start : USize) (work : UInt32) : IO UInt64 := do
  let input := callbackInput context count
  let callbacks : FileLoopCallbacks := {
    probe := fun index => runGenuineDeclarationAt context input index work.toNat
    parse := fun dispatch => do
      let result ← parseFileItem context (encodeTopLevelDispatch dispatch)
      return (result.toNat / 256, result.toUInt8)
    emit := fun action separators =>
      return (← emitFileItem context action separators.toUSize).toNat
  }
  runFileLoop input callbacks start.toNat 0 (count.toNat - start.toNat + 1)

end TypeArguments.FFI

-- Original module: ParserProofs.Runtime.FinallyCleanupPlan
/-
Record-shaped finally-cleanup plan for the generated scan binding.
Input layout `[scopeCount, destPos, scopeFlags...]`; malformed input reports
valid = 0. The plan indices are emitted in the trailing array.
-/

namespace ParserProofs.Runtime.FinallyCleanupPlan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  plan : Array UInt64

-- @describe word ParserProofs.Runtime.FinallyCleanupPlan.run
def run (input : Input) : Result :=
  let values := input.words.toList
  let inputAt := fun index => values.getD index 0
  if input.words.size < 2 then
    ⟨0, #[]⟩
  else
    let scopeCount := (inputAt 0).toNat
    let destPos := (inputAt 1).toNat
    if input.words.size != 2 + scopeCount then
      ⟨0, #[]⟩
    else
      let scopes := (List.range scopeCount).map fun index =>
        inputAt (2 + index) != 0
      let plan := ParserProofs.cleanupIndices scopes destPos
      ⟨1, (plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.FinallyCleanupPlan

-- Original module: ParserProofs.Runtime.ForHeaderBoundary
/-
Record-shaped for-header boundary scan for the generated scan binding.
Comma offsets are flattened into the trailing array; the stop code is
0 eof / 1 inKeyword / 2 rparen.
-/

namespace ParserProofs.Runtime.ForHeaderBoundary

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  stopCode : UInt64
  stopOffset : UInt64
  commas : Array UInt64

-- @describe word ParserProofs.Runtime.ForHeaderBoundary.run
def run (input : Input) : Result :=
  let result := fhScanForHeaderBoundary (input.tokens.toList.map UInt64.toNat)
  let stopCode : UInt64 := match result.stop with
    | .eof => 0
    | .inKeyword => 1
    | .rparen => 2
  ⟨stopCode, UInt64.ofNat result.stopOffset, result.commaOffsets.foldl (fun acc c => acc.push (UInt64.ofNat c)) #[]⟩

end ParserProofs.Runtime.ForHeaderBoundary

-- Original module: ParserProofs.Runtime.LoopExitInitialization
/-
Record-shaped loop exit initialization verdict for the generated word binding.
Input: count, then per-exit 1 when the variable is present and initialized on that exit.
-/

namespace ParserProofs.Runtime.LoopExitInitialization

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  confirmed : UInt8
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word ParserProofs.Runtime.LoopExitInitialization.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let exits := (List.range count).map fun index => wordAt words (1 + index) == 1
  ⟨if confirmedAtExits exits then 1 else 0, if valid then 1 else 0⟩

end ParserProofs.Runtime.LoopExitInitialization

-- Original module: ParserProofs.Runtime.TailScan
/-
Record-shaped tail scan decision for the generated word binding.
-/

namespace ParserProofs.Runtime.TailScan

open ParserProofs

structure Input where
  mode : UInt64
  tokenBits : UInt64
  nextTokenBits : UInt64
  stateBits : UInt64
  oracleBits : UInt64

structure Result where
  action : PTSAction

-- @describe scalar ParserProofs.Runtime.TailScan.run
def run (input : Input) : Result :=
  let decoded := ptsDecodeInput input.tokenBits.toNat input.nextTokenBits.toNat input.stateBits.toNat input.oracleBits.toNat
  ⟨ptsDecision input.mode.toNat decoded⟩

end ParserProofs.Runtime.TailScan

/- Local prefix only. Swift still owns CST mutation and supplies the genuine
declaration, block, delegation and suffix-sensitive oracles when needed. -/
namespace ParserProofs.Runtime.TailLocalScan

open ParserProofs TypeArguments.FFI

structure Input where
  tokenBits : UInt64
  nextTokenBits : UInt64
  stateBits : UInt64
  boundaryKind : UInt8
  previousKind : UInt8
  identifierLike : Bool
  nextAt : Bool
  fieldKeyword : Bool

structure Result where
  canStartTypeName : Bool
  stops : Bool
  backingField : Bool
  action : Option PTSAction
  postAction : Option PTSAction

-- @describe scalar ParserProofs.Runtime.TailLocalScan.run
def run (input : Input) : Result :=
  let i := ptsDecodeInput input.tokenBits.toNat input.nextTokenBits.toNat input.stateBits.toNat 0
  let localTokens : TypeArguments.FFI.Input := {
    count := 2
    read := fun index =>
      if index = 0 then { identifierLike := input.identifierLike, fieldKeyword := input.fieldKeyword }
      else if index = 1 then {
        kind := if input.nextAt then .at else if i.nextAssign then .assign else if i.nextColon then .colon else .eof
      }
      else {}
  }
  let typeName := i.stopsAtFunctionDelegation && canStartTypeNameAfter (decodeKind input.previousKind)
  let stops := i.atTopLevel && !(labelStartsAt localTokens 0) &&
    shouldStopStatementBefore i.inBlock i.tokLeadingNewline (decodeKind input.boundaryKind)
  let backing := explicitBackingFieldAt localTokens 0
  let resolved := { i with
    canStartTypeName := typeName
    expectsTypeName := i.functionTypeNameAfterAnnotation || typeName
    shouldStop := stops
    explicitBackingFieldStart := backing
  }
  let needsSwift := stops || (i.atTopLevel && i.tokAt)
    || (!i.inBlock && i.childrenNonEmpty && i.atTopLevel && i.tokLeadingNewline && i.tokThis)
    || (i.tokLBrace && i.atTopLevel &&
        ((i.allowClassDelegation && i.sawSupertypeColon) || (i.allowPropertyDelegation && i.sawAssignment)))
  let postKnown := i.inBlock || !i.nextLeadingNewline || (i.tokSemicolon && i.atTopLevel)
  ⟨typeName, stops, backing,
    if needsSwift then none else some (ptsPreAction resolved),
    if postKnown then some (ptsPostAction resolved) else none⟩

end ParserProofs.Runtime.TailLocalScan

-- Original module: ParserProofs.Runtime.ThrownChannelPlan
/-
Record-shaped thrown channel slot plan for the generated scalar binding.
-/

namespace ParserProofs.Runtime.ThrownChannelPlan

open ParserProofs.ThrownChannelPlan

structure Input where
  hasSlot : Bool
  hasResult : Bool
  hasCopyTarget : Bool

structure Result where
  plan : Plan

-- @describe scalar ParserProofs.Runtime.ThrownChannelPlan.run
def run (input : Input) : Result :=
  ⟨plan input.hasSlot input.hasResult input.hasCopyTarget⟩

end ParserProofs.Runtime.ThrownChannelPlan

-- Original module: ParserProofs.Runtime.TrailingLambdaAcceptance
/-
Record-shaped trailing-lambda acceptance for the generated scan binding.
-/

namespace ParserProofs.Runtime.TrailingLambdaAcceptance

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  accept : UInt64

-- @describe word ParserProofs.Runtime.TrailingLambdaAcceptance.run
def run (input : Input) : Result :=
  ⟨if tlaAccept (input.words.toList.map (·.toNat)) then 1 else 0⟩

end ParserProofs.Runtime.TrailingLambdaAcceptance

-- Original module: ParserProofs.Runtime.TryHandlerDecision
/-
Record-shaped try-handler acceptance decision for the generated word binding.
-/

namespace ParserProofs.Runtime.TryHandlerDecision

open ParserProofs

structure Input where
  current : UInt64
  next : UInt64

structure Result where
  isHandlerKeyword : UInt64
  accepts : UInt64

-- @describe word ParserProofs.Runtime.TryHandlerDecision.run
def run (input : Input) : Result :=
  let outcome := thDecide input.current.toNat input.next.toNat
  ⟨if outcome.isHandlerKeyword then 1 else 0, if outcome.accepts then 1 else 0⟩

end ParserProofs.Runtime.TryHandlerDecision

-- Original module: ParserProofs.Runtime.WhenBranchBodyConsumed
/-
Record-shaped scan counting the consumed prefix of a `when` branch body.
`words` is `[signedBodyEnd, signedStart(0), delimiterWord(0), ...]`.
-/

namespace ParserProofs.Runtime.WhenBranchBodyConsumed

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  consumed : UInt64

-- @describe word ParserProofs.Runtime.WhenBranchBodyConsumed.run
def run (input : Input) : Result :=
  if input.words.size == 0 || input.words.size % 2 != 1 then
    ⟨0⟩
  else
    let bodyEnd := (input.words.getD 0 0).toInt64
    let tokenCount := input.words.size / 2
    let tokens := (List.range tokenCount).map fun index =>
      ((input.words.getD (2 * index + 1) 0).toInt64,
       (input.words.getD (2 * index + 2) 0).toNat)
    ⟨UInt64.ofNat (wbScanConsumedCount bodyEnd tokens)⟩

end ParserProofs.Runtime.WhenBranchBodyConsumed

-- Original module: ParserProofs.Runtime.WhenBranchBodyEnd
/-
Record-shaped when-branch body end scan for the generated scan binding.
-/

namespace ParserProofs.Runtime.WhenBranchBodyEnd

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  endOffset : UInt64

-- @describe word ParserProofs.Runtime.WhenBranchBodyEnd.run
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (wbScanBodyEnd (input.words.toList.map (·.toNat)))⟩

end ParserProofs.Runtime.WhenBranchBodyEnd

-- Original module: ParserProofs.Runtime.WhenBranchHeader
/-
Record-shaped when-branch-header start decision for the generated scan binding.
-/

namespace ParserProofs.Runtime.WhenBranchHeader

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  accept : UInt64

-- @describe word ParserProofs.Runtime.WhenBranchHeader.run
def run (input : Input) : Result :=
  ⟨if whStartsBranchHeader (input.words.toList.map (·.toNat)) then 1 else 0⟩

end ParserProofs.Runtime.WhenBranchHeader

-- Original module: ParserProofs.Runtime.WhenCoverage
/-
Record-shaped when-coverage exhaustiveness decision for the generated scan binding.
Input layout: [candidateCount, candidates..., coveredCount, covered...]
(self-delimiting sections) with hasElse as a fixed parameter.
-/

namespace ParserProofs.Runtime.WhenCoverage

structure Input where
  words : Array UInt64
  hasElse : UInt64

structure Result where
  exhaustive : UInt64

private def decodeSections (words : Array UInt64) : List Nat × List Nat :=
  if words.size < 1 then ([], []) else
  let candidateCount := words[0]!.toNat
  let candidates := (words.extract 1 (1 + candidateCount)).toList.map (·.toNat)
  let coveredStart := 1 + candidateCount
  if words.size < coveredStart + 1 then (candidates, []) else
  let coveredCount := words[coveredStart]!.toNat
  let covered := (words.extract (coveredStart + 1) (coveredStart + 1 + coveredCount)).toList.map (·.toNat)
  (candidates, covered)

-- @describe word ParserProofs.Runtime.WhenCoverage.run
def run (input : Input) : Result :=
  let (candidates, covered) := decodeSections input.words
  ⟨if WhenCoverage.isExhaustive (input.hasElse != 0) candidates covered then 1 else 0⟩

end ParserProofs.Runtime.WhenCoverage

-- Original module: ParserProofs.Runtime.WhenCoverageInputSelectionFFI

set_option warningAsError true

namespace WhenCoverageInputSelection.FFI

@[export kswiftk_lean_when_coverage_input_selection_from_scalars]
def fromScalars
    (conditionKind conditionValue conditionTypeIsBoolean checksSubject hasTargetType isNegated isGuarded : UInt8) : IO UInt64 := do
  let actions := WhenCoverageInputSelection.selectInput
    conditionKind.toNat conditionValue.toNat conditionTypeIsBoolean.toNat checksSubject.toNat
    hasTargetType.toNat isNegated.toNat isGuarded.toNat
  return UInt64.ofNat actions

end WhenCoverageInputSelection.FFI

namespace ParserProofs.Runtime.WhenCoverageInputActions

structure Input where
  conditionKind : UInt8
  conditionValue : UInt8
  conditionTypeIsBoolean : UInt8
  checksSubject : UInt8
  hasTargetType : UInt8
  isNegated : UInt8
  isGuarded : UInt8

structure Result where
  actions : UInt8

-- @describe scalar ParserProofs.Runtime.WhenCoverageInputActions.run
def run (input : Input) : Result :=
  ⟨UInt8.ofNat (WhenCoverageInputSelection.selectInput
    input.conditionKind.toNat input.conditionValue.toNat input.conditionTypeIsBoolean.toNat
    input.checksSubject.toNat input.hasTargetType.toNat input.isNegated.toNat input.isGuarded.toNat)⟩

end ParserProofs.Runtime.WhenCoverageInputActions
