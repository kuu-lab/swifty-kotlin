import Std.Data.HashMap
import Std.Data.HashSet

section

-- KUU-4906: suspend conversion source selection. Converting a value to a
-- suspend function type is possible only for a non-suspend function source;
-- already-suspend inputs and non-function sources are distinguished.

namespace ParserProofs

/-- The shape of the conversion source. -/
inductive ConversionSource where
  /-- source is a function type directly -/
  | functionType (isSuspend : Bool) (nonNull : Bool)
  /-- source is a class type with a direct non-suspend nominal function -/
  | classDirectFunction (nonNull : Bool)
  /-- source is a class type resolvable only through an inherited FunctionN interface -/
  | classInheritedOnly
  /-- source is a class type with no usable function interface -/
  | classNoFunction
  /-- source is neither a function type nor a class type -/
  | other

/-- The conversion decision. -/
inductive ConversionDecision where
  /-- conversion proceeds with the source's own function type -/
  | useDirect
  /-- conversion proceeds through the inherited non-suspend FunctionN interface -/
  | useInherited
  /-- no conversion is possible -/
  | reject

/-- The source-selection decision mirroring `suspendConversionSourceFunctionType`:
    conversion requires a suspend function target, a non-suspend non-null
    function source; class-typed sources prefer their direct function type and
    fall back to the inherited interface. -/
def conversionDecision (targetIsSuspendFunction : Bool) : ConversionSource → ConversionDecision
  | .functionType isSuspend nonNull =>
      if targetIsSuspendFunction && !isSuspend && nonNull then .useDirect else .reject
  | .classDirectFunction nonNull =>
      if targetIsSuspendFunction && nonNull then .useDirect else .reject
  | .classInheritedOnly =>
      if targetIsSuspendFunction then .useInherited else .reject
  | _ => .reject

/-- An already-suspend function source is never converted. -/
theorem suspend_source_rejected (targetIsSuspendFunction nonNull : Bool) :
    conversionDecision targetIsSuspendFunction (.functionType true nonNull) = .reject := by
  cases targetIsSuspendFunction <;> cases nonNull <;> rfl

/-- A non-function source is never converted. -/
theorem other_source_rejected (targetIsSuspendFunction : Bool) :
    conversionDecision targetIsSuspendFunction .other = .reject := rfl

/-- Without a suspend function target, nothing converts. -/
theorem no_suspend_target_rejected (source : ConversionSource) :
    conversionDecision false source = .reject := by
  cases source with
  | functionType isSuspend nonNull => cases isSuspend <;> cases nonNull <;> rfl
  | classDirectFunction nonNull => cases nonNull <;> rfl
  | classInheritedOnly => rfl
  | classNoFunction => rfl
  | other => rfl

/-- Successful conversion of a direct function type implies the source is
    non-suspend and non-null. -/
theorem direct_success_non_suspend (nonNull : Bool) :
    conversionDecision true (.functionType false nonNull) = .useDirect → nonNull = true := by
  cases nonNull <;> simp [conversionDecision]

end ParserProofs

end

section

namespace ParserProofs

def reshapeSuspendArgIndices (argCount masks : Nat) : List Nat :=
  let dropCount := if masks == 0 then 0 else masks + 1
  let keepCount := argCount - dropCount
  (List.range keepCount) ++ [argCount] ++ (List.range dropCount).map fun i => keepCount + i

theorem reshape_length (argCount masks : Nat) (h : masks = 0 ∨ masks + 1 ≤ argCount) :
    (reshapeSuspendArgIndices argCount masks).length = argCount + 1 := by
  unfold reshapeSuspendArgIndices
  simp only [List.length_append, List.length_range, List.length_map, List.length_cons, List.length_nil]
  split
  · omega
  · rename_i hn
    have hle : masks + 1 ≤ argCount := by
      cases h with
      | inl hz => simp [hz] at hn
      | inr hle => exact hle
    omega

theorem reshape_frame_present (argCount masks : Nat) :
    argCount ∈ reshapeSuspendArgIndices argCount masks := by
  unfold reshapeSuspendArgIndices
  simp [List.mem_append]

end ParserProofs

end

section

namespace ParserProofs.SuspendObjectEntries

inductive Event where
  | literal (expr value : UInt64)
  | copy (source target : UInt64)
  | interface (typeExpr slot : UInt64)
  | method (slot instruction : UInt64)

private inductive Fact where
  | unknown
  | literal (value : UInt64)
  | ambiguous
  deriving DecidableEq, Inhabited

private def Fact.join (left right : Fact) : Fact :=
  match left, right with
  | .unknown, fact | fact, .unknown => fact
  | .literal a, .literal b => if a = b then .literal a else .ambiguous
  | _, _ => .ambiguous

private def Fact.rank : Fact → Nat
  | .unknown => 0
  | .literal _ => 1
  | .ambiguous => 2

private theorem Fact.join_ambiguous (right : Fact) :
    Fact.join .ambiguous right = .ambiguous := by
  cases right <;> rfl

private theorem Fact.join_raises_rank (left right : Fact) (h : left.join right ≠ left) :
    left.rank < (left.join right).rank := by
  cases left <;> cases right <;> simp [Fact.join, Fact.rank] at h ⊢
  rename_i a b
  split <;> simp_all

private def collectFacts (events : Array Event) : Std.HashMap UInt64 Fact := Id.run do
  let mut facts : Std.HashMap UInt64 Fact := {}
  let mut successors : Std.HashMap UInt64 (List UInt64) := {}
  let mut pending : List UInt64 := []
  for event in events do
    match event with
    | .literal expr value =>
      let previous := facts.getD expr .unknown
      let next := previous.join (.literal value)
      if next ≠ previous then
        facts := facts.insert expr next
        pending := expr :: pending
    | .copy source target =>
      successors := successors.insert source (target :: successors.getD source [])
    | _ => pure ()
  repeat
    let expr :: rest := pending | break
    pending := rest
    let fact := facts.getD expr .unknown
    for target in successors.getD expr [] do
      let previous := facts.getD target .unknown
      let next := previous.join fact
      if next ≠ previous then
        facts := facts.insert target next
        pending := target :: pending
  return facts

def plan (suspendTypes : Std.HashSet UInt64) (events : Array Event) : Array UInt64 := Id.run do
  let facts := collectFacts events
  let mut suspendSlots : Std.HashSet UInt64 := {}
  let mut registrations := #[]
  for event in events do
    match event with
    | .interface typeExpr slot =>
      if let .literal value := facts.getD typeExpr .unknown then
        if suspendTypes.contains value then
          suspendSlots := suspendSlots.insert slot
    | .method slot instruction =>
      if suspendSlots.contains slot then
        registrations := registrations.push instruction
    | _ => pure ()
  return registrations

end ParserProofs.SuspendObjectEntries

end
