import ParserProofs.FrontendExpressionsClosures
import ParserProofs.Runtime.BalancedDelimiters
import ParserProofs.Runtime.TokenInput

-- Original module: ParserProofs.Runtime.AnonymousFunctionStart
/-
Record-shaped anonymous function start detection for the generated scan binding.
-/

namespace ParserProofs.Runtime.AnonymousFunctionStart

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  accepted : Bool

-- @describe word ParserProofs.Runtime.AnonymousFunctionStart.run
def run (input : Input) : Result :=
  ⟨afStartsAnonymousFunction (input.tokens.toList.map UInt64.toNat)⟩

end ParserProofs.Runtime.AnonymousFunctionStart

-- Original module: ParserProofs.Runtime.AnonymousFunctionStartFFI

/-!
FFI wrapper for anonymous-function literal start lookahead.
Input: `[count, word(0), ..., word(count-1)]`. Output: 1 when accepted, 0 otherwise.
-/
namespace ParserProofs.Runtime.AnonymousFunctionStartFFI

open ParserProofs

@[extern "kswiftk_lean_anonymous_function_start_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_anonymous_function_start_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_anonymous_function_start_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + count) then
    return failure
  let mut words : List Nat := []
  for i in [0:count] do
    words := (readWord context (UInt64.ofNat (1 + i))).toNat :: words
  writeWord context (if afStartsAnonymousFunction words.reverse then 1 else 0)
  return 1

open TypeArguments.FFI in
def contextFunctionKeywordOffset (input : Input) (offset : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    match (input.get offset).kind with
    | .modifier => contextFunctionKeywordOffset input (offset + 1) fuel
    | .funKeyword => some offset
    | _ => none

open TypeArguments.FFI in
def contextParameterFunctionOffset (input : Input) : Option Nat := do
  if (input.get 0).kind != .context then none else
    match scanBalancedDelimiter input 1 .openParen .closeParen with
    | .matched close =>
      let next := close + 1
      contextFunctionKeywordOffset input next (input.count - next)
    | .missingOpen _ | .exhausted _ => none

open TypeArguments.FFI in
theorem contextParameterFunctionRejectsUnclosedClause
    (unclosed : scanBalancedDelimiter input 1 .openParen .closeParen = .exhausted endIndex) :
    contextParameterFunctionOffset input = none := by
  simp [contextParameterFunctionOffset, unclosed]

open TypeArguments.FFI in
theorem contextFunctionKeywordOffsetFindsFun
    (accepted : contextFunctionKeywordOffset input offset fuel = some candidate) :
    (input.get candidate).kind = .funKeyword ∧ offset ≤ candidate ∧ candidate < offset + fuel := by
  induction fuel generalizing offset with
  | zero => simp [contextFunctionKeywordOffset] at accepted
  | succ fuel ih =>
    cases kind : (input.get offset).kind <;> simp [contextFunctionKeywordOffset, kind] at accepted
    · have facts := ih accepted
      exact ⟨facts.1, by omega, by omega⟩
    · subst candidate
      simp [kind]

@[export kswiftk_lean_context_parameter_function_offset]
def contextParameterFunctionOffsetFrom (context count : USize) : IO UInt64 :=
  return ((contextParameterFunctionOffset (TypeArguments.FFI.callbackInput context count)).getD 0).toUInt64

end ParserProofs.Runtime.AnonymousFunctionStartFFI

-- Original module: ParserProofs.Runtime.CallArgumentLambda

set_option warningAsError true

namespace TypeArguments.FFI

inductive CallArgumentExpressionStart where
  | expression | lambda | parenthesizedLambda
  deriving DecidableEq

def callArgumentExpressionStart (first second : Kind) : CallArgumentExpressionStart :=
  match first, second with
  | .openBrace, _ => .lambda
  | .openParen, .openBrace => .parenthesizedLambda
  | _, _ => .expression

theorem callArgumentStartsLambdaAtBrace :
    callArgumentExpressionStart .openBrace second = .lambda := rfl

theorem callArgumentStartsParenthesizedLambdaIff :
    callArgumentExpressionStart first second = .parenthesizedLambda ↔
      first = .openParen ∧ second = .openBrace := by
  cases first <;> simp [callArgumentExpressionStart]
  case openParen => cases second <;> decide

def parenthesizedLambdaFallback (start : Nat) (parsed : Bool) (next : Kind) : Option Nat :=
  if parsed && next == .closeParen then none else some start

theorem parenthesizedLambdaAcceptsWhenClosed :
    parenthesizedLambdaFallback start true .closeParen = none := rfl

theorem parenthesizedLambdaRewindsOnFailure :
    parenthesizedLambdaFallback start false next = some start := by
  simp [parenthesizedLambdaFallback]

theorem parenthesizedLambdaRewindsWithoutClose (unclosed : next ≠ .closeParen) :
    parenthesizedLambdaFallback start parsed next = some start := by
  simp [parenthesizedLambdaFallback, unclosed]

def CallArgumentExpressionStart.code : CallArgumentExpressionStart → Nat
  | .expression => 0
  | .lambda => 1
  | .parenthesizedLambda => 2

end TypeArguments.FFI

-- Original module: ParserProofs.Runtime.CallArgumentList

set_option warningAsError true

namespace TypeArguments.FFI

inductive CallArgumentListAction where
  | stop | parseArgument | consumeComma | reportEmptyAndContinue | reportEmptyAndStop | reportSeparator
  deriving DecidableEq

def beginCallArgumentList (kind : Kind) : CallArgumentListAction :=
  if kind == .closeParen then .stop else .parseArgument

def finishCallArgument (kind : Kind) (parsed advanced diagnosed : Bool) : CallArgumentListAction :=
  let missing := !parsed && (kind == .comma || advanced)
  if kind == .comma then
    if missing && !diagnosed then .reportEmptyAndContinue else .consumeComma
  else if missing then
    if diagnosed then .stop else .reportEmptyAndStop
  else if kind == .closeParen || kind == .nonToken then .stop
  else .reportSeparator

def CallArgumentListAction.consumesComma : CallArgumentListAction → Bool
  | .consumeComma | .reportEmptyAndContinue => true
  | _ => false

theorem emptyCallArgumentBeforeCommaIsDiagnosed :
    finishCallArgument .comma false advanced false = .reportEmptyAndContinue := by
  simp [finishCallArgument]

theorem existingCallArgumentDiagnosticIsPreserved :
    finishCallArgument .comma false advanced true = .consumeComma := by
  simp [finishCallArgument]

theorem trailingCallArgumentCommaIsAccepted :
    finishCallArgument .comma true advanced diagnosed = .consumeComma ∧
      finishCallArgument .closeParen false false diagnosed = .stop := by
  simp [finishCallArgument]

theorem emptyCallArgumentListLeavesCloseParen :
    beginCallArgumentList .closeParen = .stop := by
  simp [beginCallArgumentList]

theorem callArgumentListConsumesOnlyComma :
    (finishCallArgument kind parsed advanced diagnosed).consumesComma = true ↔ kind = .comma := by
  by_cases comma : kind = .comma
  · subst kind
    simp only [finishCallArgument, beq_self_eq_true, ↓reduceIte]
    split <;> simp [CallArgumentListAction.consumesComma]
  · simp only [finishCallArgument, comma, beq_iff_eq, ↓reduceIte, iff_false]
    split
    · split <;> simp [CallArgumentListAction.consumesComma]
    · split <;> simp [CallArgumentListAction.consumesComma]

theorem callArgumentListLeavesCloseParen :
    (finishCallArgument .closeParen parsed advanced diagnosed).consumesComma = false := by
  by_cases consumes : (finishCallArgument .closeParen parsed advanced diagnosed).consumesComma = true
  · simp [callArgumentListConsumesOnlyComma] at consumes
  · simp_all

def CallArgumentListAction.code : CallArgumentListAction → Nat
  | .stop => 0
  | .parseArgument => 1
  | .consumeComma => 2
  | .reportEmptyAndContinue => 3
  | .reportEmptyAndStop => 4
  | .reportSeparator => 5

inductive CallArgumentsCloseAction where
  | retain | consumeOne | reportAtOpeningParen

def closeCallArguments (kind : Kind) : CallArgumentsCloseAction :=
  match kind with
  | .closeParen => .consumeOne
  | .nonToken => .reportAtOpeningParen
  | _ => .retain

def CallArgumentsCloseAction.apply (action : CallArgumentsCloseAction) (cursor opening : Nat) :
    Nat × Option Nat :=
  match action with
  | .retain => (cursor, none)
  | .consumeOne => (cursor + 1, none)
  | .reportAtOpeningParen => (cursor, some opening)

theorem closeCallArgumentsConsumesOneParen :
    (closeCallArguments .closeParen).apply cursor opening = (cursor + 1, none) := rfl

theorem closeCallArgumentsReportsEndAtOpeningParen :
    (closeCallArguments .nonToken).apply cursor opening = (cursor, some opening) := rfl

theorem closeCallArgumentsRetainsOtherTokens (other : kind ≠ .closeParen) (present : kind ≠ .nonToken) :
    (closeCallArguments kind).apply cursor opening = (cursor, none) := by
  cases kind <;> simp_all [closeCallArguments, CallArgumentsCloseAction.apply]

def CallArgumentsCloseAction.code : CallArgumentsCloseAction → Nat
  | .retain => 0
  | .consumeOne => 1
  | .reportAtOpeningParen => 2

end TypeArguments.FFI

-- Original module: ParserProofs.Runtime.CallArgumentPrefix

set_option warningAsError true

namespace TypeArguments.FFI

structure CallArgumentPrefix where
  label : Option Nat
  isSpread : Bool
  expressionStart : Nat
  deriving DecidableEq

def scanCallArgumentPrefix (input : Input) (start : Nat) : CallArgumentPrefix :=
  let named := (input.get start).identifierLike && ((input.get (start + 1)).kind == .assign)
  let afterLabel := if named then start + 2 else start
  let isSpread := (input.get afterLabel).kind == .star
  ⟨if named then some start else none, isSpread, if isSpread then afterLabel + 1 else afterLabel⟩

theorem callArgumentLabelIff :
    (scanCallArgumentPrefix input start).label = some start ↔
      (input.get start).identifierLike = true ∧ (input.get (start + 1)).kind = .assign := by
  simp [scanCallArgumentPrefix]

theorem callArgumentNamedPrefix (eligible : (input.get start).identifierLike = true)
    (assign : (input.get (start + 1)).kind = .assign)
    (ordinary : (input.get (start + 2)).kind ≠ .star) :
    scanCallArgumentPrefix input start = ⟨some start, false, start + 2⟩ := by
  simp [scanCallArgumentPrefix, eligible, assign, ordinary]

theorem callArgumentSpreadPrefix (star : (input.get start).kind = .star)
    (notLabel : (input.get start).identifierLike = false) :
    scanCallArgumentPrefix input start = ⟨none, true, start + 1⟩ := by
  simp [scanCallArgumentPrefix, star, notLabel]

theorem callArgumentNamedSpreadPrefix (eligible : (input.get start).identifierLike = true)
    (assign : (input.get (start + 1)).kind = .assign)
    (star : (input.get (start + 2)).kind = .star) :
    scanCallArgumentPrefix input start = ⟨some start, true, start + 3⟩ := by
  simp [scanCallArgumentPrefix, eligible, assign, star]

theorem callArgumentWithoutPrefix (notStar : (input.get start).kind ≠ .star)
    (unnamed : (input.get start).identifierLike = false ∨ (input.get (start + 1)).kind ≠ .assign) :
    scanCallArgumentPrefix input start = ⟨none, false, start⟩ := by
  rcases unnamed with notLabel | notAssign
  · simp [scanCallArgumentPrefix, notStar, notLabel]
  · simp [scanCallArgumentPrefix, notStar, notAssign]

end TypeArguments.FFI

-- Original module: ParserProofs.Runtime.ControlFlowConditions

set_option warningAsError true

namespace TypeArguments.FFI

def conditionOpener (input : Input) (index depth : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    match (input.get index).kind with
    | .nonToken | .eof => none
    | .closeParen => conditionOpener input (index + 1) (depth + 1) fuel
    | .openParen =>
      if depth == 1 then
        if fuel == 0 then none else some (index + 1)
      else conditionOpener input (index + 1) (depth - 1) fuel
    | _ => conditionOpener input (index + 1) depth fuel

def trailingConditionOpener (input : Input) (limit : Nat) : Option Nat :=
  if (input.get 0).kind == .closeParen then conditionOpener input 1 1 (limit - 1)
  else none

def hasDirectDo (input : Input) (index : Nat) : Nat → Bool
  | 0 => false
  | fuel + 1 => (input.get index).kind == .doKeyword || hasDirectDo input (index + 1) fuel

def hasTopLevelDo (input : Input) (index : Nat) (depth : GroupDepth) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    let kind := (input.get index).kind
    if depth.paren == 0 && depth.bracket == 0 && depth.brace == 0 && kind == .doKeyword then true
    else hasTopLevelDo input (index - 1) (depth.step kind) fuel

def endsWithControlFlowCondition (input : Input) (syntaxChildren : Bool) : Bool :=
  let limit := if syntaxChildren then min 64 input.count else input.count
  match trailingConditionOpener input limit with
  | none => false
  | some opener =>
    match (input.get opener).kind with
    | .ifKeyword | .whenKeyword | .forKeyword | .catchKeyword => true
    | .whileKeyword =>
      if syntaxChildren then !(hasDirectDo input 0 input.count)
      else !(hasTopLevelDo input (input.count - 1) {} (input.count - (opener + 1)))
    | _ => false

theorem conditionOpenerStopsAtSyntaxNode (node : (input.get index).kind = .nonToken) :
    conditionOpener input index depth fuel = none := by
  cases fuel <;> simp [conditionOpener, node]

theorem conditionOpenerFindsOuterOpeningParen (opening : (input.get index).kind = .openParen) :
    conditionOpener input index 1 (fuel + 2) = some (index + 1) := by
  simp [conditionOpener, opening]

theorem conditionOpenerSkipsInnerOpeningParen (opening : (input.get index).kind = .openParen) :
    conditionOpener input index (depth + 2) (fuel + 1) =
      conditionOpener input (index + 1) (depth + 1) fuel := by
  have notOuter : depth + 2 ≠ 1 := by omega
  simp [conditionOpener, opening, notOuter]

theorem hasDirectDoFindsToken (input : Input) (index fuel offset : Nat)
    (within : offset < fuel) (token : (input.get (index + offset)).kind = .doKeyword) :
    hasDirectDo input index fuel = true := by
  induction fuel generalizing index offset with
  | zero => omega
  | succ fuel ih =>
    cases offset with
    | zero =>
      have atIndex : (input.get index).kind = .doKeyword := by simpa using token
      simp [hasDirectDo, atIndex]
    | succ offset =>
      have found := ih (index + 1) offset (by omega) (by simpa [Nat.add_assoc, Nat.add_comm 1] using token)
      simp [hasDirectDo, found]

theorem syntaxWhileContinuesIffNoDirectDo
    (opener : trailingConditionOpener input (min 64 input.count) = some index)
    (keyword : (input.get index).kind = .whileKeyword) :
    endsWithControlFlowCondition input true = true ↔ hasDirectDo input 0 input.count = false := by
  simp [endsWithControlFlowCondition, opener, keyword]

theorem syntaxDoWhileDoesNotContinue
    (opener : trailingConditionOpener input (min 64 input.count) = some index)
    (keyword : (input.get index).kind = .whileKeyword)
    (within : offset < input.count) (doToken : (input.get offset).kind = .doKeyword) :
    endsWithControlFlowCondition input true = false := by
  have found := hasDirectDoFindsToken input 0 input.count offset within (by simpa using doToken)
  simp [endsWithControlFlowCondition, opener, keyword, found]

theorem flatWhileContinuesIffNoTopLevelDo
    (opener : trailingConditionOpener input input.count = some index)
    (keyword : (input.get index).kind = .whileKeyword) :
    endsWithControlFlowCondition input false = true ↔
      hasTopLevelDo input (input.count - 1) {} (input.count - (index + 1)) = false := by
  simp [endsWithControlFlowCondition, opener, keyword]

theorem hasTopLevelDoAtStart (token : (input.get index).kind = .doKeyword) :
    hasTopLevelDo input index {} (fuel + 1) = true := by
  simp [hasTopLevelDo, token]

end TypeArguments.FFI

-- Original module: ParserProofs.Runtime.ClosureCapturePlan
/-
Record-shaped closure capture decision for the generated word binding.
Counts and offsets are full-width words so layouts with 65536 or more
captures round-trip without packing losses.
-/

namespace ParserProofs.Runtime.ClosureCapturePlan

structure CaptureScalarInput where
  captureCount : UInt64
  captureIndex : UInt64

structure CaptureScalarResult where
  slotCount : UInt64
  fieldOffset : UInt64
  valid : Bool

-- @describe word ParserProofs.Runtime.ClosureCapturePlan.run
def run (input : CaptureScalarInput) : CaptureScalarResult :=
  ⟨UInt64.ofNat (ParserProofs.slotCount input.captureCount.toNat),
   UInt64.ofNat (ParserProofs.fieldOffset input.captureIndex.toNat),
   ParserProofs.validIndex ⟨input.captureCount.toNat, input.captureIndex.toNat⟩⟩

end ParserProofs.Runtime.ClosureCapturePlan

-- Original module: ParserProofs.Runtime.ClosureWritesPreserve
/-
Record-shaped closure write preservation verdict for the generated word binding.
Input: count, then per-write flags (bit0 deferred, 1 hasValue, 2 capturesEmpty, 3 typeOk, 4 subtypeOk).
-/

namespace ParserProofs.Runtime.ClosureWritesPreserve

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  preserve : UInt8
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word ParserProofs.Runtime.ClosureWritesPreserve.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let writes := (List.range count).map fun index =>
    let flags := wordAt words (1 + index)
    (⟨flags % 2 == 1, (flags / 2) % 2 == 1, (flags / 4) % 2 == 1,
      (flags / 8) % 2 == 1, (flags / 16) % 2 == 1⟩ : WriteEvidence)
  ⟨if closureWritesPreserve writes then 1 else 0, if valid then 1 else 0⟩

end ParserProofs.Runtime.ClosureWritesPreserve

-- Original module: ParserProofs.Runtime.ExpressionAnnotationConcatenation
namespace ParserProofs.Runtime.ExpressionAnnotationConcatenation

structure Input where
  tokens : ByteArray

structure Result where
  argumentIndices : Array UInt64

/- Tokens start after the opening '('. Tags 1 through 8 are ( ) [ ] { } , +. -/
-- @describe word ParserProofs.Runtime.ExpressionAnnotationConcatenation.run
def run (input : Input) : Result := Id.run do
  let mut paren : Nat := 1
  -- Unmatched closers keep later commas nested until the corresponding depth recovers.
  let mut bracket : Int := 0
  let mut brace : Int := 0
  let mut argument : UInt64 := 0
  let mut hasPlus := false
  let mut argumentIndices := #[]
  for token in input.tokens do
    match token with
    | 1 => paren := paren + 1
    | 2 => paren := paren - 1
    | 3 => bracket := bracket + 1
    | 4 => bracket := bracket - 1
    | 5 => brace := brace + 1
    | 6 => brace := brace - 1
    | 7 =>
      if paren == 1 && bracket == 0 && brace == 0 then
        argument := argument + 1
        hasPlus := false
    | 8 =>
      if !hasPlus then
        argumentIndices := argumentIndices.push argument
        hasPlus := true
    | _ => pure ()
    if paren == 0 then break
  return ⟨argumentIndices⟩

end ParserProofs.Runtime.ExpressionAnnotationConcatenation

-- Original module: ParserProofs.Runtime.ExpressionStart
/-
Record-shaped expression-start decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.ExpressionStart

open ParserProofs.ExpressionStart

structure Input where
  token : UInt8

structure Result where
  canStart : UInt8

-- @describe scalar ParserProofs.Runtime.ExpressionStart.run
def run (input : Input) : Result :=
  ⟨if canStartExpression (inputFromCode input.token.toNat) then 1 else 0⟩

end ParserProofs.Runtime.ExpressionStart

-- Original module: ParserProofs.Runtime.FreshFlowOwnership

namespace ParserProofs.Runtime.FreshFlowOwnership

open ParserProofs.FreshFlowOwnership

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt8
  functions : Array UInt64

private abbrev Reader := ReaderT (Array UInt64) (StateT Nat Option)

private def word : Reader Nat := do
  let words ← read
  let cursor ← get
  let value ← words[cursor]?
  set (cursor + 1)
  return value.toNat

private def index (limit : Nat) : Reader Nat := do
  let value ← word
  guard (value < limit)
  return value

private def count : Reader Nat := do
  let length ← word
  let words ← read
  let cursor ← get
  guard (length ≤ words.size - cursor)
  return length

private def indices (limit : Nat) : Reader (List Nat) := do
  let count ← count
  let mut values := []
  for _ in [:count] do
    values := (← index limit) :: values
  return values.reverse

-- Each function has a local value count followed by a length-prefixed stream of
-- facts. Call-result facts carry the callee index only for inferred ownership.
private def readFunction (functionCount : Nat) : Reader Function := do
  let valueCount ← word
  let length ← count
  guard (valueCount ≤ length)
  let stop := (← get) + length
  let mut copies := Array.replicate valueCount ([] : List Nat)
  let mut function : Function := { copies := #[] }
  for _ in [:length] do
    if (← get) ≥ stop then break
    match ← word with
    | 0 => function := { function with roots := (← index valueCount) :: function.roots }
    | 1 =>
      let value ← index valueCount
      let callee ← index functionCount
      function := { function with callResults := (value, callee) :: function.callResults }
    | 2 =>
      function := { function with borrowedWrites := (← index valueCount) :: function.borrowedWrites }
    | 3 =>
      let source ← index valueCount
      let target ← index valueCount
      copies := copies.modify source (target :: ·)
    | 4 => function := { function with returns := (← index valueCount) :: function.returns }
    | 5 => function := { function with hasOtherReturn := true }
    | 6 =>
      function := { function with escapingValues := (← index valueCount) :: function.escapingValues }
    | _ => failure
  guard ((← get) = stop)
  return { function with copies }

-- Module layout: function count, declaration order, then a caller list and
-- function record per symbol. Each index list is prefixed by its length.
private def readModule : Reader (List Nat) := do
  let functionCount ← count
  let declarationOrder ← indices functionCount
  let mut callers := Array.mkEmpty functionCount
  let mut functions := Array.mkEmpty functionCount
  for _ in [:functionCount] do
    callers := callers.push (← indices functionCount)
    functions := functions.push (← readFunction functionCount)
  guard ((← get) = (← read).size)
  return infer functions callers declarationOrder

-- @describe word ParserProofs.Runtime.FreshFlowOwnership.run
def run (input : Input) : Result :=
  match (readModule.run input.words).run 0 with
  | some (functions, _) => ⟨1, (functions.map Nat.toUInt64).toArray⟩
  | none => ⟨0, #[]⟩

end ParserProofs.Runtime.FreshFlowOwnership

-- Original module: ParserProofs.Runtime.InnermostExpr
/-
Record-shaped innermost expression search for the generated scan binding.
Entries are flat (start, end, id) triplets; status 1 + exprID on hit, status 0 otherwise.
-/

namespace ParserProofs.Runtime.InnermostExpr

open ParserProofs

structure Input where
  entries : Array UInt64
  offset : UInt64

structure Result where
  status : UInt64
  exprID : UInt64

-- @describe word ParserProofs.Runtime.InnermostExpr.run
def run (input : Input) : Result :=
  let flat := input.entries.toList.map UInt64.toNat
  let rec buildEntries (rest : List Nat) (acc : Array IEEntry) : Array IEEntry :=
    match rest with
    | s :: e :: i :: tail => buildEntries tail (acc.push ⟨s, e, i⟩)
    | _ => acc
  let entries := buildEntries flat #[]
  match ieScan entries input.offset.toNat with
  | none => ⟨0, 0⟩
  | some id => ⟨1, UInt64.ofNat id⟩

end ParserProofs.Runtime.InnermostExpr

-- Original module: ParserProofs.Runtime.LabeledLambdaBinding
/-
Record-shaped labeled lambda binding verdict for the generated word binding.
Input: count, then per-token word (normal low-byte token code; 1001/1002 are
Swift feature-local codes for the increment and decrement operators).
-/

namespace ParserProofs.Runtime.LabeledLambdaBinding

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  binds : UInt8
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def decode (word : UInt64) : ParserProofs.LabeledLambdaBinding.Kind :=
  if word == 1001 || word == 1002 then .postfixSuffix
  else match word.toUInt8 with
    | 10 => .openBrace
    | 1 | 4 | 6 | 8 | 24 | 25 | 31 => .postfixSuffix
    | 11 => .closeBrace
    | _ => .other

-- @describe word ParserProofs.Runtime.LabeledLambdaBinding.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let tokens := (List.range count).map fun index => decode (wordAt words (1 + index))
  ⟨if ParserProofs.LabeledLambdaBinding.bindsToPostfix tokens then 1 else 0, if valid then 1 else 0⟩

end ParserProofs.Runtime.LabeledLambdaBinding
