import Std.Data.HashMap.Lemmas
import Std.Data.HashSet.Lemmas

namespace ParserProofs.EffectiveSAM

structure Requirement where
  key : Nat
  isProperty : Bool

inductive Disposition where
  | skip
  | reject
  | function (key : Nat)

def disposition (covered : Std.HashSet Nat) (member : Requirement) : Disposition :=
  if member.key != 0 && covered.contains member.key then .skip
  else if member.isProperty then .reject
  else if member.key == 0 then .skip
  else .function member.key

def preferNewOwner [Monad m] (owner : Nat → m (Option Nat)) (isSubtype : Nat → Nat → m Bool)
    (candidate existing : Nat) : m Bool := do
  let some oldOwner ← owner existing | return true
  let some newOwner ← owner candidate | return true
  isSubtype newOwner oldOwner

def select [Monad m] (covered : Std.HashSet Nat) (count : Nat)
    (requirement : Nat → m Requirement) (owner : Nat → m (Option Nat))
    (isSubtype : Nat → Nat → m Bool) : m (Option Nat) := do
  let mut requirements : Std.HashMap Nat Nat := {}
  for candidate in [:count] do
    match disposition covered (← requirement candidate) with
    | .skip => pure ()
    | .reject => return none
    | .function key =>
      if let some existing := requirements[key]? then
        unless ← preferNewOwner owner isSubtype candidate existing do continue
      requirements := requirements.insert key candidate
  if requirements.size == 1 then
    return requirements.toList.head?.map Prod.snd
  return none

theorem covered_requirement_skipped (covered : Std.HashSet Nat) (key : Nat) (isProperty : Bool)
    (valid : key != 0) (present : covered.contains key) :
    disposition covered ⟨key, isProperty⟩ = .skip := by
  simp [disposition, show (key != 0) = true from valid, show covered.contains key = true from present]

theorem uncovered_property_rejects (covered : Std.HashSet Nat) (key : Nat)
    (uncovered : (key != 0 && covered.contains key) = false) :
    disposition covered ⟨key, true⟩ = .reject := by
  simp [disposition, uncovered]

theorem owners_use_nominal_subtyping (owner : Nat → Option Nat) (isSubtype : Nat → Nat → Bool)
    (candidate existing newOwner oldOwner : Nat)
    (newPresent : owner candidate = some newOwner) (oldPresent : owner existing = some oldOwner) :
    Id.run (preferNewOwner (fun i => pure (owner i)) (fun a b => pure (isSubtype a b))
      candidate existing) = isSubtype newOwner oldOwner := by
  simp [preferNewOwner, newPresent, oldPresent, Id.run, bind, pure]

end ParserProofs.EffectiveSAM

namespace ParserProofs.FunctionValueSAM

inductive Query (ty : Type) : Type → Type where
  | samFunction (interface : ty) : Query ty (Option ty)
  | withParameterNullability (function parameter : ty) : Query ty ty
  | expressionType : Query ty (Option ty)
  | isFunction (type : ty) : Query ty Bool
  | hasWitness (source target : ty) : Query ty Bool
  | namedCallCandidateCount : Query ty Nat
  | candidateReturnsFunction (index : Nat) : Query ty Bool
  | wasSamConverted : Query ty Bool
  | isClass (type : ty) : Query ty Bool
  | isLambda : Query ty Bool
  | underlyingFunction : Query ty (Option ty)
  | mappedParameter : Query ty (Option ty)
  | isClassWhenNonNullable (type : ty) : Query ty Bool
  | isSubtype (source target : ty) : Query ty Bool

abbrev Ask (ty : Type) (m : Type → Type) := {result : Type} → Query ty result → m result

def expectedType [Monad m] (ask : Ask ty m) (parameter : ty) : m ty := do
  let some function ← ask (.samFunction parameter) | return parameter
  let expected ← ask (.withParameterNullability function parameter)
  if let some source ← ask .expressionType then
    if ← ask (.isFunction source) then return expected
    if ← ask (.hasWitness source expected) then return expected
  let count ← ask .namedCallCandidateCount
  if count == 0 then return parameter
  for index in [:count] do
    unless ← ask (.candidateReturnsFunction index) do return parameter
  return expected

structure Binding (ty : Type) where
  function : ty
  interface : ty
  rebindExpression : Bool
  deriving DecidableEq, Repr

def resolvedBinding [Monad m] (ask : Ask ty m) (isSpread : Bool) : m (Option (Binding ty)) := do
  if isSpread then return none
  let wasSamConverted ← ask .wasSamConverted
  let some expression ← ask .expressionType | return none
  let rebind ← if ← ask (.isClass expression) then
      (· && wasSamConverted) <$> ask .isLambda
    else pure false
  let source ← if rebind then
      (·.getD expression) <$> ask .underlyingFunction
    else pure expression
  let some interface ← ask .mappedParameter | return none
  unless rebind do
    if ← ask (.isClassWhenNonNullable expression) then
      if ← ask (.isSubtype expression interface) then return none
  let some function ← ask (.samFunction interface) | return none
  unless ← ask (.isFunction source) do
    unless ← ask (.hasWitness source function) do return none
  return some ⟨function, interface, rebind⟩

theorem spreadSkipsQueries [Monad m] (ask : Ask ty m) :
    resolvedBinding ask true = pure none := rfl

end ParserProofs.FunctionValueSAM

-- KUU-4900: function-type subtyping. Arguments compare contravariantly and
-- the result covariantly; parameter lists that cannot be aligned are
-- rejected before any oracle query matters.

namespace ParserProofs

/-- Function-subtype acceptance mirroring the `.functionType`/`.functionType`
    case of `isSubtype`: a callable-reference target cannot accept a plain
    function source, the flattened parameter counts and suspend attributes
    must agree, nullability must be compatible, every parameter must be a
    supertype of the target's parameter (contravariant), and the source return
    type must be a subtype of the target's (covariant). -/
def functionSubtypeAccepted
    (callableReferenceMismatch countsEqual suspendEqual nullabilityOk : Bool)
    (paramContravariant : List Bool) (returnCovariant : Bool) : Bool :=
  !callableReferenceMismatch && countsEqual && suspendEqual && nullabilityOk &&
    paramContravariant.all id && returnCovariant

/-- A callable-reference mismatch is always rejected regardless of the rest. -/
theorem callable_mismatch_rejected (countsEqual suspendEqual nullabilityOk : Bool)
    (params : List Bool) (ret : Bool) :
    functionSubtypeAccepted true countsEqual suspendEqual nullabilityOk params ret = false := rfl

/-- Misaligned parameter counts are rejected regardless of oracle results. -/
theorem count_mismatch_rejected (suspendEqual nullabilityOk : Bool)
    (params : List Bool) (ret : Bool) :
    functionSubtypeAccepted false false suspendEqual nullabilityOk params ret = false := rfl

/-- Acceptance requires every parameter's contravariant check to hold. -/
theorem acceptance_requires_all_params (nullabilityOk : Bool) (params : List Bool) (ret : Bool)
    (h : functionSubtypeAccepted false true true nullabilityOk params ret = true) :
    params.all id = true := by
  simp only [functionSubtypeAccepted, Bool.and_eq_true] at h
  exact h.1.2

/-- Acceptance requires the covariant return check. -/
theorem acceptance_requires_return (nullabilityOk : Bool) (params : List Bool) (ret : Bool)
    (h : functionSubtypeAccepted false true true nullabilityOk params ret = true) :
    ret = true := by
  simp only [functionSubtypeAccepted, Bool.and_eq_true] at h
  exact h.2

/-- With all structural checks passing, acceptance is exactly the conjunction
    of the oracle directions: reversing any single parameter's comparison
    flips the verdict. -/
theorem single_param_flip_changes_verdict (ret : Bool) :
    functionSubtypeAccepted false true true true [true] ret = ret ∧
    functionSubtypeAccepted false true true true [false] ret = false := ⟨rfl, by cases ret <;> rfl⟩

end ParserProofs

/-
KUU-4768: Lean model of the function-type callable-reference receiver
lookahead formerly implemented by
`looksLikeFunctionTypeCallableReferenceReceiver`.

Per-token input words are single-bit tags:
  1 `(`, 2 `)`, 4 `{`, 8 `}`, 16 `<`, 32 `>`, 64 `->`,
  128 `?`, 256 `::`, 0 anything else.
-/
namespace ParserProofs

inductive FTCRToken where
  | lParen | rParen | lBrace | rBrace | lessThan | greaterThan
  | arrow | question | doubleColon | other
deriving Repr, DecidableEq

def ftcrLParen : Nat := 1
def ftcrRParen : Nat := 2
def ftcrLBrace : Nat := 4
def ftcrRBrace : Nat := 8
def ftcrLessThan : Nat := 16
def ftcrGreaterThan : Nat := 32
def ftcrArrow : Nat := 64
def ftcrQuestion : Nat := 128
def ftcrDoubleColon : Nat := 256

def ftcrDecode (word : Nat) : FTCRToken :=
  if word == ftcrLParen then .lParen
  else if word == ftcrRParen then .rParen
  else if word == ftcrLBrace then .lBrace
  else if word == ftcrRBrace then .rBrace
  else if word == ftcrLessThan then .lessThan
  else if word == ftcrGreaterThan then .greaterThan
  else if word == ftcrArrow then .arrow
  else if word == ftcrQuestion then .question
  else if word == ftcrDoubleColon then .doubleColon
  else .other

structure FTCRState where
  parenDepth : Nat
  braceDepth : Nat
  typeArgumentDepth : Nat
  hasFunctionArrow : Bool
deriving Repr, DecidableEq

def FTCRState.initialAfterOpen : FTCRState := ⟨1, 0, 0, false⟩

def ftcrStep (state : FTCRState) : FTCRToken → FTCRState
  | .lParen => { state with parenDepth := state.parenDepth + 1 }
  | .rParen => { state with parenDepth := state.parenDepth - 1 }
  | .lBrace => { state with braceDepth := state.braceDepth + 1 }
  | .rBrace => { state with braceDepth := state.braceDepth - 1 }
  | .lessThan =>
    if state.braceDepth == 0 then
      { state with typeArgumentDepth := state.typeArgumentDepth + 1 }
    else state
  | .greaterThan =>
    if state.typeArgumentDepth > 0 then
      { state with typeArgumentDepth := state.typeArgumentDepth - 1 }
    else state
  | .arrow =>
    if state.braceDepth == 0 && state.typeArgumentDepth == 0 then
      { state with hasFunctionArrow := true }
    else state
  | .question | .doubleColon | .other => state

structure FTCROutcome where
  closed : Bool
  closeIndex : Nat
  remaining : List FTCRToken
  state : FTCRState
deriving Repr, DecidableEq

/-- Scan after the opening parenthesis. `position` is the offset of the
    current token relative to that opening parenthesis. -/
def ftcrScanTail : List FTCRToken → FTCRState → Nat → FTCROutcome
  | [], state, position => ⟨false, position, [], state⟩
  | token :: rest, state, position =>
    let next := ftcrStep state token
    match token with
    | .rParen =>
      if next.parenDepth == 0 then
        ⟨true, position, rest, next⟩
      else
        ftcrScanTail rest next (position + 1)
    | _ =>
      ftcrScanTail rest next (position + 1)

def ftcrScanTokens (tokens : List FTCRToken) : Bool × Nat :=
  match tokens with
  | .lParen :: rest =>
    let outcome := ftcrScanTail rest FTCRState.initialAfterOpen 1
    if !outcome.closed then
      (false, outcome.closeIndex)
    else
      let remainingAfterQuestion := match outcome.remaining with
        | .question :: tail => tail
        | _ => outcome.remaining
      let followedByDoubleColon := match remainingAfterQuestion with
        | .doubleColon :: _ => true
        | _ => false
      (outcome.state.hasFunctionArrow && followedByDoubleColon, outcome.closeIndex)
  | _ => (false, 0)

def ftcrScanWords (words : List Nat) : Bool × Nat :=
  ftcrScanTokens (words.map ftcrDecode)

theorem ftcr_accepts_plain_function_type :
    ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 2) := by
  decide

theorem ftcr_accepts_nullable_function_type :
    ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, ftcrQuestion, ftcrDoubleColon] = (true, 2) := by
  decide

theorem ftcr_rejects_missing_arrow :
    ftcrScanWords [ftcrLParen, ftcrRParen, ftcrDoubleColon] = (false, 1) := by
  decide

theorem ftcr_rejects_missing_double_colon :
    ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, 0] = (false, 2) := by
  decide

theorem ftcr_rejects_arrow_inside_type_argument :
    ftcrScanWords [ftcrLParen, ftcrLessThan, ftcrArrow, ftcrGreaterThan, ftcrRParen, ftcrDoubleColon] = (false, 4) := by
  decide

theorem ftcr_accepts_outer_arrow_after_nested_type_argument :
    ftcrScanWords [ftcrLParen, ftcrLessThan, ftcrArrow, ftcrGreaterThan, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 5) := by
  decide

theorem ftcr_rejects_arrow_inside_braces :
    ftcrScanWords [ftcrLParen, ftcrLBrace, ftcrArrow, ftcrRBrace, ftcrRParen, ftcrDoubleColon] = (false, 4) := by
  decide

theorem ftcr_accepts_nested_parenthesized_type :
    ftcrScanWords [ftcrLParen, ftcrLParen, 0, ftcrRParen, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 5) := by
  decide

theorem ftcr_rejects_eof_before_close :
    ftcrScanWords [ftcrLParen, ftcrArrow] = (false, 2) := by
  decide

theorem ftcr_rejects_non_parenthesized_start :
    ftcrScanWords [ftcrArrow, ftcrRParen, ftcrDoubleColon] = (false, 0) := by
  decide

end ParserProofs

set_option warningAsError true

namespace ParserProofs.ErasedBridgeChecks

inductive TypeKind where
  | other | typeParam | primitive | classType | stringStruct | functionType | kClassType | nothing
  deriving Repr, DecidableEq

structure TypeNode where
  typeRaw : Nat
  kind : TypeKind
  isNullable : Bool
  paramSymbol : Nat
  boundRaw : Option Nat
  deriving Repr, DecidableEq

private def decodeKind (tag : UInt8) : TypeKind :=
  match tag.toNat with
  | 1 => .typeParam
  | 2 => .primitive
  | 3 => .classType
  | 4 => .stringStruct
  | 5 => .functionType
  | 6 => .kClassType
  | 7 => .nothing
  | _ => .other

def parseNode (bytes : List UInt8) : Option (TypeNode × List UInt8) :=
  match bytes with
  | t0 :: t1 :: t2 :: t3 :: kind :: nullable :: hasBound :: _pad :: s0 :: s1 :: s2 :: s3 :: b0 :: b1 :: b2 :: b3 :: rest =>
    let word (a b c d : UInt8) : Nat :=
      a.toNat + b.toNat * 256 + c.toNat * 65536 + d.toNat * 16777216
    some ({
      typeRaw := word t0 t1 t2 t3
      kind := decodeKind kind
      isNullable := nullable != 0
      paramSymbol := word s0 s1 s2 s3
      boundRaw := if hasBound != 0 then some (word b0 b1 b2 b3) else none
    }, rest)
  | _ => none

def parseNodes (bytes : List UInt8) (count : Nat) : List TypeNode :=
  go bytes [] count
where
  go (bytes : List UInt8) (nodes : List TypeNode) : Nat → List TypeNode
    | 0 => nodes.reverse
    | count + 1 =>
      match parseNode bytes with
      | some (node, rest) => go rest (node :: nodes) count
      | none => nodes.reverse

def findNode (nodes : List TypeNode) (raw : Nat) : Option TypeNode :=
  nodes.find? (·.typeRaw == raw)

private def resolveBound (nodes : List TypeNode) (visited : List Nat) (current : Nat)
    (sawNullable : Bool) (stopAtNullable : Bool) : Nat → Option TypeNode × Bool
  | 0 => (none, true)
  | fuel + 1 =>
    match findNode nodes current with
    | none => (none, true)
    | some node =>
      let sawNullable := sawNullable || node.isNullable
      if node.kind != .typeParam then
        (some node, sawNullable)
      else if (stopAtNullable && sawNullable) || visited.contains node.paramSymbol then
        (none, true)
      else
        match node.boundRaw with
        | none => (none, true)
        | some bound =>
          resolveBound nodes (node.paramSymbol :: visited) bound sawNullable stopAtNullable fuel

private def buildNodeMap : List TypeNode → Std.HashMap Nat TypeNode → Std.HashMap Nat TypeNode
  | [], m => m
  | node :: rest, m =>
    let m' := if m.contains node.typeRaw then m else m.insert node.typeRaw node
    buildNodeMap rest m'

private theorem buildNodeMap_getElem? (nodes : List TypeNode)
    (m : Std.HashMap Nat TypeNode) (raw : Nat) :
    (buildNodeMap nodes m)[raw]? = m[raw]?.orElse (fun _ => findNode nodes raw) := by
  induction nodes generalizing m with
  | nil =>
    simp [buildNodeMap, findNode, Option.orElse]
    cases m[raw]? <;> rfl
  | cons node rest ih =>
    simp only [buildNodeMap, ih, findNode, List.find?_cons]
    by_cases hcont : m.contains node.typeRaw = true
    · simp only [hcont, ↓reduceIte]
      cases hm : m[raw]? with
      | some v => simp [Option.orElse]
      | none =>
        have hne : (node.typeRaw == raw) = false := by
          by_cases heq : node.typeRaw = raw
          · subst heq
            rw [Std.HashMap.contains_eq_isSome_getElem?, hm] at hcont
            simp at hcont
          · simp [heq]
        simp [Option.orElse, hne]
    · simp only [hcont, Bool.false_eq_true, ↓reduceIte, Std.HashMap.getElem?_insert]
      cases hm : m[raw]? with
      | some v =>
        have hne : (node.typeRaw == raw) = false := by
          by_cases heq : node.typeRaw = raw
          · subst heq
            rw [Std.HashMap.contains_eq_isSome_getElem?, hm] at hcont
            simp at hcont
          · simp [heq]
        simp [Option.orElse, hne]
      | none =>
        by_cases heq : (node.typeRaw == raw) = true
        · simp [Option.orElse, heq]
        · simp [Option.orElse, heq]

private def resolveBoundFastGo (nodeMap : Std.HashMap Nat TypeNode) (visited : Std.HashSet Nat)
    (current : Nat) (sawNullable stopAtNullable : Bool) : Nat → Option TypeNode × Bool
  | 0 => (none, true)
  | fuel + 1 =>
    match nodeMap[current]? with
    | none => (none, true)
    | some node =>
      let sawNullable := sawNullable || node.isNullable
      if node.kind != .typeParam then
        (some node, sawNullable)
      else if (stopAtNullable && sawNullable) || visited.contains node.paramSymbol then
        (none, true)
      else
        match node.boundRaw with
        | none => (none, true)
        | some bound =>
          resolveBoundFastGo nodeMap (visited.insert node.paramSymbol) bound sawNullable stopAtNullable fuel

private theorem resolveBoundFastGo_eq (nodes : List TypeNode) (nodeMap : Std.HashMap Nat TypeNode)
    (hmap : ∀ raw, nodeMap[raw]? = findNode nodes raw)
    (visited : List Nat) (set : Std.HashSet Nat)
    (hset : ∀ k, set.contains k = visited.contains k)
    (current : Nat) (sawNullable stopAtNullable : Bool) (fuel : Nat) :
    resolveBoundFastGo nodeMap set current sawNullable stopAtNullable fuel =
      resolveBound nodes visited current sawNullable stopAtNullable fuel := by
  induction fuel generalizing visited set current sawNullable with
  | zero => rfl
  | succ fuel ih =>
    simp only [resolveBoundFastGo, resolveBound, hmap current]
    cases findNode nodes current with
    | none => rfl
    | some node =>
      dsimp only
      by_cases hkind : (node.kind != .typeParam) = true
      · simp [hkind]
      · simp only [hkind, Bool.false_eq_true, ↓reduceIte, hset node.paramSymbol]
        by_cases hstop : ((stopAtNullable && (sawNullable || node.isNullable)) ||
            visited.contains node.paramSymbol) = true
        · simp only [Bool.or_eq_true, Bool.and_eq_true, List.contains_iff_mem] at hstop
          simp [hstop]
        · simp only [hstop, Bool.false_eq_true, ↓reduceIte]
          cases node.boundRaw with
          | none => rfl
          | some bound =>
            apply ih (node.paramSymbol :: visited) (set.insert node.paramSymbol)
            intro k
            by_cases hk : k = node.paramSymbol <;> simp [hk, Ne.symm, hset k]

private def resolveBoundFast (nodes : List TypeNode) (visited : List Nat) (current : Nat)
    (sawNullable stopAtNullable : Bool) (fuel : Nat) : Option TypeNode × Bool :=
  resolveBoundFastGo (buildNodeMap nodes {}) (Std.HashSet.ofList visited)
    current sawNullable stopAtNullable fuel

@[csimp] private theorem resolveBound_eq_fast : @resolveBound = @resolveBoundFast := by
  funext nodes visited current sawNullable stopAtNullable fuel
  symm
  have hmap : ∀ raw, (buildNodeMap nodes {})[raw]? = findNode nodes raw := by
    intro raw
    simpa [Option.orElse] using buildNodeMap_getElem? nodes {} raw
  exact resolveBoundFastGo_eq nodes (buildNodeMap nodes {}) hmap visited
    (Std.HashSet.ofList visited) (by simp) current sawNullable stopAtNullable fuel

def acceptsNull (nodes : List TypeNode) (start : Nat) : Bool :=
  (resolveBound nodes [] start false true (nodes.length + 1)).2

def terminalBound (nodes : List TypeNode) (start : Nat) : Option TypeNode :=
  (resolveBound nodes [] start false false (nodes.length + 1)).1

def checkBound (nodes : List TypeNode) (start : Nat) (stopAtNullable : Bool) : Option Nat := do
  let node ← (resolveBound nodes [] start false stopAtNullable (nodes.length + 1)).1
  if node.isNullable then none else some node.typeRaw

def barrierCheckType (nodes : List TypeNode) (start : Nat) : Option Nat :=
  checkBound nodes start false

structure CastPlan where
  targetRaw : Nat
  dispatchBoundRaw : Nat
  targetNullable : Bool
  deriving Repr, DecidableEq

def argumentCastPlan (nodes : List TypeNode) (implementation dispatch implementationStart
    dispatchStart nullableAnyRaw : Nat) (allowNonTypeParameterDispatch : Bool) : Option CastPlan := do
  let dispatchNode ← findNode nodes dispatch
  if !allowNonTypeParameterDispatch && dispatchNode.kind != .typeParam then
    none
  else
    let (target, acceptsAtStart) :=
      resolveBound nodes [] implementationStart false false (nodes.length + 1)
    let target ← target
    let targetNullable ←
      match target.kind with
      | .primitive =>
        some (if implementation == implementationStart then acceptsAtStart else acceptsNull nodes implementation)
      | .classType | .stringStruct | .functionType | .kClassType | .nothing => some true
      | _ => none
    let dispatchBoundRaw := ((terminalBound nodes dispatchStart).map (·.typeRaw)).getD nullableAnyRaw
    some ⟨target.typeRaw, dispatchBoundRaw, targetNullable⟩

def needsArgumentCast (dispatchIsSubtype : Bool) : Bool :=
  !dispatchIsSubtype

theorem needsArgumentCast_iff (dispatchIsSubtype : Bool) :
    needsArgumentCast dispatchIsSubtype = true ↔ dispatchIsSubtype = false := by
  cases dispatchIsSubtype <;> decide

theorem nullable_intermediate_accepts_null
    (nodes : List TypeNode) (visited : List Nat) (current fuel : Nat)
    (sawNullable : Bool) (node : TypeNode)
    (hFind : findNode nodes current = some node)
    (hParam : node.kind = .typeParam)
    (hNull : node.isNullable = true) :
    resolveBound nodes visited current sawNullable true (fuel + 1) = (none, true) := by
  simp [resolveBound, hFind, hParam, hNull]

theorem nonnull_terminal_does_not_accept_null
    (nodes : List TypeNode) (visited : List Nat) (current fuel : Nat)
    (stopAtNullable : Bool) (node : TypeNode)
    (hFind : findNode nodes current = some node)
    (hNonParam : node.kind ≠ .typeParam)
    (hNonNull : node.isNullable = false) :
    resolveBound nodes visited current false stopAtNullable (fuel + 1) = (some node, false) := by
  simp [resolveBound, hFind, hNonParam, hNonNull]

theorem nullable_terminal_accepts_null_and_has_no_check_type
    (nodes : List TypeNode) (start : Nat) (node : TypeNode)
    (hFind : findNode nodes start = some node)
    (hNonParam : node.kind ≠ .typeParam)
    (hNull : node.isNullable = true) :
    acceptsNull nodes start = true ∧ barrierCheckType nodes start = none := by
  simp [acceptsNull, barrierCheckType, checkBound, resolveBound, hFind, hNonParam, hNull]

theorem self_reference_defaults_to_nullable_and_no_check_type
    (raw sym : Nat) (isNullable : Bool) :
    acceptsNull [⟨raw, .typeParam, isNullable, sym, some raw⟩] raw = true ∧
    barrierCheckType [⟨raw, .typeParam, isNullable, sym, some raw⟩] raw = none := by
  cases isNullable <;>
    simp [acceptsNull, barrierCheckType, checkBound, resolveBound, findNode]

theorem nonnull_terminal_is_check_type
    (nodes : List TypeNode) (start : Nat) (node : TypeNode)
    (hFind : findNode nodes start = some node)
    (hNonParam : node.kind ≠ .typeParam)
    (hNonNull : node.isNullable = false) :
    barrierCheckType nodes start = some node.typeRaw := by
  simp [barrierCheckType, checkBound, resolveBound, hFind, hNonParam, hNonNull]

theorem nullable_intermediate_does_not_end_barrier_check
    (nodes : List TypeNode) (visited : List Nat) (current bound fuel : Nat)
    (sawNullable : Bool) (node : TypeNode)
    (hFind : findNode nodes current = some node)
    (hParam : node.kind = .typeParam)
    (hFresh : node.paramSymbol ∉ visited)
    (hBound : node.boundRaw = some bound) :
    resolveBound nodes visited current sawNullable false (fuel + 1) =
      resolveBound nodes (node.paramSymbol :: visited) bound (sawNullable || node.isNullable) false fuel := by
  simp [resolveBound, hFind, hParam, hFresh, hBound]

end ParserProofs.ErasedBridgeChecks

namespace ParserProofs.NestedCallTypeContainment

inductive TypeTag where
  | other
  | nothing
  | error
  deriving BEq, DecidableEq

structure Node where
  tag : TypeTag
  childCount : Nat

@[specialize] def contains [Monad m] (readNode : α → m Node) (readChild : α → Nat → m (Option α))
    (target : TypeTag) : Nat → α → m Bool
  | 0, _ => pure false
  | remaining + 1, type => do
    let node ← readNode type
    if node.tag == target then
      return true
    if remaining == 0 then
      return false
    for index in [:node.childCount] do
      if let some child ← readChild type index then
        if ← contains readNode readChild target remaining child then
          return true
    return false

def budget (depth : Int) : Nat :=
  (8 - depth).toNat

theorem contains_at_cutoff [Monad m] (readNode : α → m Node)
    (readChild : α → Nat → m (Option α)) (target : TypeTag) (type : α) :
    contains readNode readChild target (budget 8) type = pure false := rfl

end ParserProofs.NestedCallTypeContainment

set_option warningAsError true

namespace ParserProofs.MangledTypeParameterIDs

def tByte : UInt8 := 0x54
def minusByte : UInt8 := 0x2D
def zeroByte : UInt8 := 0x30

def isDigit (byte : UInt8) : Bool :=
  0x30 ≤ byte && byte ≤ 0x39

def digitByte (digit : Nat) : UInt8 :=
  UInt8.ofNat (0x30 + digit)

/-- Decimal spelling of a natural number in reverse digit order. -/
def decimalDigitsRev : Nat → List UInt8
  | 0 => [zeroByte]
  | n + 1 =>
    let rec loop (value : Nat) : List UInt8 :=
      if value < 10 then [digitByte value]
      else digitByte (value % 10) :: loop (value / 10)
    loop (n + 1)

def decimalDigits (value : Nat) : List UInt8 :=
  (decimalDigitsRev value).reverse

structure CanonState where
  output : List UInt8
  mappings : List (List UInt8 × Nat)
  nextIndex : Nat
  deriving Repr

def lookupMapping (rawID : List UInt8) : List (List UInt8 × Nat) → Option Nat
  | [] => none
  | (key, value) :: rest => if key == rawID then some value else lookupMapping rawID rest

def scanDigits (bytes : List UInt8) (pos finish : Nat) : Nat → Nat
  | 0 => finish
  | fuel + 1 =>
    if pos < finish && isDigit (bytes.getD pos 0) then
      scanDigits bytes (pos + 1) finish fuel
    else
      pos

/-- Canonicalize every `T` followed by an optional minus and at least one ASCII
    digit. Raw spellings are compared exactly, so signs and leading zeros are
    significant; first occurrences receive indices in input order. -/
def canonicalizeLoop (bytes : List UInt8) (pos : Nat) (state : CanonState) : Nat → CanonState
  | 0 => state
  | fuel + 1 =>
    if h : pos < bytes.length then
      let byte := bytes[pos]
      if byte != tByte || pos + 1 ≥ bytes.length then
        canonicalizeLoop bytes (pos + 1) { state with output := state.output ++ [byte] } fuel
      else
        let digitStart := if bytes.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1
        if digitStart ≥ bytes.length || !isDigit (bytes.getD digitStart 0) then
          canonicalizeLoop bytes (pos + 1) { state with output := state.output ++ [byte] } fuel
        else
          let tokenEnd := scanDigits bytes (digitStart + 1) bytes.length (bytes.length - digitStart)
          let rawID := (bytes.drop (pos + 1)).take (tokenEnd - pos - 1)
          let (canonicalIndex, mappings, nextIndex) :=
            match lookupMapping rawID state.mappings with
            | some existing => (existing, state.mappings, state.nextIndex)
            | none => (state.nextIndex, state.mappings ++ [(rawID, state.nextIndex)], state.nextIndex + 1)
          canonicalizeLoop bytes tokenEnd {
            output := state.output ++ [tByte] ++ decimalDigits canonicalIndex
            mappings := mappings
            nextIndex := nextIndex
          } fuel
    else
      state

def canonicalizeBytes (bytes : List UInt8) : List UInt8 :=
  (canonicalizeLoop bytes 0 ⟨[], [], 0⟩ (bytes.length + 1)).output

private def scanDigitsArr (arr : Array UInt8) (pos finish : Nat) : Nat → Nat
  | 0 => finish
  | fuel + 1 =>
    if pos < finish && isDigit (arr.getD pos 0) then
      scanDigitsArr arr (pos + 1) finish fuel
    else
      pos

private def canonicalizeLoopFast (arr : Array UInt8) (pos : Nat) (out : Array UInt8)
    (mappings : Std.HashMap (List UInt8) Nat) (nextIndex : Nat) : Nat → Array UInt8
  | 0 => out
  | fuel + 1 =>
    if h : pos < arr.size then
      let byte := arr[pos]
      if byte != tByte || pos + 1 ≥ arr.size then
        canonicalizeLoopFast arr (pos + 1) (out.push byte) mappings nextIndex fuel
      else
        let digitStart := if arr.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1
        if digitStart ≥ arr.size || !isDigit (arr.getD digitStart 0) then
          canonicalizeLoopFast arr (pos + 1) (out.push byte) mappings nextIndex fuel
        else
          let tokenEnd := scanDigitsArr arr (digitStart + 1) arr.size (arr.size - digitStart)
          let rawID := (arr.extract (pos + 1) tokenEnd).toList
          let (canonicalIndex, nextMappings, nextIdx) :=
            match mappings[rawID]? with
            | some existing => (existing, mappings, nextIndex)
            | none => (nextIndex, mappings.insert rawID nextIndex, nextIndex + 1)
          let nextOut := (decimalDigits canonicalIndex).foldl Array.push (out.push tByte)
          canonicalizeLoopFast arr tokenEnd nextOut nextMappings nextIdx fuel
    else
      out

private def canonicalizeBytesFast (bytes : List UInt8) : List UInt8 :=
  let arr := bytes.toArray
  (canonicalizeLoopFast arr 0 #[] {} 0 (arr.size + 1)).toList

private theorem scanDigitsArr_eq (arr : Array UInt8) (pos finish fuel : Nat) :
    scanDigitsArr arr pos finish fuel = scanDigits arr.toList pos finish fuel := by
  induction fuel generalizing pos with
  | zero => rfl
  | succ fuel ih =>
    simp only [scanDigitsArr, scanDigits, ih]
    simp

private theorem lookupMapping_append_none (rawID k : List UInt8) (v : Nat)
    (ms : List (List UInt8 × Nat)) (hnot : lookupMapping rawID ms = none) :
    lookupMapping k (ms ++ [(rawID, v)]) =
      if rawID == k then some v else lookupMapping k ms := by
  induction ms with
  | nil =>
    simp [lookupMapping]
  | cons entry rest ih =>
    rcases entry with ⟨key, val⟩
    simp only [lookupMapping] at hnot
    by_cases hkr : (key == rawID) = true
    · simp [hkr] at hnot
    · simp only [hkr, Bool.false_eq_true, ↓reduceIte] at hnot
      simp only [List.cons_append, lookupMapping]
      by_cases hkk : (key == k) = true
      · have hne : (rawID == k) = false := by
          have hk1 : key = k := eq_of_beq hkk
          subst hk1
          exact Bool.eq_false_iff.mpr (fun heq => hkr (beq_of_eq (eq_of_beq heq).symm))
        simp [hkk, hne]
      · simp [hkk, ih hnot]

private theorem canonicalizeLoopFast_eq (arr : Array UInt8) (pos : Nat)
    (out : Array UInt8) (state : CanonState) (mappings : Std.HashMap (List UInt8) Nat)
    (fuel : Nat) (hout : out.toList = state.output)
    (hmap : ∀ k, mappings[k]? = lookupMapping k state.mappings) :
    (canonicalizeLoopFast arr pos out mappings state.nextIndex fuel).toList =
      (canonicalizeLoop arr.toList pos state fuel).output := by
  induction fuel generalizing pos out state mappings with
  | zero => simpa [canonicalizeLoopFast, canonicalizeLoop] using hout
  | succ fuel ih =>
    rw [canonicalizeLoopFast, canonicalizeLoop]
    by_cases hlt : pos < arr.size
    · have hlt' : pos < arr.toList.length := by simpa using hlt
      simp only [hlt, hlt', ↓reduceDIte]
      have hbyte : arr.toList[pos] = arr[pos] := by simp
      rw [hbyte]
      by_cases hskip1 : (arr[pos] != tByte || pos + 1 ≥ arr.size) = true
      · have hskip1' : (arr[pos] != tByte || pos + 1 ≥ arr.toList.length) = true := by simpa using hskip1
        simp only [hskip1, hskip1', ↓reduceIte]
        exact ih (pos + 1) (out.push arr[pos]) { state with output := state.output ++ [arr[pos]] }
          mappings (by simp [hout]) hmap
      · have hskip1' : (arr[pos] != tByte || pos + 1 ≥ arr.toList.length) = false := by simpa using hskip1
        simp only [hskip1, hskip1', Bool.false_eq_true, ↓reduceIte]
        by_cases hskip2 :
            ((if arr.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1) ≥ arr.size ||
              !isDigit (arr.getD (if arr.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1) 0)) = true
        · have hskip2' :
              ((if arr.toList.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1) ≥ arr.toList.length ||
                !isDigit (arr.toList.getD (if arr.toList.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1) 0)) = true := by
            simpa using hskip2
          simp only [hskip2, hskip2', ↓reduceIte]
          exact ih (pos + 1) (out.push arr[pos]) { state with output := state.output ++ [arr[pos]] }
            mappings (by simp [hout]) hmap
        · have hskip2' :
              ((if arr.toList.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1) ≥ arr.toList.length ||
                !isDigit (arr.toList.getD (if arr.toList.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1) 0)) = false := by
            simpa using hskip2
          simp only [hskip2, hskip2', Bool.false_eq_true, ↓reduceIte]
          have hds_eq : (if arr.toList.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1) =
              (if arr.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1) := by simp
          simp only [hds_eq]
          generalize (if arr.getD (pos + 1) 0 == minusByte then pos + 2 else pos + 1) = digitStart
          have htok : scanDigitsArr arr (digitStart + 1) arr.size (arr.size - digitStart) =
              scanDigits arr.toList (digitStart + 1) arr.toList.length (arr.toList.length - digitStart) := by
            simpa using scanDigitsArr_eq arr (digitStart + 1) arr.size (arr.size - digitStart)
          simp only [← htok]
          generalize scanDigitsArr arr (digitStart + 1) arr.size (arr.size - digitStart) = tokenEnd
          have hraw : (arr.extract (pos + 1) tokenEnd).toList =
              (arr.toList.drop (pos + 1)).take (tokenEnd - pos - 1) := by
            simp only [Array.toList_extract, List.take_drop,
              show tokenEnd - (pos + 1) = tokenEnd - pos - 1 by omega]
          simp only [← hraw]
          generalize (arr.extract (pos + 1) tokenEnd).toList = rawID
          rw [hmap rawID]
          cases hlk : lookupMapping rawID state.mappings with
          | some existing =>
            dsimp only
            exact ih tokenEnd _ { state with output := state.output ++ [tByte] ++ decimalDigits existing }
              mappings (by simp [hout, List.append_assoc]) hmap
          | none =>
            dsimp only
            exact ih tokenEnd _
              { output := state.output ++ [tByte] ++ decimalDigits state.nextIndex
                mappings := state.mappings ++ [(rawID, state.nextIndex)]
                nextIndex := state.nextIndex + 1 }
              (mappings.insert rawID state.nextIndex)
              (by simp [hout, List.append_assoc])
              (by
                intro k
                rw [Std.HashMap.getElem?_insert, hmap k, lookupMapping_append_none _ k _ _ hlk])
    · simp [hlt, hout]

@[csimp] private theorem canonicalizeBytes_eq_fast :
    @canonicalizeBytes = @canonicalizeBytesFast := by
  funext bytes
  symm
  unfold canonicalizeBytesFast canonicalizeBytes
  have h := canonicalizeLoopFast_eq bytes.toArray 0 #[] ⟨[], [], 0⟩ {} (bytes.toArray.size + 1)
    rfl (by intro k; simp [lookupMapping])
  simpa using h

end ParserProofs.MangledTypeParameterIDs
