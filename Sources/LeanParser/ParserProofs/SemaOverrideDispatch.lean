import Std.Data.HashSet.Lemmas
import Init.Data.List.Lemmas
import ParserProofs.GeneratedEnumCodes

set_option warningAsError true

/- Consolidated OverrideDispatch modules. Declarations remain in their original namespaces. -/

/-
  ArgumentMapping.lean — Lean model of the argument-to-parameter mapping state
  machine (`buildArgumentMappings` / `buildValueParameterMapping` in
  Resolution+TypeConstraints.swift).

  The host pre-resolves all name lookups and type-dependent callable checks
  into per-argument / per-parameter oracle bits; the model then runs the exact
  state machine of the Swift implementation as a structurally recursive scan
  over the argument list.

  Per-argument encoding (AMArg):
    labelPresent  — the argument has an explicit label
    valueParamRes — 0, or parameterIndex+1 when the label resolves to a value parameter
    ctxParamRes   — 0, or contextIndex+1 when the label resolves to a context parameter
    spread        — spread operator
    trailingExplicit  — isTrailingLambda == true
    trailingMarker    — isTrailingLambda != nil (explicitly marked either way)
    bindsToLast   — bindsToLastParameter
    callable      — oracle: the argument expression is callable-like

  Per-parameter oracle bits (AMParams, parallel arrays indexed by parameter):
    vararg / hasDefault / callableType

  The scan result mirrors the Swift outcomes: failure, or success with the
  value mapping and context mapping.  The missingParameterValue epilogue is
  reported as the index+1 of the first missing required parameter.
-/

namespace ParserProofs

structure AMArg where
  labelPresent : Bool
  valueParamRes : Nat
  ctxParamRes : Nat
  spread : Bool
  trailingExplicit : Bool
  trailingMarker : Bool
  bindsToLast : Bool
  callable : Bool
  deriving Repr, DecidableEq

structure AMParams where
  vararg : Array Bool
  hasDefault : Array Bool
  callableType : Array Bool
  deriving Repr

def AMParams.isRequired (params : AMParams) (index : Nat) : Bool :=
  !(params.vararg[index]?.getD false) && !(params.hasDefault[index]?.getD false)

def AMParams.acceptsArity (params : AMParams) (parameterCount argumentCount : Nat) : Bool :=
  let declaredDefaults := min parameterCount params.hasDefault.size
  let required := (List.range declaredDefaults).countP params.isRequired
  decide (required ≤ argumentCount) &&
    (params.vararg.toList.any id || decide (argumentCount ≤ parameterCount))

def positionalParameterIndex (parameterCount argumentIndex : Nat) (firstVararg : Option Nat) :
    Option Nat :=
  if argumentIndex < parameterCount then some argumentIndex
  else firstVararg.filter (· < parameterCount)

def narrowPositionalCandidates {α : Type} (candidates : List α)
    (argumentMatches : α → List Bool) : List α :=
  match candidates with
  | _ :: _ :: _ =>
    let narrowed := candidates.filter fun candidate => (argumentMatches candidate).all id
    if narrowed.isEmpty then candidates else narrowed
  | _ => candidates

theorem directPositionalIndex (parameterCount argumentIndex : Nat) (firstVararg : Option Nat)
    (inBounds : argumentIndex < parameterCount) :
    positionalParameterIndex parameterCount argumentIndex firstVararg = some argumentIndex := by
  simp [positionalParameterIndex, inBounds]

theorem overflowPositionalIndex (parameterCount argumentIndex firstVararg : Nat)
    (overflow : parameterCount ≤ argumentIndex) (inBounds : firstVararg < parameterCount) :
    positionalParameterIndex parameterCount argumentIndex (some firstVararg) = some firstVararg := by
  simp [positionalParameterIndex, Nat.not_lt.mpr overflow, inBounds]

theorem narrowPositionalCandidates_sublist {α : Type} (candidates : List α)
    (argumentMatches : α → List Bool) :
    (narrowPositionalCandidates candidates argumentMatches).Sublist candidates := by
  unfold narrowPositionalCandidates
  split
  · dsimp only
    split
    · exact List.Sublist.refl _
    · exact List.filter_sublist
  · exact List.Sublist.refl _

theorem narrowPositionalCandidates_fallback {α : Type} (first second : α) (rest : List α)
    (argumentMatches : α → List Bool)
    (empty : (first :: second :: rest).filter
      (fun candidate => (argumentMatches candidate).all id) = []) :
    narrowPositionalCandidates (first :: second :: rest) argumentMatches =
      first :: second :: rest := by
  simp [narrowPositionalCandidates, empty]


structure AMState where
  cursor : Nat
  maxBound : Int          -- -1 when nothing bound (encoded as Int)
  sawNamed : Bool
  sawOutOfOrder : Bool
  boundNonVararg : Std.HashSet Nat
  boundNamedVararg : Std.HashSet Nat
  mappedParams : Std.HashSet Nat
  requiredTree : Array Nat
  callableTree : Array Nat
  mappingReversed : List (Nat × Nat)   -- reverse of argument order
  deriving Repr

inductive AMResult where
  | failure
  | missingParameterValue (paramIndexPlusOne : Nat)
  | success (mapping : List (Nat × Nat))
  deriving Repr, DecidableEq

private def mem (n : Nat) : List Nat → Bool
  | [] => false
  | x :: xs => x == n || mem n xs

private def listMem (n : Nat) (l : List Nat) : Bool := mem n l

def amCallableValueOrder (parameterCount mappingCount : Nat) (targets : Array Nat) :
    Option (Array Nat) := do
  guard (parameterCount > 0 && parameterCount == targets.size && parameterCount == mappingCount)
  let mut order := Array.replicate parameterCount parameterCount
  for index in [:targets.size] do
    let parameter := targets[index]!
    guard (order[parameter]? == some parameterCount)
    order := order.set! parameter index
  return order

private def lowbit (value : Nat) : Nat :=
  value &&& (value ^^^ (value - 1))

private def bitAdd (tree : Array Nat) (size index delta : Nat) : Array Nat :=
  let rec go (tree : Array Nat) (position fuel : Nat) : Array Nat :=
    match fuel with
    | 0 => tree
    | fuel + 1 =>
      if position == 0 || position > size then tree
      else
        let current := tree.getD position 0
        go (tree.setIfInBounds position (current + delta)) (position + lowbit position) fuel
  go tree (index + 1) (size + 1)

private def bitRemove (tree : Array Nat) (size index : Nat) : Array Nat :=
  let rec go (tree : Array Nat) (position fuel : Nat) : Array Nat :=
    match fuel with
    | 0 => tree
    | fuel + 1 =>
      if position == 0 || position > size then tree
      else
        let current := tree.getD position 0
        go (tree.setIfInBounds position (current - 1)) (position + lowbit position) fuel
  go tree (index + 1) (size + 1)

private def bitSum (tree : Array Nat) (count : Nat) : Nat :=
  let rec go (total position fuel : Nat) : Nat :=
    match fuel with
    | 0 => total
    | fuel + 1 =>
      if position == 0 then total
      else go (total + tree.getD position 0) (position - lowbit position) fuel
  go 0 count (count + 1)

private def bitRangeSum (tree : Array Nat) (start stop : Nat) : Nat :=
  bitSum tree stop - bitSum tree start

private def bitFindLast (tree : Array Nat) (size : Nat) : Option Nat :=
  if size == 0 || bitRangeSum tree 0 size == 0 then none
  else
    let rec go (lo hi fuel : Nat) : Nat :=
      match fuel with
      | 0 => lo
      | fuel + 1 =>
        if lo >= hi then lo
        else
          let mid := (lo + hi + 1) / 2
          if bitRangeSum tree mid (hi + 1) != 0 then go mid hi fuel
          else go lo (mid - 1) fuel
    some (go 0 (size - 1) (size + 1))

private def requiredParameter (params : AMParams) (index : Nat) : Bool :=
  !(params.vararg[index]?.getD false) && !(params.hasDefault[index]?.getD false)

private def callableParameter (params : AMParams) (index : Nat) : Bool :=
  params.callableType[index]?.getD false && !(params.vararg[index]?.getD false)

private def buildParameterTrees (params : AMParams) (paramCount : Nat) : Array Nat × Array Nat := Id.run do
  let mut required := Array.replicate (paramCount + 1) 0
  let mut callable := Array.replicate (paramCount + 1) 0
  for index in [0:paramCount] do
    if requiredParameter params index then
      required := bitAdd required paramCount index 1
    if callableParameter params index then
      callable := bitAdd callable paramCount index 1
  return (required, callable)

/-- Count of required (non-vararg, unbound, no-default) parameters after `paramIndex`. -/
private def trailingRequiredCount (st : AMState) (paramCount paramIndex : Nat) : Nat :=
  bitSum st.requiredTree paramCount - bitSum st.requiredTree (paramIndex + 1)

private def bindNonVararg (params : AMParams) (st : AMState) (paramCount index : Nat) : AMState :=
  if st.boundNonVararg.contains index then st
  else { st with
    boundNonVararg := st.boundNonVararg.insert index
    requiredTree := if requiredParameter params index then bitRemove st.requiredTree paramCount index else st.requiredTree
    callableTree := if callableParameter params index then bitRemove st.callableTree paramCount index else st.callableTree }

private def addMapping (st : AMState) (argIndex paramIndex : Nat) : AMState :=
  { st with
    mappedParams := st.mappedParams.insert paramIndex
    mappingReversed := (argIndex, paramIndex) :: st.mappingReversed }

/-- Advance the positional cursor past bound non-vararg params and varargs that
    should not capture positional arguments. -/
private def advanceCursor (params : AMParams) (st : AMState) (paramCount argIndex argCount : Nat) (argTrailingMarked : Bool) : Nat :=
  let rec go (cursor : Nat) (fuel : Nat) : Nat :=
    match fuel with
    | 0 => cursor
    | fuel + 1 =>
      if cursor >= paramCount then cursor
      else
        let isVar := params.vararg[cursor]?.getD false
        if !isVar && st.boundNonVararg.contains cursor then go (cursor + 1) fuel
        else if isVar then
          if st.boundNamedVararg.contains cursor then go (cursor + 1) fuel
          else
            if argTrailingMarked then cursor
            else
              let trailingCount := trailingRequiredCount st paramCount cursor
              if argCount - argIndex <= trailingCount then go (cursor + 1) fuel
              else cursor
        else cursor
  go st.cursor (paramCount + 1)

end ParserProofs

namespace ParserProofs

/-- trailingLambdaParameterIndex: parameter index (0-based) or noneSentinel. -/
private def trailingLambdaIndex (params : AMParams) (st : AMState) (paramCount argIndex argCount : Nat)
    (trailingExplicit callable : Bool) : Nat :=
  if paramCount == 0 then 0
  else
    let lastParam := paramCount - 1
    if trailingExplicit then
      if params.vararg[lastParam]?.getD false then 0
      else if st.boundNonVararg.contains lastParam then 0
      else if argIndex == argCount - 1 then lastParam + 1
      else 0
    else if !callable then 0
    else
      let requiredFloor := (bitFindLast st.requiredTree paramCount).getD 0
      let minIndex := max st.cursor requiredFloor
      if bitRangeSum st.callableTree minIndex paramCount == 0 then 0
      else ((bitFindLast st.callableTree paramCount).getD 0) + 1

end ParserProofs

namespace ParserProofs

/-- One argument-processing step. Returns updated state or none on failure. -/
private def amStep (params : AMParams) (paramCount argCount : Nat) (st : AMState)
    (argIndex : Nat) (arg : AMArg) : Option AMState :=
  if arg.bindsToLast then
    let pi := paramCount - 1
    if argIndex != argCount - 1 then none
    else if arg.labelPresent then none
    else if arg.spread then none
    else if arg.trailingExplicit then none
    else if st.mappedParams.contains pi then none
    else
      let isVar := params.vararg[pi]?.getD false
      if !isVar && st.boundNonVararg.contains pi then none
      else
        let boundState := if isVar then st else bindNonVararg params st paramCount pi
        some (addMapping { boundState with
          maxBound := max boundState.maxBound pi,
          cursor := max boundState.cursor (pi + 1) } argIndex pi)
  else if arg.trailingExplicit then
    if arg.labelPresent || arg.spread then none
    else
      let tl := trailingLambdaIndex params st paramCount argIndex argCount true arg.callable
      if tl == 0 then none
      else
        let pi := tl - 1
        let boundState := bindNonVararg params st paramCount pi
        some (addMapping { boundState with
          maxBound := max boundState.maxBound pi,
          cursor := max boundState.cursor (pi + 1) } argIndex pi)
  else if arg.labelPresent then
    if arg.valueParamRes == 0 then none
    else
      let pi := arg.valueParamRes - 1
      let outOfOrder := pi != st.cursor
      if arg.spread && !(params.vararg[pi]?.getD false) then none
      else if params.vararg[pi]?.getD false then
        if st.mappedParams.contains pi then none
        else some (addMapping { st with
          sawNamed := true,
          sawOutOfOrder := st.sawOutOfOrder || outOfOrder,
          boundNamedVararg := st.boundNamedVararg.insert pi,
          maxBound := max st.maxBound pi,
          cursor := if pi == st.cursor then st.cursor + 1 else st.cursor } argIndex pi)
      else
        if st.boundNonVararg.contains pi then none
        else
          let boundState := bindNonVararg params st paramCount pi
          some (addMapping { boundState with
            sawNamed := true,
            sawOutOfOrder := st.sawOutOfOrder || outOfOrder,
            maxBound := max st.maxBound pi,
            cursor := if pi == st.cursor then st.cursor + 1 else st.cursor } argIndex pi)
  else if st.sawNamed then
    -- positional after named: try trailing lambda first
    let tl := trailingLambdaIndex params st paramCount argIndex argCount false (arg.callable && !arg.trailingMarker)
    if tl != 0 && tl - 1 >= st.maxBound.toNat then
      let pi := tl - 1
      if st.boundNonVararg.contains pi then none
      else
        let boundState := bindNonVararg params st paramCount pi
        some (addMapping { boundState with
          maxBound := max st.maxBound pi,
          cursor := if pi == st.cursor then st.cursor + 1 else st.cursor } argIndex pi)
    else
      let cursor := advanceCursor params st paramCount argIndex argCount arg.trailingMarker
      if st.sawOutOfOrder || cursor >= paramCount || cursor < st.maxBound then none
      else if arg.spread && !(params.vararg[cursor]?.getD false) then none
      else if st.boundNamedVararg.contains cursor then none
      else
        let isVar := params.vararg[cursor]?.getD false
        let boundState := if isVar then st else bindNonVararg params st paramCount cursor
        some (addMapping { boundState with
          maxBound := max st.maxBound cursor,
          cursor := if isVar then cursor else cursor + 1 } argIndex cursor)
  else
    -- pure positional
    let cursor := advanceCursor params st paramCount argIndex argCount arg.trailingMarker
    if cursor >= paramCount then none
    else
      -- trailing lambda preference for the last argument
      let tl := if argIndex == argCount - 1 then trailingLambdaIndex params st paramCount argIndex argCount false (arg.callable && !arg.trailingMarker) else 0
      let pi := if tl != 0 then tl - 1 else cursor
      if arg.spread && !(params.vararg[pi]?.getD false) then none
      else if params.vararg[pi]?.getD false then
        if st.boundNamedVararg.contains pi then none
        else some (addMapping st argIndex pi)
      else
        let boundState := bindNonVararg params st paramCount pi
        some (addMapping { boundState with
          maxBound := max st.maxBound pi,
          cursor := if pi == cursor then cursor + 1 else max cursor (pi + 1) } argIndex pi)

/-- The main scan: fold amStep over the argument list. -/
def amScan (params : AMParams) (paramCount argCount : Nat) (args : List AMArg) : AMResult :=
  let (requiredTree, callableTree) := buildParameterTrees params paramCount
  let initial : AMState := {
    cursor := 0, maxBound := -1, sawNamed := false, sawOutOfOrder := false,
    boundNonVararg := {}, boundNamedVararg := {}, mappedParams := {},
    requiredTree := requiredTree, callableTree := callableTree, mappingReversed := [] }
  let rec go (st : AMState) (argIndex : Nat) : List AMArg → Option AMState
    | [] => some st
    | a :: rest => do
      let st' ← amStep params paramCount argCount st argIndex a
      go st' (argIndex + 1) rest
  match go initial 0 args with
  | none => .failure
  | some st =>
    -- epilogue: first required unbound non-vararg param without default
    let missing := (List.range paramCount).find? (fun i =>
      requiredParameter params i && bitRangeSum st.requiredTree i (i + 1) != 0)
    match missing with
    | some i => .missingParameterValue (i + 1)
    | none => .success st.mappingReversed.reverse

end ParserProofs

namespace ParserProofs

def amResolveContextLabel (names : List Nat) (label : Nat) : Nat :=
  if label == 0 then 0
  else ((names.findIdx? (· == label)).map (· + 1)).getD 0

theorem amResolveContextLabel_first {names : List Nat} {label i : Nat} (valid : label ≠ 0) :
    amResolveContextLabel names label = i + 1 ↔
      ∃ h : i < names.length, names[i] = label ∧
        ∀ j (before : j < i), names[j]'(Nat.lt_trans before h) ≠ label := by
  have first := List.findIdx?_eq_some_iff_getElem (xs := names) (p := (· == label)) (i := i)
  have encoded : amResolveContextLabel names label = i + 1 ↔ names.findIdx? (· == label) = some i := by
    cases found : names.findIdx? (· == label) <;> simp [amResolveContextLabel, valid, found]
  simpa using encoded.trans first

private def amContextMapping (args : List AMArg) (accepts : AMArg → Bool) :
    Option (List (Nat × Nat)) :=
  let labeled := args.zipIdx.filter (fun (a, _) => a.labelPresent && a.ctxParamRes != 0)
  let targets := labeled.map (fun (a, _) => a.ctxParamRes)
  if !labeled.all (fun (a, _) => accepts a) || (Std.HashSet.ofList targets).size != targets.length then none
  else some (labeled.map (fun (a, i) => (i, a.ctxParamRes - 1)))

def amExplicitContextMapping (args : List AMArg) : Option (List (Nat × Nat)) :=
  amContextMapping args (fun _ => true)

/-- Context-argument pre-pass (`buildArgumentMappings` outer level): labeled
    arguments resolving to context parameters must be non-spread, free of
    explicit trailing lambdas, and duplicate-free. Also enforces KEEP-448: no
    positional argument after the last explicit context argument.
    Returns none on failure, else the context mapping and the compacted
    value-argument index list. -/
def amContextPass (args : List AMArg) : Option (List (Nat × Nat) × List Nat) := do
  let ctxMap ← amContextMapping args (fun a => !a.spread && !a.trailingExplicit)
  let indexed := args.zipIdx.map (fun (a, i) => (i, a))
  let ctxIndices := ctxMap.map Prod.fst
  if ctxIndices.getLast?.any (fun lastCtx => indexed.any (fun (i, a) => i > lastCtx && !a.labelPresent)) then
    none
  else
    let ctxIndexSet := Std.HashSet.ofList ctxIndices
    let valueIndices := indexed.filterMap (fun (i, _) =>
      if ctxIndexSet.contains i then none else some i)
    some (ctxMap, valueIndices)

end ParserProofs

set_option warningAsError true

namespace ParserProofs.DiamondOverride

structure InterfaceProvider where
  implementation : Nat
  directInterface : Nat
  ownerInterface : Nat
  depth : Nat
  isConcrete : Bool
  isOverride : Bool

inductive Conflict where
  | superclass (providers : List Nat)
  | interfaces (providers : List Nat)
  deriving DecidableEq

def uncoveredProviders (inherits : Nat → Nat → Bool) (covered : Nat → Bool)
    (providers : List InterfaceProvider) : List InterfaceProvider :=
  providers.filter fun candidate =>
    !covered candidate.ownerInterface &&
      !providers.any (fun other =>
        other.implementation != candidate.implementation && other.isOverride &&
          inherits other.ownerInterface candidate.ownerInterface)

def classify (superclassMembers : List Nat) (uncovered : List InterfaceProvider) :
    Option Conflict :=
  if !superclassMembers.isEmpty && uncovered.any (·.isConcrete) then
    some (.superclass (superclassMembers ++ uncovered.map (·.implementation)))
  else do
    -- An unrelated inherited implementation remains a competitor even
    -- when its path is longer. Specificity comes from override ancestry,
    -- not a globally shortest distance to the implementing class.
    let branches := (uncovered.map (·.directInterface)).eraseDups
    if uncovered.any (·.isConcrete) && 1 < (uncovered.map (·.implementation)).eraseDups.length &&
        1 < branches.length then
      some (.interfaces (branches.mergeSort (· ≤ ·)))
    else none

private def dedupNatFastGo (items : List Nat) (seen : Std.HashSet Nat) (acc : List Nat) :
    List Nat :=
  match items with
  | [] => acc.reverse
  | item :: rest =>
    if seen.contains item then dedupNatFastGo rest seen acc
    else dedupNatFastGo rest (seen.insert item) (item :: acc)

private theorem dedupNatFastGo_eq (items acc : List Nat) (seen : Std.HashSet Nat)
    (hseen : ∀ k, seen.contains k = acc.any (fun x => x == k)) :
    dedupNatFastGo items seen acc =
      List.eraseDupsBy.loop (fun lhs rhs : Nat => lhs == rhs) items acc := by
  induction items generalizing acc seen with
  | nil => simp [dedupNatFastGo, List.eraseDupsBy.loop]
  | cons item rest ih =>
    rw [dedupNatFastGo, List.eraseDupsBy.loop, hseen item]
    have hbeq : acc.any (fun rhs => item == rhs) = acc.any (fun x => x == item) := by
      apply List.any_congr rfl
      intro x
      exact Bool.eq_iff_iff.mpr ⟨fun h => eq_of_beq h |>.symm |> beq_of_eq, fun h => eq_of_beq h |>.symm |> beq_of_eq⟩
    rw [hbeq]
    cases acc.any (fun x => x == item)
    · simp only [Bool.false_eq_true, ↓reduceIte]
      apply ih
      intro k
      simp [Std.HashSet.contains_insert, hseen k]
    · simp only [↓reduceIte]
      exact ih acc seen hseen

private theorem dedupNatFast_eq_eraseDups (items : List Nat) :
    dedupNatFastGo items {} [] = items.eraseDups := by
  have h := dedupNatFastGo_eq items [] {} (by simp)
  simpa [List.eraseDups, List.eraseDupsBy] using h

private def classifyFast (superclassMembers : List Nat) (uncovered : List InterfaceProvider) :
    Option Conflict :=
  if !superclassMembers.isEmpty && uncovered.any (·.isConcrete) then
    some (.superclass (superclassMembers ++ uncovered.map (·.implementation)))
  else do
    let branches := dedupNatFastGo (uncovered.map (·.directInterface)) {} []
    if uncovered.any (·.isConcrete) && 1 < (dedupNatFastGo (uncovered.map (·.implementation)) {} []).length &&
        1 < branches.length then
      some (.interfaces (branches.mergeSort (· ≤ ·)))
    else none

@[csimp] private theorem classify_eq_fast : @classify = @classifyFast := by
  funext superclassMembers uncovered
  simp only [classify, classifyFast, dedupNatFast_eq_eraseDups]

def decide (inherits : Nat → Nat → Bool) (covered : Nat → Bool)
    (superclassMembers : List Nat) (providers : List InterfaceProvider) : Option Conflict :=
  classify superclassMembers (uncoveredProviders inherits covered providers)

theorem covered_provider_excluded (inherits : Nat → Nat → Bool) (covered : Nat → Bool)
    (providers : List InterfaceProvider) (candidate : InterfaceProvider)
    (isCovered : covered candidate.ownerInterface = true) :
    candidate ∉ uncoveredProviders inherits covered providers := by
  simp [uncoveredProviders, isCovered]

theorem superclass_conflict_keeps_all_uncovered (superclassMembers : List Nat)
    (uncovered : List InterfaceProvider) (hasSuperclass : superclassMembers.isEmpty = false)
    (hasConcrete : uncovered.any (·.isConcrete) = true) :
    classify superclassMembers uncovered =
      some (.superclass (superclassMembers ++ uncovered.map (·.implementation))) := by
  simp [classify, hasSuperclass, hasConcrete]

end ParserProofs.DiamondOverride

namespace ParserProofs.FunctionCallableArgumentShape

inductive CallSite where
  | boundValue
  | memberProperty
  | extensionProperty
  deriving DecidableEq

inductive ReceiverPlacement where
  | bound
  | explicit
  | dispatch
  deriving DecidableEq

def receiverPlacement (site : CallSite) (hasReceiver : Bool)
    (parameterCount inferredCount : Nat) : Option ReceiverPlacement :=
  if !hasReceiver then some .bound
  else match site with
    | .boundValue => some .bound
    | .extensionProperty => some .explicit
    | .memberProperty =>
      if inferredCount == parameterCount + 1 then some .explicit
      else if inferredCount == parameterCount then some .dispatch
      else none

inductive IntegerParameter where
  | byte | short | long | ubyte | ushort | ulong | other

inductive ArgumentEvidence where
  | incompatible
  | typeParameter
  | subtype
  | signedIntegerLiteral (value : Int) (parameter : IntegerParameter)
  | unsignedIntegerLiteral (value : Nat) (parameter : IntegerParameter)
  | compatibleCallableReference
  | acceptsUnknownLambdaArity
  | lambdaArity (actual expected : Nat)

def argumentAccepts : ArgumentEvidence → Bool
  | .incompatible => false
  | .lambdaArity 0 expected => expected <= 1
  | .lambdaArity actual expected => actual == expected
  | .signedIntegerLiteral value .byte => -128 <= value && value <= 127
  | .signedIntegerLiteral value .short => -32768 <= value && value <= 32767
  | .signedIntegerLiteral _ .long => true
  | .unsignedIntegerLiteral value .ubyte => value <= 255
  | .unsignedIntegerLiteral value .ushort => value <= 65535
  | .unsignedIntegerLiteral _ .ulong => true
  | .signedIntegerLiteral .. | .unsignedIntegerLiteral .. => false
  | .typeParameter | .subtype | .compatibleCallableReference | .acceptsUnknownLambdaArity => true

def acceptsArguments [Monad m] (argumentAcceptsAt : Nat → Bool → m Bool)
    (receiverIsExplicit : Bool) (index : Nat) : Nat → m Bool
  | 0 => pure true
  | remaining + 1 => do
    if ← argumentAcceptsAt index receiverIsExplicit then
      acceptsArguments argumentAcceptsAt receiverIsExplicit (index + 1) remaining
    else pure false

def accepts [Monad m] (site : CallSite) (hasReceiver nonNull hasTypeArguments hasLabels hasSpread : Bool)
    (parameterCount inferredCount argumentCount : Nat) (dispatchMatches : Unit → m Bool)
    (argumentAcceptsAt : Nat → Bool → m Bool) : m Bool := do
  if site != .boundValue && hasTypeArguments then return false
  let some placement := receiverPlacement site hasReceiver parameterCount inferredCount
    | return false
  if placement == .dispatch then
    if !(← dispatchMatches ()) then return false
  let receiverIsExplicit := placement == .explicit
  let expectedCount := parameterCount + (if receiverIsExplicit then 1 else 0)
  if !nonNull || hasLabels || hasSpread || argumentCount != expectedCount then return false
  acceptsArguments argumentAcceptsAt receiverIsExplicit 0 argumentCount

theorem member_explicit_receiver (parameterCount : Nat) :
    receiverPlacement .memberProperty true parameterCount (parameterCount + 1) = some .explicit := by
  simp [receiverPlacement]

theorem member_dispatch_receiver (parameterCount : Nat) :
    receiverPlacement .memberProperty true parameterCount parameterCount = some .dispatch := by
  simp [receiverPlacement]

theorem extension_receiver_requires_an_argument (parameterCount inferredCount : Nat) :
    receiverPlacement .extensionProperty true parameterCount inferredCount = some .explicit := rfl

theorem implicit_lambda_arity (expected : Nat) :
    argumentAccepts (.lambdaArity 0 expected) = true ↔ expected ≤ 1 := by
  simp [argumentAccepts]

theorem explicit_lambda_arity (actual expected : Nat) :
    argumentAccepts (.lambdaArity (actual + 1) expected) = true ↔ actual + 1 = expected := by
  simp [argumentAccepts]

theorem byte_literal_range (value : Int) :
    argumentAccepts (.signedIntegerLiteral value .byte) = true ↔ -128 ≤ value ∧ value ≤ 127 := by
  simp [argumentAccepts]

theorem ubyte_literal_range (value : Nat) :
    argumentAccepts (.unsignedIntegerLiteral value .ubyte) = true ↔ value ≤ 255 := by
  simp [argumentAccepts]

theorem stops_at_incompatible_argument [Monad m] [LawfulMonad m] (rest : Nat → Bool → m Bool)
    (explicit : Bool) (remaining : Nat) :
    acceptsArguments (fun index receiver => if index == 0 then pure false else rest index receiver)
      explicit 0 (remaining + 1) = pure false := by
  simp [acceptsArguments]

end ParserProofs.FunctionCallableArgumentShape

namespace ParserProofs.MethodIdentity

abbrev Shape := UInt64

def tag (shape : Shape) : UInt64 := shape &&& 255
def nullability (shape : Shape) : UInt64 := (shape >>> 8) &&& 3
def nullableMatch (lhs rhs : Shape) : Bool :=
  nullability lhs == nullability rhs ||
    nullability lhs == ParserProofs.GeneratedEnumCodes.nullabilityPlatformType.toUInt64 ||
    nullability rhs == ParserProofs.GeneratedEnumCodes.nullabilityPlatformType.toUInt64

def interfaceWildcard (allowed : Bool) (rhs : Shape) : Bool :=
  allowed && tag rhs == 6

def unitMatch (lhs rhs : Shape) : Bool :=
  (nullability lhs == ParserProofs.GeneratedEnumCodes.nullabilityPlatformType.toUInt64) !=
    (nullability rhs == ParserProofs.GeneratedEnumCodes.nullabilityPlatformType.toUInt64)

def projectionTag (arg : UInt64) : UInt64 := arg >>> 32

def projectionsMatch (lhs rhs : UInt64) : Bool :=
  projectionTag lhs == projectionTag rhs && projectionTag lhs < 4

theorem interfaceWildcard_requires_type_parameter {allowed : Bool} {rhs : Shape}
    (accepted : interfaceWildcard allowed rhs = true) : tag rhs = 6 := by
  exact beq_iff_eq.mp (Bool.and_eq_true_iff.mp accepted).2

theorem nullable_unit_distinct_from_unit : unitMatch 1 257 = false := by decide
theorem platform_unit_matches_both : unitMatch 513 1 = true ∧ unitMatch 513 257 = true := by decide
theorem conflicting_projections_do_not_match : projectionsMatch ((4 : UInt64) <<< 32) ((4 : UInt64) <<< 32) = false := by decide

end ParserProofs.MethodIdentity

namespace ParserProofs.NominalInvokeApplicability

inductive Tier where
  | member
  | dispatchExtension
  | scopedExtension
  deriving DecidableEq

inductive TierStatus where
  | empty
  | inapplicable
  | applicable
  deriving DecidableEq

def selectFrom [Monad m] (query : Tier → m TierStatus) :
    List Tier → Option Tier → m (Option Tier)
  | [], fallback => pure fallback
  | tier :: rest, fallback => do
    match ← query tier with
    | .empty => selectFrom query rest fallback
    | .inapplicable => selectFrom query rest (fallback.or (some tier))
    | .applicable => pure (some tier)

def select [Monad m] (query : Tier → m TierStatus) : m (Option Tier) :=
  selectFrom query [.member, .dispatchExtension, .scopedExtension] none

def lambdaMatchesArity (arity : Nat) (expectedArity : Option Nat) (acceptsUnknown : Bool) : Bool :=
  match expectedArity with
  | none => acceptsUnknown
  | some expected => if arity == 0 then expected <= 1 else arity == expected

theorem member_applicable_short_circuits [Monad m] [LawfulMonad m]
    (remaining : Tier → m TierStatus) :
    select (fun tier => match tier with
      | .member => pure TierStatus.applicable
      | _ => remaining tier) = pure (some .member) := by
  simp [select, selectFrom]

theorem first_nonempty_tier_is_fallback :
    select (m := Id) (fun tier => match tier with
      | .member => .empty
      | _ => .inapplicable) = some .dispatchExtension := rfl

theorem applicable_tier_precedes_fallback :
    select (m := Id) (fun tier => match tier with
      | .scopedExtension => .applicable
      | _ => .inapplicable) = some .scopedExtension := rfl

theorem implicit_lambda_arity (expected : Nat) (acceptsUnknown : Bool) :
    lambdaMatchesArity 0 (some expected) acceptsUnknown = true ↔ expected ≤ 1 := by
  simp [lambdaMatchesArity]

theorem explicit_lambda_arity (arity expected : Nat) (acceptsUnknown : Bool) :
    lambdaMatchesArity (arity + 1) (some expected) acceptsUnknown = true ↔ arity + 1 = expected := by
  simp [lambdaMatchesArity]

end ParserProofs.NominalInvokeApplicability

set_option warningAsError true

/-!
# Primitive `floorDiv` user-extension override policy

This module models the pure decision made by
`CallTypeChecker.hasUserFloorDivExtension`. The Swift host owns symbol-table
lookup, visibility checking, call-shape applicability, source-manager origins,
and interned names. Each candidate is transported as one typed word ABI row;
Lean owns only the ordering and the user/stdlib classification policy.
-/

namespace ParserProofs.PrimitiveFloorDivOverride

/-- Facts collected by the host for one extension candidate. -/
structure CandidateFacts where
  symbolFound : Bool
  accessible : Bool
  callShapeMatches : Bool
  originKnown : Bool
  originIsUser : Bool
  fqNameFirstIsKotlin : Bool
  deriving DecidableEq, Repr

def symbolFoundMask : UInt64 := 1
def accessibleMask : UInt64 := 2
def callShapeMatchesMask : UInt64 := 4
def originKnownMask : UInt64 := 8
def originIsUserMask : UInt64 := 16
def fqNameFirstIsKotlinMask : UInt64 := 32

private def bit (enabled : Bool) (mask : UInt64) : UInt64 :=
  if enabled then mask else 0

/-- Encode one candidate in the stable word layout shared with the Swift host. -/
def encodeCandidate (facts : CandidateFacts) : UInt64 :=
  bit facts.symbolFound symbolFoundMask |||
    bit facts.accessible accessibleMask |||
    bit facts.callShapeMatches callShapeMatchesMask |||
    bit facts.originKnown originKnownMask |||
    bit facts.originIsUser originIsUserMask |||
    bit facts.fqNameFirstIsKotlin fqNameFirstIsKotlinMask

private def hasBit (word mask : UInt64) : Bool :=
  word &&& mask != 0

/-- Decode one candidate word. Bits outside the defined mask are reserved and
ignored so newer hosts can reject old words without changing row width. -/
def decodeCandidate (word : UInt64) : CandidateFacts := {
  symbolFound := hasBit word symbolFoundMask
  accessible := hasBit word accessibleMask
  callShapeMatches := hasBit word callShapeMatchesMask
  originKnown := hasBit word originKnownMask
  originIsUser := hasBit word originIsUserMask
  fqNameFirstIsKotlin := hasBit word fqNameFirstIsKotlinMask
}

/-- A candidate can shadow the primitive builtin only when the symbol exists,
is visible at the use site, and has an applicable call shape. -/
def isApplicable (facts : CandidateFacts) : Bool :=
  facts.symbolFound && facts.accessible && facts.callShapeMatches

/-- Source-manager origin is authoritative when available. When it is absent,
the fallback treats declarations outside the root `kotlin` package as user
code, matching the production recovery path for symbols without a source file. -/
def candidateFactsIsUser (facts : CandidateFacts) : Bool :=
  if isApplicable facts then
    if facts.originKnown then
      facts.originIsUser
    else
      !facts.fqNameFirstIsKotlin
  else
    false

/-- Scan candidate words in priority order. The first applicable user
extension is decisive; later candidates are not decoded after that success. -/
def scanCandidateWords : List UInt64 → Bool
  | [] => false
  | word :: rest =>
      if candidateFactsIsUser (decodeCandidate word) then
        true
      else
        scanCandidateWords rest

def scanWords (words : Array UInt64) : Bool :=
  scanCandidateWords words.toList

/-- Non-primitive receivers never enter the primitive `floorDiv` override. -/
def hasUserExtension (receiverIsPrimitive : Bool) (words : Array UInt64) : Bool :=
  if receiverIsPrimitive then
    scanWords words
  else
    false

theorem non_primitive_receiver_never_overrides (words : Array UInt64) :
    hasUserExtension false words = false := by
  simp [hasUserExtension]

theorem empty_candidate_scan_has_no_user_extension :
    scanCandidateWords [] = false := rfl

theorem missing_symbol_is_not_user (facts : CandidateFacts)
    (hsymbol : facts.symbolFound = false) :
    candidateFactsIsUser facts = false := by
  simp [candidateFactsIsUser, isApplicable, hsymbol]

theorem inaccessible_candidate_is_not_user (facts : CandidateFacts)
    (haccessible : facts.accessible = false) :
    candidateFactsIsUser facts = false := by
  simp [candidateFactsIsUser, isApplicable, haccessible]

theorem inapplicable_call_shape_is_not_user (facts : CandidateFacts)
    (hshape : facts.callShapeMatches = false) :
    candidateFactsIsUser facts = false := by
  simp [candidateFactsIsUser, isApplicable, hshape]

theorem known_user_origin_is_decisive (facts : CandidateFacts)
    (happlicable : isApplicable facts = true)
    (hknown : facts.originKnown = true) (huser : facts.originIsUser = true) :
    candidateFactsIsUser facts = true := by
  simp [candidateFactsIsUser, happlicable, hknown, huser]

theorem known_non_user_origin_is_decisive (facts : CandidateFacts)
    (happlicable : isApplicable facts = true)
    (hknown : facts.originKnown = true) (huser : facts.originIsUser = false) :
    candidateFactsIsUser facts = false := by
  simp [candidateFactsIsUser, happlicable, hknown, huser]

theorem unknown_origin_non_kotlin_falls_back_to_user (facts : CandidateFacts)
    (happlicable : isApplicable facts = true)
    (hknown : facts.originKnown = false) (hkotlin : facts.fqNameFirstIsKotlin = false) :
    candidateFactsIsUser facts = true := by
  simp [candidateFactsIsUser, happlicable, hknown, hkotlin]

theorem unknown_origin_kotlin_falls_back_to_stdlib (facts : CandidateFacts)
    (happlicable : isApplicable facts = true)
    (hknown : facts.originKnown = false) (hkotlin : facts.fqNameFirstIsKotlin = true) :
    candidateFactsIsUser facts = false := by
  simp [candidateFactsIsUser, happlicable, hknown, hkotlin]

theorem scan_stops_at_first_success (word : UInt64) (tail : List UInt64)
    (huser : candidateFactsIsUser (decodeCandidate word) = true) :
    scanCandidateWords (word :: tail) = true := by
  simp [scanCandidateWords, huser]

theorem scan_skips_rejected_candidate (word : UInt64) (tail : List UInt64)
    (huser : candidateFactsIsUser (decodeCandidate word) = false) :
    scanCandidateWords (word :: tail) = scanCandidateWords tail := by
  simp [scanCandidateWords, huser]

end ParserProofs.PrimitiveFloorDivOverride

set_option warningAsError true

namespace ParserProofs.VirtualCallPlan

inductive DispatchSelector where
  | vtable (slot : Nat)
  | itable (interfaceSlot methodSlot : Nat)
  | itableDynamic (interfaceType methodSlot : Nat)
  deriving BEq, DecidableEq, Repr

structure PhysicalCallPlan where
  selector : DispatchSelector
  argumentPositions : List Nat
  thrownChannelPosition : Option Nat

def physicalPositions : Nat → List Nat
  | 0 => []
  | n + 1 => 0 :: (physicalPositions n).map Nat.succ

def plan (argumentCount : Nat) (selector : DispatchSelector) (appendThrownChannel : Bool) : PhysicalCallPlan :=
  { selector,
    argumentPositions := physicalPositions argumentCount,
    thrownChannelPosition := if appendThrownChannel then some argumentCount else none }

theorem physical_positions_length : (count : Nat) → (physicalPositions count).length = count
  | 0 => rfl
  | n + 1 => by simp [physicalPositions, physical_positions_length n]

theorem selector_is_input (argumentCount : Nat) (selector : DispatchSelector) (appendThrownChannel : Bool) :
    (plan argumentCount selector appendThrownChannel).selector = selector := rfl

theorem receiver_is_first (argumentCount : Nat) (selector : DispatchSelector) (appendThrownChannel : Bool)
    (h : 0 < argumentCount) :
    (plan argumentCount selector appendThrownChannel).argumentPositions.head? = some 0 := by
  cases argumentCount with
  | zero => contradiction
  | succ _ => rfl

theorem argument_positions_are_physical_order (argumentCount : Nat) (selector : DispatchSelector) (appendThrownChannel : Bool) :
    (plan argumentCount selector appendThrownChannel).argumentPositions = physicalPositions argumentCount := rfl

theorem thrown_channel_follows_arguments (argumentCount : Nat) (selector : DispatchSelector) :
    (plan argumentCount selector true).thrownChannelPosition = some argumentCount := rfl

theorem no_thrown_channel_when_not_appended (argumentCount : Nat) (selector : DispatchSelector) :
    (plan argumentCount selector false).thrownChannelPosition = none := rfl

end ParserProofs.VirtualCallPlan
