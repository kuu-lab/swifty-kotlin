import Std.Data.HashSet
import Init.Data.List.Lemmas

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
    | a :: rest =>
      match amStep params paramCount argCount st argIndex a with
      | none => none
      | some st' => go st' (argIndex + 1) rest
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
