import ParserProofs.FrontendDeclarations
import ParserProofs.Runtime.FrontendOperatorsRuntime
import ParserProofs.Runtime.TypeArgumentScans

-- Original module: ParserProofs.Runtime.ASTDeclarationModifierPrefix

namespace ParserProofs.Runtime.ASTDeclarationModifierPrefix

open ParserProofs.ASTDeclarationModifierPrefix

structure Input where
  words : Array UInt64
  target : UInt64

structure Result where
  stopIndex : UInt64
  targetIndexPlusOne : UInt64
  modifierCount : UInt64
  repeatedCount : UInt64
  indices : Array UInt64

-- @describe word ParserProofs.Runtime.ASTDeclarationModifierPrefix.run
def run (input : Input) : Result :=
  let tokens := input.words.toList.map fun word => decodeToken word.toNat
  let result := scan tokens input.target.toNat
  let indices := result.modifierIndices ++ result.repeatedIndices
  ⟨UInt64.ofNat result.stopIndex,
   UInt64.ofNat ((result.targetIndex.map (· + 1)).getD 0),
   UInt64.ofNat result.modifierIndices.length,
   UInt64.ofNat result.repeatedIndices.length,
   (indices.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.ASTDeclarationModifierPrefix

-- Original module: ParserProofs.Runtime.ASTModifiers
/-
Record-shaped AST modifier diagnostics for the generated scan binding.
The first input word is the site code; the rest are modifier codes.
Diagnostics are flattened (index, kind, partnerIndex) triples in the trailing array.
-/

namespace ParserProofs.Runtime.ASTModifiers

open ParserProofs.ASTModifiers

structure Input where
  words : Array UInt64
  site : UInt64

structure Result where
  status : UInt64
  triples : Array UInt64

private def decodeSite : UInt64 → Option Site
  | 0 => some (.local false)
  | 1 => some (.local true)
  | 2 => some (.parameter .function)
  | 3 => some (.parameter .inlineFunction)
  | 4 => some (.parameter .primaryParameter)
  | 5 => some (.parameter .primaryProperty)
  | 6 => some (.parameter .secondaryConstructor)
  | 7 => some (.parameter .setter)
  | 8 => some .localInterface
  | _ => none

private def encodeKind : DiagnosticKind → UInt64 × UInt64
  | .repeated => (0, 0)
  | .localInapplicable => (1, 0)
  | .immutableLateinit => (2, 0)
  | .valVar => (3, 0)
  | .setterVararg => (4, 0)
  | .inlineOnly => (5, 0)
  | .abstractProperty => (6, 0)
  | .parameterInapplicable => (7, 0)
  | .conflict partnerIndex => (8, UInt64.ofNat partnerIndex)
  | .localInterfaceFunctionInapplicable => (9, 0)
  | .localInterfaceClassInapplicable => (10, 0)
  | .localInterfaceInapplicable => (11, 0)

private def decodeModifiers (words : Array UInt64) : Option (List Modifier) :=
  words.toList.mapM fun w =>
    let code := w.toNat
    if valid : code < 31 then some ⟨code, valid⟩ else none

-- @describe word ParserProofs.Runtime.ASTModifiers.run
def run (input : Input) : Result :=
  match decodeSite input.site, decodeModifiers input.words with
  | some site, some modifiers =>
    let diagnostics := plan site modifiers
    ⟨0, (diagnostics.flatMap fun diagnostic =>
      let (kind, partnerIndex) := encodeKind diagnostic.kind
      [UInt64.ofNat diagnostic.index, kind, partnerIndex]).toArray⟩
  | _, _ => ⟨1, #[]⟩

end ParserProofs.Runtime.ASTModifiers

-- Original module: ParserProofs.Runtime.ConstructorDelegation
/-
Record-shaped constructor delegation diagnostic plan for the generated scan binding.
Input words are the delegation kind codes with hasPrimarySyntax/hasSuperclass as
fixed parameters. Diagnostics are emitted as byte codes in the trailing array.
-/

namespace ParserProofs.Runtime.ConstructorDelegation

open ParserProofs.ConstructorDelegation

structure Input where
  words : Array UInt64
  hasPrimarySyntax : UInt64
  hasSuperclass : UInt64

structure Result where
  diagnostics : Array UInt64

private def decodeKind (code : UInt64) : DelegationKind :=
  match code.toNat with
  | 1 => .thisCall
  | 2 => .superCall
  | _ => .omitted

private def encodeDiagnostic (diagnostic : DelegationDiagnostic) : UInt64 :=
  match diagnostic with
  | .none => 0
  | .missingSuperclass => 1
  | .delegationCycle => 2

-- @describe word ParserProofs.Runtime.ConstructorDelegation.run
def run (input : Input) : Result :=
  let kinds := input.words.toList.map decodeKind
  ⟨((diagnosticPlan (input.hasPrimarySyntax != 0) (input.hasSuperclass != 0) kinds).map encodeDiagnostic).toArray⟩

end ParserProofs.Runtime.ConstructorDelegation

-- Original module: ParserProofs.Runtime.ContextParamsScan
/-
Record-shaped context parameters scan for the generated word binding.
Output reproduces the original ABI layout: success flag, comma count, the
comma positions, then the closing index. Failure is the single word 0.
-/

namespace ParserProofs.Runtime.ContextParamsScan

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  output : Array UInt64

-- @describe word ParserProofs.Runtime.ContextParamsScan.run
def run (input : Input) : Result :=
  match cpScan (input.tokens.toList.map UInt64.toNat) with
  | .failure => ⟨#[0]⟩
  | .success commas closeIdx =>
    ⟨(([1, UInt64.ofNat commas.length] ++ commas.map UInt64.ofNat) ++ [UInt64.ofNat closeIdx]).toArray⟩

end ParserProofs.Runtime.ContextParamsScan

-- Original module: ParserProofs.Runtime.DeclarationIdentifiersFFI

namespace ParserProofs.Runtime.DeclarationIdentifiersFFI

@[export kswiftk_lean_declaration_identifier_spans]
def identifierSpans (bytes : ByteArray) : Array (Nat × Nat) :=
  ParserProofs.DeclarationIdentifiers.scan bytes

end ParserProofs.Runtime.DeclarationIdentifiersFFI

-- Original module: ParserProofs.Runtime.ExplicitTypeArgsScan
/-
Record-shaped explicit type arguments scan for the generated scan binding.
Input tokens are flat (class, width) pairs. Output positions are flattened
into the trailing array; status 0 = failure, 1 = success.
-/

namespace ParserProofs.Runtime.ExplicitTypeArgsScan

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  status : UInt64
  consumed : UInt64
  positions : Array UInt64

-- @describe word ParserProofs.Runtime.ExplicitTypeArgsScan.run
def run (input : Input) : Result :=
  let flat := input.tokens.toList.map UInt64.toNat
  let rec buildPairs (rest : List Nat) (acc : List (Nat × Nat)) : List (Nat × Nat) :=
    match rest with
    | c :: w :: tail => buildPairs tail ((c, w) :: acc)
    | _ => acc.reverse
  let tokens := buildPairs flat []
  match etScan tokens with
  | .failure => ⟨0, 0, #[]⟩
  | .success consumed positions =>
    ⟨1, UInt64.ofNat consumed, positions.foldl (fun acc p => acc.push (UInt64.ofNat p)) #[]⟩

end ParserProofs.Runtime.ExplicitTypeArgsScan

-- Original module: ParserProofs.Runtime.LocalNominalHeaderFFI

namespace ParserProofs.Runtime.LocalNominalHeaderFFI

open TypeArguments.FFI

def read (context : USize) (index : Nat) : LocalNominalHeader.Token :=
  let raw := readToken context index.toUSize
  let lex : LexToken := {
    kind := decodeKind raw.toUInt8
    identifierLike := raw &&& 512 != 0
    useSiteTarget := raw &&& 1024 != 0
  }
  ⟨lex, raw &&& 2048 != 0, raw &&& 4096 != 0⟩

@[export kswiftk_lean_local_nominal_header]
def scan (context count start : USize) : UInt64 :=
  match LocalNominalHeader.scan count.toNat (read context) start.toNat with
  | none => 0
  | some head => (2 * head.index + if head.hasName then 2 else 1).toUInt64

end ParserProofs.Runtime.LocalNominalHeaderFFI

-- Original module: ParserProofs.Runtime.PrimaryConstructorHeaderFFI

namespace ParserProofs.Runtime.PrimaryConstructorHeaderFFI

open TypeArguments.FFI

@[extern "kswiftk_lean_emit_primary_constructor_header_item"]
opaque emitItem (context : USize) (isAnnotation : UInt8)
    (start nameStart nameEnd argumentsStart endIndex : USize) : IO Unit

@[export kswiftk_lean_primary_constructor_header]
def scanFrom (context count start : USize) : IO UInt64 := do
  let scan := PrimaryConstructorHeader.scan (callbackInput context count) start.toNat
  for index in scan.modifiers do
    emitItem context 0 index.toUSize 0 0 0 0
  for range in scan.annotations do
    emitItem context 1 range.start.toUSize range.nameStart.toUSize range.nameEnd.toUSize
      range.argumentsStart.toUSize range.endIndex.toUSize
  return scan.stopIndex.toUInt64

end ParserProofs.Runtime.PrimaryConstructorHeaderFFI

-- Original module: ParserProofs.Runtime.SecondaryConstructorDelegation

namespace ParserProofs.Runtime.SecondaryConstructorDelegation

open TypeArguments.FFI

inductive DelegationKind where
  | this | super
  deriving DecidableEq

structure Scan where
  kind : DelegationKind
  keywordIndex : Nat
  arguments : Option (Nat × Nat)
  deriving DecidableEq

def afterParens (input : Input) (start : Nat) : Nat :=
  match scanBalancedDelimiter input start .openParen .closeParen with
  | .matched index => index + 1
  | .exhausted index | .missingOpen index => index

def scanArguments (input : Input) (start : Nat) : Option (Nat × Nat) :=
  if start < input.count && (input.get start).kind == .openParen then
    some (start + 1, afterParens input start)
  else none

def scan (input : Input) (parameterOpen : Nat) : Option Scan := do
  let afterParameters := afterParens input parameterOpen
  let keywordIndex := if (input.get afterParameters).kind == .colon then
    afterParameters + 1 else afterParameters
  if keywordIndex >= input.count then none else
    let kind ← match (input.get keywordIndex).kind with
      | .thisKeyword => some .this
      | .superKeyword => some .super
      | _ => none
    return ⟨kind, keywordIndex, scanArguments input (keywordIndex + 1)⟩

theorem scanRejectsExhaustedParameters
    (exhausted : afterParens input parameterOpen = input.count) :
    scan input parameterOpen = none := by
  simp only [scan, exhausted]
  split <;> simp

theorem scanSelectsAfterColon
    (colon : (input.get (afterParens input parameterOpen)).kind = .colon)
    (present : afterParens input parameterOpen + 1 < input.count)
    (keyword : (input.get (afterParens input parameterOpen + 1)).kind = .superKeyword) :
    scan input parameterOpen =
      some ⟨.super, afterParens input parameterOpen + 1,
        scanArguments input (afterParens input parameterOpen + 1 + 1)⟩ := by
  simp [scan, colon, Nat.not_le.mpr present, keyword]

theorem scanArgumentsIncludesClosingToken
    (present : start < input.count) (opening : (input.get start).kind = .openParen)
    (matched : scanBalancedDelimiter input start .openParen .closeParen = .matched closing) :
    scanArguments input start = some (start + 1, closing + 1) := by
  simp [scanArguments, present, opening, afterParens, matched]

theorem scanArgumentsUsesExhaustedEnd
    (present : start < input.count) (opening : (input.get start).kind = .openParen)
    (exhausted : scanBalancedDelimiter input start .openParen .closeParen = .exhausted endIndex) :
    scanArguments input start = some (start + 1, endIndex) := by
  simp [scanArguments, present, opening, afterParens, exhausted]

@[extern "kswiftk_lean_emit_secondary_constructor_delegation"]
opaque emitScan (context keywordIndex argumentsStart argumentsEnd : USize) : IO Unit

@[export kswiftk_lean_secondary_constructor_delegation]
def scanFrom (context count start : USize) : IO UInt64 := do
  let some result := scan (callbackInput context count) start.toNat | return 0
  let (argumentsStart, argumentsEnd) := result.arguments.getD (0, 0)
  emitScan context result.keywordIndex.toUSize argumentsStart.toUSize argumentsEnd.toUSize
  return match result.kind with
    | .this => 1
    | .super => 2

end ParserProofs.Runtime.SecondaryConstructorDelegation

-- Original module: ParserProofs.Runtime.WhereClauseScans

set_option warningAsError true

namespace TypeArguments.FFI

structure WhereClauseDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  template : Nat := 0
  deriving DecidableEq

def WhereClauseDepth.isAtTopLevel (depth : WhereClauseDepth) : Bool :=
  depth.angle == 0 && depth.paren == 0 && depth.bracket == 0 && depth.brace == 0

def WhereClauseDepth.track (depth : WhereClauseDepth) (kind : Kind) : WhereClauseDepth :=
  match kind with
  | .openAngle => { depth with angle := depth.angle + 1 }
  | .closeAngle => { depth with angle := depth.angle - 1 }
  | .openParen => { depth with paren := depth.paren + 1 }
  | .closeParen => { depth with paren := depth.paren - 1 }
  | .openBracket => { depth with bracket := depth.bracket + 1 }
  | .closeBracket => { depth with bracket := depth.bracket - 1 }
  | .openBrace => { depth with brace := depth.brace + 1 }
  | .closeBrace => { depth with brace := depth.brace - 1 }
  | .templateStart => { depth with template := depth.template + 1 }
  | .templateEnd => { depth with template := depth.template - 1 }
  | _ => depth

def isWhereClauseBoundBoundary (kind : Kind) : Bool :=
  kind == .comma || kind == .openBrace || kind == .semicolon || kind == .assign

def findWhereClauseStart (input : Input) (index : Nat) (depth : WhereClauseDepth) : Nat → Option Nat
  | 0 => none
  | work + 1 =>
    if index < input.count then
      let token := input.get index
      let nextDepth := depth.track token.kind
      if nextDepth.isAtTopLevel && token.kind == .whereKeyword then some index
      else findWhereClauseStart input (index + 1) nextDepth work
    else none

def scanTopLevelUntil (input : Input) (stop : Kind → Bool) (index : Nat)
    (depth : WhereClauseDepth) : Nat → Nat
  | 0 => index
  | work + 1 =>
    if index < input.count then
      let token := input.get index
      if depth.isAtTopLevel && stop token.kind then index
      else scanTopLevelUntil input stop (index + 1) (depth.track token.kind) work
    else index

structure WhereClauseName where
  index : Nat
  hasColon : Bool

def nextWhereClauseName (input : Input) (index : Nat) : Nat → Option WhereClauseName
  | 0 => none
  | work + 1 =>
    if index < input.count then
      let token := input.get index
      if token.kind == .openBrace || token.kind == .semicolon || token.kind == .assign then none
      else if token.identifierLike then
        some ⟨index, index + 1 < input.count && (input.get (index + 1)).kind == .colon⟩
      else nextWhereClauseName input (index + 1) work
    else none

theorem nextWhereClauseNameStopsAtBody (input : Input) (index work : Nat)
    (boundary : (input.get index).kind = .openBrace ∨ (input.get index).kind = .semicolon ∨
      (input.get index).kind = .assign) :
    nextWhereClauseName input index (work + 1) = none := by
  rcases boundary with brace | semicolon | assign
  · simp [nextWhereClauseName, brace]
  · simp [nextWhereClauseName, semicolon]
  · simp [nextWhereClauseName, assign]

theorem nextWhereClauseNameKeepsMissingColon (input : Input) (index work : Nat)
    (within : index < input.count)
    (notBrace : (input.get index).kind ≠ .openBrace)
    (notSemicolon : (input.get index).kind ≠ .semicolon)
    (notAssign : (input.get index).kind ≠ .assign)
    (name : (input.get index).identifierLike = true)
    (missingColon : (input.get (index + 1)).kind ≠ .colon) :
    nextWhereClauseName input index (work + 1) = some ⟨index, false⟩ := by
  simp [nextWhereClauseName, within, notBrace, notSemicolon, notAssign, name, missingColon]


def whereClauseBoundEnd (input : Input) (index : Nat) (depth : WhereClauseDepth) (work : Nat) : Nat :=
  scanTopLevelUntil input isWhereClauseBoundBoundary index depth work

theorem whereKeywordLeavesDepthUnchanged (depth : WhereClauseDepth) :
    depth.track .whereKeyword = depth := by
  rfl

theorem findWhereClauseStartStopsAtTopLevelWhere
    (within : index < input.count)
    (topLevel : depth.isAtTopLevel = true)
    (whereKeyword : (input.get index).kind = .whereKeyword) :
    findWhereClauseStart input index depth (work + 1) = some index := by
  simp [findWhereClauseStart, within, topLevel, whereKeyword, WhereClauseDepth.track]

theorem findWhereClauseStartSkipsNestedWhere
    (within : index < input.count)
    (nested : (depth.track .whereKeyword).isAtTopLevel = false)
    (whereKeyword : (input.get index).kind = .whereKeyword) :
    findWhereClauseStart input index depth (work + 1) =
      findWhereClauseStart input (index + 1) (depth.track .whereKeyword) work := by
  simp [findWhereClauseStart, within, nested, whereKeyword]

theorem whereClauseBoundEndStopsAtTopLevelBoundary
    (within : index < input.count)
    (topLevel : depth.isAtTopLevel = true)
    (boundary : isWhereClauseBoundBoundary (input.get index).kind = true) :
    whereClauseBoundEnd input index depth (work + 1) = index := by
  simp [whereClauseBoundEnd, scanTopLevelUntil, within, topLevel, boundary]

theorem whereClauseBoundEndIncludesNestedComma
    (within : index < input.count)
    (nested : depth.isAtTopLevel = false)
    (comma : (input.get index).kind = .comma) :
    whereClauseBoundEnd input index depth (work + 1) =
      whereClauseBoundEnd input (index + 1) (depth.track .comma) work := by
  simp [whereClauseBoundEnd, scanTopLevelUntil, within, nested, comma, isWhereClauseBoundBoundary]

theorem whereClauseBoundEndIncludesGenericArgumentComma
    (within : index < input.count)
    (angleDepth : depth.angle > 0)
    (comma : (input.get index).kind = .comma) :
    whereClauseBoundEnd input index depth (work + 1) =
      whereClauseBoundEnd input (index + 1) (depth.track .comma) work := by
  have nested : depth.isAtTopLevel = false := by
    simp [WhereClauseDepth.isAtTopLevel, Nat.ne_of_gt angleDepth]
  exact whereClauseBoundEndIncludesNestedComma within nested comma

end TypeArguments.FFI

-- Original module: ParserProofs.Runtime.LocalDeclarationTail

set_option warningAsError true

namespace TypeArguments.FFI

structure LocalTypeAnnotation where
  startIndex : Nat
  endIndex : Nat
  diagnosticIndex : Nat
  deriving DecidableEq

structure LocalInitializer where
  markerIndex : Nat
  isDelegated : Bool
  deriving DecidableEq

structure LocalDeclarationTail where
  annotation : Option LocalTypeAnnotation := none
  initializer : Option LocalInitializer := none
  deriving DecidableEq

private def isInitializerMarker (kind : Kind) : Bool :=
  kind == .assign || kind == .byKeyword

private def isAnnotationHeadBoundary (kind : Kind) : Bool :=
  kind == .colon || kind == .assign || kind == .semicolon

private def scanLocalBoundary (input : Input) (start : Nat) (stop : Kind → Bool) : Nat :=
  scanTopLevelUntil input stop start {} (input.count - start)

private def localKindAt (input : Input) (index : Nat) : Kind :=
  if index < input.count then (input.get index).kind else .nonToken

private def scanLocalAnnotation (input : Input) (colon : Nat) : LocalTypeAnnotation :=
  let start := colon + 1
  let endIndex := scanLocalBoundary input start (fun kind => isInitializerMarker kind || kind == .semicolon)
  ⟨start, endIndex, if endIndex < input.count then endIndex else colon⟩

private def scanLocalInitializer (input : Input) (start : Nat) : Option LocalInitializer :=
  let marker := scanLocalBoundary input start isInitializerMarker
  if marker < input.count then some ⟨marker, localKindAt input marker == .byKeyword⟩ else none

def scanLocalDeclarationTail (input : Input) : LocalDeclarationTail :=
  let first := scanLocalBoundary input 0 (fun kind => isAnnotationHeadBoundary kind || kind == .byKeyword)
  match localKindAt input first with
  | .colon =>
    let annotation := scanLocalAnnotation input first
    ⟨some annotation, scanLocalInitializer input annotation.endIndex⟩
  | .assign => ⟨none, some ⟨first, false⟩⟩
  | .byKeyword =>
    let next := scanLocalBoundary input (first + 1) isAnnotationHeadBoundary
    let annotation := if localKindAt input next == .colon then some (scanLocalAnnotation input next) else none
    ⟨annotation, some ⟨first, true⟩⟩
  | .semicolon => ⟨none, scanLocalInitializer input (first + 1)⟩
  | _ => {}

private def localInput (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index => { kind := kinds[index]?.getD .eof }⟩

example : scanLocalDeclarationTail (localInput
    [.colon, .identifier, .openAngle, .openParen, .identifier, .colon, .identifier,
      .closeParen, .identifier, .openAngle, .identifier, .closeAngle, .closeAngle, .byKeyword]) =
    ⟨some ⟨1, 13, 13⟩, some ⟨13, true⟩⟩ := by decide

example : scanLocalDeclarationTail (localInput [.colon, .semicolon, .assign]) =
    ⟨some ⟨1, 1, 1⟩, some ⟨2, false⟩⟩ := by decide

example : scanLocalDeclarationTail (localInput [.colon, .openAngle, .assign]) =
    ⟨some ⟨1, 3, 0⟩, none⟩ := by decide

example : scanLocalDeclarationTail (localInput [.byKeyword, .colon, .assign]) =
    ⟨some ⟨2, 2, 2⟩, some ⟨0, true⟩⟩ := by decide

@[extern "kswiftk_lean_write_local_declaration_tail"]
opaque writeLocalDeclarationTail (context annotationStart annotationEnd diagnosticIndex initializerMarker : USize) :
    IO Unit

@[export kswiftk_lean_local_declaration_tail]
def scanLocalDeclarationTailFrom (context count : USize) : IO UInt64 := do
  let plan := scanLocalDeclarationTail (callbackInput context count)
  let missing := count.toNat
  writeLocalDeclarationTail context
    (plan.annotation.map (·.startIndex) |>.getD missing).toUSize
    (plan.annotation.map (·.endIndex) |>.getD missing).toUSize
    (plan.annotation.map (·.diagnosticIndex) |>.getD missing).toUSize
    (plan.initializer.map (·.markerIndex) |>.getD missing).toUSize
  return if plan.initializer.any (·.isDelegated) then 1 else 0

end TypeArguments.FFI

-- Original module: ParserProofs.Runtime.LocalFunctionHeaderTail

set_option warningAsError true

namespace TypeArguments.FFI

private def startsLocalFunctionWhereClause (input : Input) (index : Nat) : Bool :=
  index + 2 < input.count && (input.get index).kind == .whereKeyword &&
    (input.get (index + 1)).identifierLike && (input.get (index + 2)).kind == .colon

private def isLocalFunctionBodyStart (kind : Kind) : Bool :=
  kind == .assign || kind == .openBrace

private def scanLocalFunctionBoundary (input : Input) (stop : Nat → Kind → Bool)
    (index : Nat) (depth : WhereClauseDepth) : Nat → Nat
  | 0 => index
  | work + 1 =>
    if index < input.count then
      let kind := (input.get index).kind
      if depth.isAtTopLevel && stop index kind then index
      else scanLocalFunctionBoundary input stop (index + 1) (depth.track kind) work
    else index

structure LocalFunctionHeaderTail where
  returnTypeEnd : Nat
  bodyStart : Nat
  deriving DecidableEq

def scanLocalFunctionHeaderTail (input : Input) (start : Nat) (allowsWhereClause : Bool) :
    LocalFunctionHeaderTail :=
  let returnTypeEnd :=
    if start < input.count && (input.get start).kind == .colon then
      scanLocalFunctionBoundary input
        (fun index kind => isLocalFunctionBodyStart kind ||
          (allowsWhereClause && kind == .whereKeyword && startsLocalFunctionWhereClause input index))
        (start + 1) {} (input.count - (start + 1))
    else start
  let bodyStart :=
    if allowsWhereClause && startsLocalFunctionWhereClause input returnTypeEnd then
      scanLocalFunctionBoundary input
        (fun _ kind => isLocalFunctionBodyStart kind || kind == .semicolon)
        (returnTypeEnd + 1) {} (input.count - (returnTypeEnd + 1))
    else returnTypeEnd
  ⟨returnTypeEnd, bodyStart⟩

private def localHeaderInput (tokens : List (Kind × Bool)) : Input :=
  ⟨tokens.length, fun index =>
    let (kind, identifierLike) := tokens[index]?.getD (.eof, false)
    { kind, identifierLike }⟩

example : scanLocalFunctionHeaderTail (localHeaderInput
    [(.colon, false), (.whereKeyword, true), (.whereKeyword, true), (.identifier, true),
     (.colon, false), (.identifier, true), (.comma, false), (.identifier, true),
     (.colon, false), (.identifier, true), (.openBrace, false)]) 0 true = ⟨2, 10⟩ := by decide

example : scanLocalFunctionHeaderTail (localHeaderInput
    [(.colon, false), (.openParen, false), (.whereKeyword, true), (.identifier, true),
     (.colon, false), (.identifier, true), (.openBrace, false), (.closeBrace, false),
     (.closeParen, false), (.assign, false)]) 0 true = ⟨9, 9⟩ := by decide

example : scanLocalFunctionHeaderTail (localHeaderInput
    [(.whereKeyword, true), (.identifier, true), (.colon, false), (.semicolon, false),
     (.assign, false)]) 0 true = ⟨0, 3⟩ := by decide

example : scanLocalFunctionHeaderTail (localHeaderInput
    [(.colon, false), (.whereKeyword, true), (.identifier, true), (.colon, false),
     (.identifier, true), (.assign, false)]) 0 false = ⟨5, 5⟩ := by decide

@[extern "kswiftk_lean_write_local_function_return_type_end"]
opaque writeLocalFunctionReturnTypeEnd (context endIndex : USize) : IO Unit

@[export kswiftk_lean_local_function_header_tail]
def localFunctionHeaderTailFrom (context count start : USize) (allowsWhereClause : UInt8) : IO UInt64 := do
  let tail := scanLocalFunctionHeaderTail (callbackInput context count) start.toNat (allowsWhereClause != 0)
  writeLocalFunctionReturnTypeEnd context tail.returnTypeEnd.toUSize
  return tail.bodyStart.toUInt64

end TypeArguments.FFI
