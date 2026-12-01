set_option warningAsError true

namespace ParserProofs.TailrecPlan

/-- Only the KIR instructions relevant to recognizing a tail continuation. -/
inductive Instruction where
  | boundary
  | nop
  | jump (target : Nat)
  | copy (source destination : UInt64)
  | unit (destination : UInt64)
  | unbox (source destination : UInt64)
  | checkThrown (value : UInt64) (target : Nat)
  | returnValue (value : UInt64) (matchesReturnType : Bool)
  | returnUnit
  | rethrow (value : UInt64)
  | other
  deriving Inhabited

structure CallSite where
  index : Nat
  callee : Option UInt64
  argumentCount : Nat
  result : Option UInt64
  thrownResult : Option UInt64
  resultMatchesReturnType : Bool
  /-- An empty list denotes absent or unresolved mask words. -/
  defaultMasks : List UInt64

-- The continuation follows one fixed successor at each instruction. A walk that
-- has not stopped after body.size instructions must have revisited an index.
/-- A thrown value follows the taken edge of a matching null check. -/
private def rethrows (body : Array Instruction) (value : UInt64) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, index =>
    match body[index]? with
    | some .boundary | some .nop | some (.unit _) => rethrows body value fuel (index + 1)
    | some (.jump target) => rethrows body value fuel target
    | some (.checkThrown checked target) => checked == value && rethrows body value fuel target
    | some (.rethrow thrown) => thrown == value
    | _ => false

/-- Follow the normal edge through copies, unboxing, and transparent joins. -/
private def reachesReturn (body : Array Instruction) (call : CallSite) :
    Nat → Nat → List UInt64 → List UInt64 → Bool
  | 0, _, _, _ => false
  | fuel + 1, index, aliases, units =>
    match body[index]? with
    | some .boundary => reachesReturn body call fuel (index + 1) aliases units
    | some (.jump target) => reachesReturn body call fuel target aliases units
    | some (.copy source destination) =>
      if aliases.contains source then
        reachesReturn body call fuel (index + 1) (destination :: aliases) units
      else if units.contains source then
        reachesReturn body call fuel (index + 1) aliases (destination :: units)
      else false
    | some (.unit destination) =>
      reachesReturn body call fuel (index + 1) aliases (destination :: units)
    | some (.unbox source destination) =>
      aliases.contains source && reachesReturn body call fuel (index + 1) (destination :: aliases) units
    | some (.checkThrown value target) =>
      call.thrownResult == some value && rethrows body value body.size target &&
        reachesReturn body call fuel (index + 1) aliases units
    | some (.returnValue value matchesReturnType) =>
      aliases.contains value ||
        (units.contains value && call.resultMatchesReturnType && matchesReturnType)
    | some .returnUnit => true
    | _ => false

def isTailContinuation (body : Array Instruction) (call : CallSite) : Bool :=
  reachesReturn body call body.size (call.index + 1) call.result.toList []

def canReenter (function stub : UInt64) (call : CallSite) : Bool :=
  if call.callee == some stub then
    !call.defaultMasks.isEmpty && call.defaultMasks.all (· == 0)
  else
    call.callee == some function

structure ArgumentPlan where
  snapshots : List Nat
  writes : List Nat
  deriving DecidableEq

/-- Receiver slots are ordinary arguments here. Extra stub operands follow the parameters. -/
def planArguments (argumentCount parameterCount : Nat) : ArgumentPlan :=
  let slots := List.range (min argumentCount parameterCount)
  ⟨slots, slots⟩

def planCall (body : Array Instruction) (function stub : UInt64) (parameterCount : Nat)
    (call : CallSite) : Option ArgumentPlan :=
  if canReenter function stub call && isTailContinuation body call then
    some (planArguments call.argumentCount parameterCount)
  else none

theorem planCall_some_iff (body : Array Instruction) (function stub : UInt64)
    (parameterCount : Nat) (call : CallSite) (plan : ArgumentPlan) :
    planCall body function stub parameterCount call = some plan ↔
      (if call.callee = some stub then
        call.defaultMasks ≠ [] ∧ ∀ mask ∈ call.defaultMasks, mask = 0
      else call.callee = some function) ∧
      isTailContinuation body call = true ∧ planArguments call.argumentCount parameterCount = plan := by
  by_cases h : call.callee = some stub <;>
    simp [planCall, canReenter, h, List.all_eq_true, Bool.and_eq_true, List.isEmpty_iff, and_assoc]

def planCalls (body : Array Instruction) (function stub : UInt64) (parameterCount : Nat)
    (calls : List CallSite) : List (Nat × ArgumentPlan) :=
  calls.filterMap fun call => (planCall body function stub parameterCount call).map (call.index, ·)

theorem planned_call_iff (body : Array Instruction) (function stub : UInt64)
    (parameterCount : Nat) (calls : List CallSite) (index : Nat) (plan : ArgumentPlan) :
    (index, plan) ∈ planCalls body function stub parameterCount calls ↔
      ∃ call ∈ calls, call.index = index ∧ planCall body function stub parameterCount call = some plan := by
  constructor
  · intro h
    obtain ⟨call, member, planned⟩ := List.mem_filterMap.mp h
    cases hc : planCall body function stub parameterCount call with
    | none => simp [hc] at planned
    | some actual =>
      have ⟨hi, hp⟩ : call.index = index ∧ actual = plan := by simpa [hc] using planned
      exact ⟨call, member, hi, hp ▸ hc⟩
  · rintro ⟨call, member, hi, planned⟩
    exact List.mem_filterMap.mpr ⟨call, member, by simp [hi, planned]⟩

/-- Read every operand against an immutable pre-jump state, then pair each write
    with its saved value. Source and destination slots can alias in the original state. -/
def assignments (plan : ArgumentPlan) (readOld : Nat → α) : List (Nat × α) :=
  plan.writes.zip (plan.snapshots.map readOld)

theorem assignments_use_old_values (argumentCount parameterCount : Nat) (readOld : Nat → α) :
    assignments (planArguments argumentCount parameterCount) readOld =
      (List.range (min argumentCount parameterCount)).map (fun slot => (slot, readOld slot)) := by
  have pairSnapshots (slots : List Nat) :
      slots.zip (slots.map readOld) = slots.map (fun slot => (slot, readOld slot)) := by
    induction slots with
    | nil => rfl
    | cons slot rest ih => simp [ih]
  exact pairSnapshots _

end ParserProofs.TailrecPlan
