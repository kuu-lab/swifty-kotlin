import Std.Data.HashSet.Basic

section

/-! Pure decisions for typing and joining Kotlin when branches. -/

section
set_option warningAsError true

namespace ParserProofs

def initializationBranchMask (isExhaustive : Bool) (branchCompletes : List Bool) : List Bool :=
  branchCompletes.map fun completes => isExhaustive && completes

def includesIncomingState (isExhaustive : Bool) : Bool :=
  !isExhaustive

def resultIsUnit (isExhaustive isStatementContext : Bool) : Bool :=
  !isExhaustive && isStatementContext

def localInitializedAtJoin
    (isExhaustive : Bool) (branchCompletes evidence : List Bool) : Bool :=
  isExhaustive &&
    branchCompletes.length == evidence.length &&
    branchCompletes.any id &&
    (List.zip branchCompletes evidence).all fun branch => !branch.1 || branch.2

theorem exhaustive_initializes_all_completing_branches (branches : List Bool) :
    initializationBranchMask true branches = branches := by
  simp [initializationBranchMask]

theorem nonexhaustive_initializes_no_branches (branches : List Bool) :
    initializationBranchMask false branches = branches.map fun _ => false := by
  simp [initializationBranchMask]

theorem terminal_branch_is_not_an_initialization_target (isExhaustive : Bool) :
    initializationBranchMask isExhaustive [false] = [false] := by
  cases isExhaustive <;> rfl

theorem incoming_state_is_included_iff_nonexhaustive (isExhaustive : Bool) :
    includesIncomingState isExhaustive = !isExhaustive := rfl

theorem unit_result_iff_nonexhaustive_statement
    (isExhaustive isStatementContext : Bool) :
    resultIsUnit isExhaustive isStatementContext = true ↔
      isExhaustive = false ∧ isStatementContext = true := by
  cases isExhaustive <;> cases isStatementContext <;> simp [resultIsUnit]

theorem terminal_branch_does_not_defeat_initialization :
    localInitializedAtJoin true [true, false] [true, false] = true := by
  decide

theorem every_completing_branch_must_initialize :
    localInitializedAtJoin true [true, true] [true, false] = false := by
  decide

theorem nonexhaustive_branch_does_not_initialize_local :
    localInitializedAtJoin false [true] [true] = false := by
  decide

theorem no_completing_branches_do_not_initialize_local :
    localInitializedAtJoin true [false, false] [true, true] = false := by
  decide

theorem mismatched_evidence_does_not_initialize_local :
    localInitializedAtJoin true [true, true] [true] = false := by
  decide

end ParserProofs
end

namespace ParserProofs.WhenSiblingRetry

def isSibling (isError isNothing : Bool) : Bool :=
  !isError && !isNothing

def enabled (hasExpectedType : Bool) : Bool :=
  !hasExpectedType

def expectation (siblingCount : Nat) (includesCurrent : Bool) : UInt8 :=
  if siblingCount <= (if includesCurrent then 1 else 0) then 0
  else if includesCurrent then 2
  else 1

def attempts (wasError conforms hasErrors : Bool) : UInt8 :=
  if wasError then 1
  else if !conforms then 2
  else if hasErrors then 1
  else 0

def restore (adopted hasRemovedErrors : Bool) : Bool :=
  !adopted && hasRemovedErrors

theorem skips_contextual_retry : enabled true = false := rfl

theorem excludes_error_and_nothing (b : Bool) :
    isSibling true b = false ∧ isSibling b true = false := by
  cases b <;> decide

theorem expectation_falls_back_without_others :
    expectation 0 false = 0 ∧ expectation 1 true = 0 := by decide

theorem retry_on_residual_errors : attempts false true true = 1 := rfl

theorem never_restores_after_adoption (b : Bool) : restore true b = false := rfl

theorem restores_removed_errors_after_all_attempts_fail : restore false true = true := rfl

end ParserProofs.WhenSiblingRetry

end

section

set_option warningAsError true

namespace ParserProofs.WhenConditionDeduplication

abbrev Key := List UInt64

inductive SymbolKind where
  | qualifier | local | property | field | other
  deriving DecidableEq

structure SymbolFacts where
  kind : SymbolKind
  id : UInt64
  isConst : Bool := false
  isEnumEntry : Bool := false
  isMutable : Bool := false
  isLateinit : Bool := false
  isOpen : Bool := false
  isAbstract : Bool := false
  isImported : Bool := false
  isOverride : Bool := false
  isFinal : Bool := false
  hasCustomGetter : Bool := false
  hasDelegate : Bool := false
  hasExtensionReceiver : Bool := false

private def SymbolFacts.unstableRead (symbol : SymbolFacts) : Bool :=
  symbol.isMutable || symbol.isLateinit || symbol.isOpen || symbol.isAbstract || symbol.isImported
    || (symbol.isOverride && !symbol.isFinal) || symbol.hasCustomGetter || symbol.hasDelegate
    || symbol.hasExtensionReceiver

inductive Fact where
  | literal (kind value : UInt64)
  | name (symbol : SymbolFacts)
  | member (symbol : SymbolFacts) (isCall : Bool)
  | typeTest (target : Option UInt64) (negated usesSubject : Bool)
  | unknown

private def symbolKey (id : UInt64) : Key := [11, id]

def symbolReadKey (symbol : SymbolFacts) : Option Key :=
  match symbol.kind with
  | .qualifier => some (symbolKey symbol.id)
  | .local | .field | .property =>
    if symbol.isConst || symbol.isEnumEntry || !symbol.unstableRead then
      some (symbolKey symbol.id)
    else none
  | .other => none

def memberKey (receiver : Option Key) (symbol : SymbolFacts) (isCall : Bool) : Option Key := do
  if isCall then none else
    let base ← receiver
    match symbol.kind with
    | .qualifier => some (symbolKey symbol.id)
    | .field | .property =>
      if symbol.isConst || symbol.isEnumEntry then some (symbolKey symbol.id)
      else if symbol.unstableRead then none
      else some (12 :: symbol.id :: base)
    | .local | .other => none

def step (receiver : Option Key) (fact : Fact) : Option Key :=
  match fact with
  | .literal kind value => some [kind, value]
  | .name symbol => symbolReadKey symbol
  | .member symbol isCall => memberKey receiver symbol isCall
  | .typeTest target negated usesSubject =>
    if usesSubject then target.map (fun id => [13, id, if negated then 1 else 0]) else none
  | .unknown => none

def key (facts : List Fact) : Option Key :=
  facts.foldl step none

def mark (seen : Std.HashSet Key) (key : Option Key) : Bool × Std.HashSet Key :=
  match key with
  | none => (true, seen)
  | some k =>
    if seen.contains k then (false, seen)
    else (true, seen.insert k)

def keepMask (keys : List (Option Key)) : List Bool :=
  go keys ∅ []
where
  go (keys : List (Option Key)) (seen : Std.HashSet Key) (kept : List Bool) : List Bool :=
    match keys with
    | [] => kept.reverse
    | k :: rest =>
      let (keep, nextSeen) := mark seen k
      go rest nextSeen (keep :: kept)

theorem keepMaskLength (keys : List (Option Key)) : (keepMask keys).length = keys.length := by
  have lengthGo (keys : List (Option Key)) (seen : Std.HashSet Key) (kept : List Bool) :
      (keepMask.go keys seen kept).length = keys.length + kept.length := by
    induction keys generalizing seen kept with
    | nil => simp [keepMask.go]
    | cons k keys ih =>
      simp only [keepMask.go, ih, List.length_cons]
      omega
  simpa [keepMask] using lengthGo keys ∅ []

theorem unknownIsKept (seen : Std.HashSet Key) : mark seen none = (true, seen) := rfl

theorem freshKeyIsKept (seen : Std.HashSet Key) (k : Key) (fresh : seen.contains k = false) :
    mark seen (some k) = (true, seen.insert k) := by
  simp [mark, fresh]

theorem repeatedKeyIsDropped (seen : Std.HashSet Key) (k : Key) (present : seen.contains k = true) :
    mark seen (some k) = (false, seen) := by
  simp [mark, present]

theorem explicitCallHasNoKey (receiver : Option Key) (symbol : SymbolFacts) :
    memberKey receiver symbol true = none := rfl

theorem unknownReceiverHasNoMemberKey (symbol : SymbolFacts) (isCall : Bool) :
    memberKey none symbol isCall = none := by
  cases isCall <;> rfl

end ParserProofs.WhenConditionDeduplication

end
