import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace TypeArguments.FFI

inductive FunctionTypePrefixKind where
  | none
  | parenthesized
  | receiver
  | annotation
  deriving DecidableEq, Repr

structure FunctionTypePrefix where
  bodyStart : Nat
  hasContext : Bool
  leadingSuspend : Bool
  trailingSuspend : Bool
  kind : FunctionTypePrefixKind
  deriving DecidableEq, Repr

def scanFunctionTypeParenClose (input : Input) (index depth : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    match (input.get index).kind with
    | .eof => none
    | .openParen => scanFunctionTypeParenClose input (index + 1) (depth + 1) fuel
    | .closeParen =>
      if depth == 1 then some index
      else scanFunctionTypeParenClose input (index + 1) (depth - 1) fuel
    | _ => scanFunctionTypeParenClose input (index + 1) depth fuel
termination_by structural fuel => fuel

inductive FunctionTypeParenPath (input : Input) : Nat → Nat → Nat → Prop where
  | outerClose (close : (input.get index).kind = .closeParen) :
      FunctionTypeParenPath input index 1 index
  | nestedOpen (opening : (input.get index).kind = .openParen)
      (rest : FunctionTypeParenPath input (index + 1) (depth + 1) close) :
      FunctionTypeParenPath input index depth close
  | nestedClose (closing : (input.get index).kind = .closeParen) (nested : 1 < depth)
      (rest : FunctionTypeParenPath input (index + 1) (depth - 1) close) :
      FunctionTypeParenPath input index depth close
  | other (notEOF : (input.get index).kind ≠ .eof)
      (notOpen : (input.get index).kind ≠ .openParen)
      (notClose : (input.get index).kind ≠ .closeParen)
      (rest : FunctionTypeParenPath input (index + 1) depth close) :
      FunctionTypeParenPath input index depth close

theorem FunctionTypeParenPath.indexLeClose
    (path : FunctionTypeParenPath input index depth close) : index ≤ close := by
  induction path with
  | outerClose => simp
  | nestedOpen _ _ ih => omega
  | nestedClose _ _ _ ih => omega
  | other _ _ _ _ ih => omega

theorem scanFunctionTypeParenCloseMatchesPath
    (path : FunctionTypeParenPath input index depth close)
    (enough : close - index + 1 ≤ fuel) :
    scanFunctionTypeParenClose input index depth fuel = some close := by
  induction path generalizing fuel with
  | outerClose closing =>
    cases fuel with
    | zero => omega
    | succ fuel => simp [scanFunctionTypeParenClose, closing]
  | nestedOpen opening rest ih =>
    cases fuel with
    | zero => omega
    | succ fuel =>
      simp only [scanFunctionTypeParenClose, opening]
      apply ih
      have within := rest.indexLeClose
      omega
  | nestedClose closing nested rest ih =>
    cases fuel with
    | zero => omega
    | succ fuel =>
      rename_i scanIndex scanDepth scanClose
      have depthNotOne : scanDepth ≠ 1 := by omega
      simp [scanFunctionTypeParenClose, closing, depthNotOne]
      have within := rest.indexLeClose
      apply ih
      omega
  | other notEOF notOpen notClose rest ih =>
    cases fuel with
    | zero => omega
    | succ fuel =>
      have within := rest.indexLeClose
      have result := ih (fuel := fuel) (by omega)
      generalize kindEq : (input.get index).kind = kind
      cases kind <;> simp_all [scanFunctionTypeParenClose]

def findFunctionTypeParenClose (input : Input) (start : Nat) : Option Nat :=
  if (input.get start).kind == .openParen then
    scanFunctionTypeParenClose input (start + 1) 1 (input.count - start + 1)
  else none

theorem findFunctionTypeParenCloseStopsAtPath
    (opening : (input.get start).kind = .openParen)
    (path : FunctionTypeParenPath input (start + 1) 1 close)
    (within : close < input.count) :
    findFunctionTypeParenClose input start = some close := by
  have afterOpening := path.indexLeClose
  have enough : close - (start + 1) + 1 ≤ input.count - start + 1 := by omega
  simp [findFunctionTypeParenClose, opening,
    scanFunctionTypeParenCloseMatchesPath path enough]

def isFunctionTypeSuspend : Kind → Bool
  | .suspendModifier => true
  | _ => false

def functionTypePrefixKind (input : Input) (bodyStart : Nat) (hasContext isSuspend : Bool) :
    FunctionTypePrefixKind :=
  if isSuspend && (input.get bodyStart).kind == .at then .annotation
  else if hasContext || isSuspend then
    if (input.get bodyStart).kind == .openParen then .parenthesized else .receiver
  else if (input.get bodyStart).kind == .openParen then .parenthesized
  else .none

def functionTypePrefixPlan (input : Input) (start : Nat) : FunctionTypePrefix :=
  let leadingSuspend := isFunctionTypeSuspend (input.get start).kind
  let afterLeading := start + if leadingSuspend then 1 else 0
  let contextStarts := (input.get afterLeading).kind == .context &&
    (input.get (afterLeading + 1)).kind == .openParen
  if contextStarts then
    match findFunctionTypeParenClose input (afterLeading + 1) with
    | some closeParen =>
      let contextEnd := closeParen + 1
      let trailingSuspend := !leadingSuspend && isFunctionTypeSuspend (input.get contextEnd).kind
      let bodyStart := contextEnd + if trailingSuspend then 1 else 0
      { bodyStart, hasContext := true, leadingSuspend, trailingSuspend,
        kind := functionTypePrefixKind input bodyStart true (leadingSuspend || trailingSuspend) }
    | none =>
      { bodyStart := afterLeading, hasContext := false, leadingSuspend, trailingSuspend := false,
        kind := functionTypePrefixKind input afterLeading false leadingSuspend }
  else
    { bodyStart := afterLeading, hasContext := false, leadingSuspend, trailingSuspend := false,
      kind := functionTypePrefixKind input afterLeading false leadingSuspend }

def encodeFunctionTypePrefixKind : FunctionTypePrefixKind → Nat
  | .none => 0
  | .parenthesized => 1
  | .receiver => 2
  | .annotation => 3

def encodeFunctionTypePrefix (input : Input) (start : Nat) : Nat :=
  let plan := functionTypePrefixPlan input start
  let flags := (if plan.hasContext then 1 else 0) +
    (if plan.leadingSuspend then 2 else 0) + (if plan.trailingSuspend then 4 else 0)
  plan.bodyStart * 32 + flags * 4 + encodeFunctionTypePrefixKind plan.kind

theorem functionTypePrefixKindCodeBound (kind : FunctionTypePrefixKind) :
    encodeFunctionTypePrefixKind kind < 4 := by
  cases kind <;> simp [encodeFunctionTypePrefixKind]

theorem functionTypePrefixEncodingKeepsBodyStart (input : Input) (start : Nat) :
    encodeFunctionTypePrefix input start / 32 = (functionTypePrefixPlan input start).bodyStart := by
  unfold encodeFunctionTypePrefix
  generalize planEq : functionTypePrefixPlan input start = plan
  change (plan.bodyStart * 32 +
    ((if plan.hasContext then 1 else 0) + (if plan.leadingSuspend then 2 else 0) +
      (if plan.trailingSuspend then 4 else 0)) * 4 + encodeFunctionTypePrefixKind plan.kind) / 32 =
    plan.bodyStart
  have flagsBound : (if plan.hasContext then 1 else 0) +
      (if plan.leadingSuspend then 2 else 0) + (if plan.trailingSuspend then 4 else 0) < 8 := by
    split <;> split <;> split <;> omega
  have kindBound : encodeFunctionTypePrefixKind plan.kind < 4 := functionTypePrefixKindCodeBound plan.kind
  have lower : plan.bodyStart * 32 ≤ plan.bodyStart * 32 +
      ((if plan.hasContext then 1 else 0) + (if plan.leadingSuspend then 2 else 0) +
        (if plan.trailingSuspend then 4 else 0)) * 4 + encodeFunctionTypePrefixKind plan.kind := by omega
  have upper : plan.bodyStart * 32 +
      ((if plan.hasContext then 1 else 0) + (if plan.leadingSuspend then 2 else 0) +
        (if plan.trailingSuspend then 4 else 0)) * 4 + encodeFunctionTypePrefixKind plan.kind <
      (plan.bodyStart + 1) * 32 := by omega
  omega

theorem functionTypePrefixContextStartsAfterLeadingSuspend
    (leading : isFunctionTypeSuspend (input.get start).kind = true)
    (context : (input.get (start + 1)).kind = .context)
    (opening : (input.get (start + 2)).kind = .openParen)
    (path : FunctionTypeParenPath input (start + 3) 1 closeParen)
    (within : closeParen < input.count)
    (notTrailing : isFunctionTypeSuspend (input.get (closeParen + 1)).kind = false) :
    (functionTypePrefixPlan input start).bodyStart = closeParen + 1 := by
  have contextPath := findFunctionTypeParenCloseStopsAtPath
    (input := input) (start := start + 2) (close := closeParen) opening path within
  simp [functionTypePrefixPlan, leading, context, opening, contextPath, notTrailing]

theorem functionTypePrefixContextBoundaryBeforeSuspend
    (context : (input.get start).kind = .context)
    (opening : (input.get (start + 1)).kind = .openParen)
    (path : FunctionTypeParenPath input (start + 2) 1 closeParen)
    (within : closeParen < input.count)
    (trailing : isFunctionTypeSuspend (input.get (closeParen + 1)).kind = hasTrailingSuspend) :
    (functionTypePrefixPlan input start).bodyStart =
      closeParen + 1 + if hasTrailingSuspend then 1 else 0 := by
  have contextPath := findFunctionTypeParenCloseStopsAtPath
    (input := input) (start := start + 1) (close := closeParen) opening path within
  simp [functionTypePrefixPlan, isFunctionTypeSuspend, context, opening, contextPath, trailing]
  cases hasTrailingSuspend <;> simp_all [isFunctionTypeSuspend]

inductive FunctionTypeParenHeader where
  | notOpen
  | unterminated
  | grouped (closeParen : Nat)
  | function (closeParen : Nat)
  deriving DecidableEq, Repr

def functionTypeParenHeader (input : Input) (start : Nat) : FunctionTypeParenHeader :=
  if (input.get start).kind != .openParen then .notOpen
  else
    match findFunctionTypeParenClose input start with
    | none => .unterminated
    | some closeParen =>
      if (input.get (closeParen + 1)).kind == .arrow then .function closeParen
      else .grouped closeParen

def encodeFunctionTypeParenHeader (input : Input) (start : Nat) : Nat :=
  match functionTypeParenHeader input start with
  | .notOpen => 0
  | .unterminated => 1
  | .grouped closeParen => (closeParen + 1) * 2
  | .function closeParen => (closeParen + 1) * 2 + 1

theorem functionTypeParenHeaderRequiresOpening
    (notOpen : (input.get start).kind ≠ .openParen) :
    functionTypeParenHeader input start = .notOpen := by
  simp [functionTypeParenHeader, notOpen]

theorem functionTypeParenHeaderStopsAtImmediateArrow
    (opening : (input.get start).kind = .openParen)
    (path : FunctionTypeParenPath input (start + 1) 1 closeParen)
    (within : closeParen < input.count)
    (arrow : (input.get (closeParen + 1)).kind = .arrow) :
    functionTypeParenHeader input start = .function closeParen := by
  have closeFound := findFunctionTypeParenCloseStopsAtPath
    (input := input) (start := start) (close := closeParen) opening path within
  simp [functionTypeParenHeader, opening, closeFound, arrow]

theorem functionTypeParenHeaderGroupsAtFirstNonArrow
    (opening : (input.get start).kind = .openParen)
    (path : FunctionTypeParenPath input (start + 1) 1 closeParen)
    (within : closeParen < input.count)
    (notArrow : (input.get (closeParen + 1)).kind ≠ .arrow) :
    functionTypeParenHeader input start = .grouped closeParen := by
  have closeFound := findFunctionTypeParenCloseStopsAtPath
    (input := input) (start := start) (close := closeParen) opening path within
  simp [functionTypeParenHeader, opening, closeFound, notArrow]

def skipFunctionTypeNullableSuffix (input : Input) (index : Nat) : Nat → Nat
  | 0 => index
  | fuel + 1 =>
    if index < input.count && (input.get index).kind == .question then
      skipFunctionTypeNullableSuffix input (index + 1) fuel
    else index
termination_by structural fuel => fuel

theorem skipFunctionTypeNullableSuffixBounds :
    index ≤ skipFunctionTypeNullableSuffix input index fuel ∧
      skipFunctionTypeNullableSuffix input index fuel ≤ index + fuel := by
  induction fuel generalizing index with
  | zero => simp [skipFunctionTypeNullableSuffix]
  | succ fuel ih =>
    by_cases question : index < input.count ∧ (input.get index).kind = .question
    · simp [skipFunctionTypeNullableSuffix, question]
      obtain ⟨lower, upper⟩ := ih (index := index + 1)
      omega
    · simp [skipFunctionTypeNullableSuffix, question]

theorem skipFunctionTypeNullableSuffixStopsAtNonQuestion
    (notQuestion : index ≥ input.count ∨ (input.get index).kind ≠ .question) :
    skipFunctionTypeNullableSuffix input index (fuel + 1) = index := by
  rcases notQuestion with outside | other
  · simp [skipFunctionTypeNullableSuffix, Nat.not_lt.mpr outside]
  · simp [skipFunctionTypeNullableSuffix, other]

structure ReceiverFunctionTypeDelimiter where
  parenStart : Nat
  nullable : Bool
  deriving DecidableEq, Repr

def receiverFunctionTypeDelimiter (input : Input) (receiverEnd : Nat) : Option ReceiverFunctionTypeDelimiter :=
  let hasQuestion := (input.get receiverEnd).kind == .question
  let separator := receiverEnd + if hasQuestion then 1 else 0
  let kind := (input.get separator).kind
  let nullable := hasQuestion || kind == .questionDot
  let parenStart := separator + 1
  if (kind == .dot || kind == .questionDot) && (input.get parenStart).kind == .openParen then
    some ⟨parenStart, nullable⟩
  else none

def encodeReceiverFunctionTypeDelimiter (input : Input) (receiverEnd : Nat) : Nat :=
  match receiverFunctionTypeDelimiter input receiverEnd with
  | none => 0
  | some delimiter => delimiter.parenStart * 2 + if delimiter.nullable then 1 else 0

theorem receiverFunctionTypeDelimiterAdvances
    (found : receiverFunctionTypeDelimiter input receiverEnd = some delimiter) :
    receiverEnd < delimiter.parenStart := by
  unfold receiverFunctionTypeDelimiter at found
  by_cases hasQuestion : (input.get receiverEnd).kind == .question
  · simp [hasQuestion] at found
    rcases found with ⟨_, equality⟩
    cases equality
    simp
    omega
  · simp [hasQuestion] at found
    rcases found with ⟨_, equality⟩
    cases equality
    simp

theorem receiverFunctionTypeDelimiterStopsBeforeParameterParen
    (found : receiverFunctionTypeDelimiter input receiverEnd = some delimiter) :
    (input.get delimiter.parenStart).kind = .openParen := by
  unfold receiverFunctionTypeDelimiter at found
  by_cases hasQuestion : (input.get receiverEnd).kind == .question
  · simp [hasQuestion] at found
    rcases found with ⟨_, equality⟩
    cases equality
    simp_all
  · simp [hasQuestion] at found
    rcases found with ⟨_, equality⟩
    cases equality
    simp_all

end TypeArguments.FFI
