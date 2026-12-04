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

  Per-parameter oracle bits (AMParams, parallel lists indexed by parameter):
    vararg / hasDefault / callableType

  The scan result mirrors the Swift outcomes: failure, or success with the
  value mapping and context mapping.  The missingParameterValue epilogue is
  reported as the index+1 of the first missing required parameter.
-/

import Init.Data.List.Lemmas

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
  vararg : List Bool
  hasDefault : List Bool
  callableType : List Bool
  deriving Repr

def AMParams.isRequired (params : AMParams) (index : Nat) : Bool :=
  !(params.vararg[index]?.getD false) && !(params.hasDefault[index]?.getD false)

def AMParams.acceptsArity (params : AMParams) (parameterCount argumentCount : Nat) : Bool :=
  let declaredDefaults := min parameterCount params.hasDefault.length
  let required := (List.range declaredDefaults).countP params.isRequired
  decide (required ≤ argumentCount) &&
    (params.vararg.any id || decide (argumentCount ≤ parameterCount))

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
  boundNonVararg : List Nat
  boundNamedVararg : List Nat
  mapping : List (Nat × Nat)   -- (argIndex, paramIndex), in argument order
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

/-- Count of required (non-vararg, unbound, no-default) parameters after `paramIndex`. -/
private def trailingRequiredCount (params : AMParams) (bound : List Nat) (paramCount paramIndex : Nat) : Nat :=
  let indices := List.range' (paramIndex + 1) (paramCount - (paramIndex + 1))
  indices.countP fun i => params.isRequired i && !mem i bound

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
        if !isVar && mem cursor st.boundNonVararg then go (cursor + 1) fuel
        else if isVar then
          if mem cursor st.boundNamedVararg then go (cursor + 1) fuel
          else
            if argTrailingMarked then cursor
            else
              let trailingCount := trailingRequiredCount params st.boundNonVararg paramCount cursor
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
      else if mem lastParam st.boundNonVararg then 0
      else if argIndex == argCount - 1 then lastParam + 1
      else 0
    else if !callable then 0
    else scanBack params st paramCount paramCount (paramCount - 1)
where
  scanBack (params : AMParams) (st : AMState) (paramCount fuel idx : Nat) : Nat :=
    match fuel with
    | 0 => 0
    | fuel' + 1 =>
      if idx < st.cursor then 0
      else if idx >= paramCount then 0
      else
        let okType := params.callableType[idx]?.getD false
        let isVar := params.vararg[idx]?.getD false
        let blockedParam := !okType || isVar || mem idx st.boundNonVararg
        if blockedParam then
          if idx == 0 then 0 else scanBack params st paramCount fuel' (idx - 1)
        else
          let afters := List.range' (idx + 1) (paramCount - (idx + 1))
          let blocked := afters.any fun j => params.isRequired j && !mem j st.boundNonVararg
          if blocked then
            if idx == 0 then 0 else scanBack params st paramCount fuel' (idx - 1)
          else idx + 1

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
    else if mem pi (st.mapping.map Prod.snd) then none
    else
      let isVar := params.vararg[pi]?.getD false
      if !isVar && mem pi st.boundNonVararg then none
      else some { st with
        boundNonVararg := if isVar then st.boundNonVararg else pi :: st.boundNonVararg,
        mapping := st.mapping ++ [(argIndex, pi)],
        maxBound := max st.maxBound pi,
        cursor := max st.cursor (pi + 1) }
  else if arg.trailingExplicit then
    if arg.labelPresent || arg.spread then none
    else
      let tl := trailingLambdaIndex params st paramCount argIndex argCount true arg.callable
      if tl == 0 then none
      else
        let pi := tl - 1
        some { st with
          boundNonVararg := pi :: st.boundNonVararg,
          mapping := st.mapping ++ [(argIndex, pi)],
          maxBound := max st.maxBound pi,
          cursor := max st.cursor (pi + 1) }
  else if arg.labelPresent then
    if arg.valueParamRes == 0 then none
    else
      let pi := arg.valueParamRes - 1
      let outOfOrder := pi != st.cursor
      if arg.spread && !(params.vararg[pi]?.getD false) then none
      else if params.vararg[pi]?.getD false then
        if mem pi (st.mapping.map Prod.snd) then none
        else some { st with
          sawNamed := true,
          sawOutOfOrder := st.sawOutOfOrder || outOfOrder,
          boundNamedVararg := pi :: st.boundNamedVararg,
          mapping := st.mapping ++ [(argIndex, pi)],
          maxBound := max st.maxBound pi,
          cursor := if pi == st.cursor then st.cursor + 1 else st.cursor }
      else
        if mem pi st.boundNonVararg then none
        else some { st with
          sawNamed := true,
          sawOutOfOrder := st.sawOutOfOrder || outOfOrder,
          boundNonVararg := pi :: st.boundNonVararg,
          mapping := st.mapping ++ [(argIndex, pi)],
          maxBound := max st.maxBound pi,
          cursor := if pi == st.cursor then st.cursor + 1 else st.cursor }
  else if st.sawNamed then
    -- positional after named: try trailing lambda first
    let tl := trailingLambdaIndex params st paramCount argIndex argCount false (arg.callable && !arg.trailingMarker)
    if tl != 0 && tl - 1 >= st.maxBound.toNat then
      let pi := tl - 1
      if mem pi st.boundNonVararg then none
      else some { st with
        boundNonVararg := pi :: st.boundNonVararg,
        mapping := st.mapping ++ [(argIndex, pi)],
        maxBound := max st.maxBound pi,
        cursor := if pi == st.cursor then st.cursor + 1 else st.cursor }
    else
      let cursor := advanceCursor params st paramCount argIndex argCount arg.trailingMarker
      if st.sawOutOfOrder || cursor >= paramCount || cursor < st.maxBound then none
      else if arg.spread && !(params.vararg[cursor]?.getD false) then none
      else if mem cursor st.boundNamedVararg then none
      else
        let isVar := params.vararg[cursor]?.getD false
        some { st with
          boundNonVararg := if isVar then st.boundNonVararg else cursor :: st.boundNonVararg,
          mapping := st.mapping ++ [(argIndex, cursor)],
          maxBound := max st.maxBound cursor,
          cursor := if isVar then cursor else cursor + 1 }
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
        if mem pi st.boundNamedVararg then none
        else some { st with mapping := st.mapping ++ [(argIndex, pi)] }
      else
        some { st with
          boundNonVararg := pi :: st.boundNonVararg,
          mapping := st.mapping ++ [(argIndex, pi)],
          maxBound := max st.maxBound pi,
          cursor := if pi == cursor then cursor + 1 else max cursor (pi + 1) }

/-- The main scan: fold amStep over the argument list. -/
def amScan (params : AMParams) (paramCount argCount : Nat) (args : List AMArg) : AMResult :=
  let initial : AMState := {
    cursor := 0, maxBound := -1, sawNamed := false, sawOutOfOrder := false,
    boundNonVararg := [], boundNamedVararg := [], mapping := [] }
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
      !(params.vararg[i]?.getD false) && !mem i st.boundNonVararg && !(params.hasDefault[i]?.getD false))
    match missing with
    | some i => .missingParameterValue (i + 1)
    | none => .success st.mapping

end ParserProofs

namespace ParserProofs

/-- Context-argument pre-pass (`buildArgumentMappings` outer level): labeled
    arguments resolving to context parameters must be non-spread, free of
    trailing markers, and duplicate-free.  Also enforces KEEP-448: no
    positional argument after the last explicit context argument.
    Returns none on failure, else the context mapping and the compacted
    value-argument index list. -/
def amContextPass (args : List AMArg) : Option (List (Nat × Nat) × List Nat) :=
  let indexed := args.zipIdx.map (fun (a, i) => (i, a))
  let labeled := indexed.filter (fun (_, a) => a.labelPresent && a.ctxParamRes != 0)
  -- validity: non-spread, no trailing marker, duplicate-free context targets
  let valid := labeled.all (fun (_, a) => !a.spread && !a.trailingExplicit)
  let targets := labeled.map (fun (_, a) => a.ctxParamRes)
  let dupFree := targets.length == targets.eraseDups.length
  if !valid || !dupFree then none
  else
    let ctxMap := labeled.map (fun (i, a) => (i, a.ctxParamRes - 1))
    let ctxIndices := ctxMap.map Prod.fst
    -- KEEP-448: positional argument after the last explicit context argument fails
    match ctxIndices.max? with
    | some lastCtx =>
      let bad := indexed.any (fun (i, a) =>
        i > lastCtx && !mem i ctxIndices && !a.labelPresent)
      if bad then none
      else some (ctxMap, indexed.filterMap (fun (i, _) => if mem i ctxIndices then none else some i))
    | none =>
      some (ctxMap, indexed.filterMap (fun (i, _) => if mem i ctxIndices then none else some i))

end ParserProofs
