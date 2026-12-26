import Std.Data.HashSet.Basic

section

section
namespace ParserProofs.AbstractMemberDelegation

structure MemberShape where
  name : UInt32
  kind : UInt8
  parameterCount : UInt64
  hasExtensionReceiver : Bool
  isSuspend : Bool
  isMutable : Bool

def shapeMatches (provided required : MemberShape) : Bool :=
  provided.name == required.name &&
  provided.kind == required.kind &&
  provided.parameterCount == required.parameterCount &&
  provided.hasExtensionReceiver == required.hasExtensionReceiver &&
  provided.isSuspend == required.isSuspend &&
  (provided.isMutable || !required.isMutable)

inductive ResultMatch where
  | reject
  | accept
  | checkSubtype
  deriving DecidableEq

def resultMatch (resultsEqual requiredMutable hasTypeParameters : Bool) : ResultMatch :=
  if resultsEqual then .accept
  else if requiredMutable || hasTypeParameters then .reject
  else .checkSubtype

theorem shapeMatches_iff (provided required : MemberShape) :
    shapeMatches provided required = true ↔
      provided.name = required.name ∧ provided.kind = required.kind ∧
      provided.parameterCount = required.parameterCount ∧
      provided.hasExtensionReceiver = required.hasExtensionReceiver ∧
      provided.isSuspend = required.isSuspend ∧
      (provided.isMutable = true ∨ required.isMutable = false) := by
  simp [shapeMatches, Bool.and_eq_true, and_assoc]

theorem identicalResultsAccepted (requiredMutable hasTypeParameters : Bool) :
    resultMatch true requiredMutable hasTypeParameters = .accept := rfl

theorem checkSubtype_iff (resultsEqual requiredMutable hasTypeParameters : Bool) :
    resultMatch resultsEqual requiredMutable hasTypeParameters = .checkSubtype ↔
      resultsEqual = false ∧ requiredMutable = false ∧ hasTypeParameters = false := by
  cases resultsEqual <;> cases requiredMutable <;> cases hasTypeParameters <;>
    decide

end ParserProofs.AbstractMemberDelegation

end

section

namespace ParserProofs.AbstractMemberDelegationTraversal

structure Node where
  kind : UInt8
  supertypes : Array UInt64
  delegatedInterfaces : Array UInt64
  deriving Inhabited

structure Graph where
  rootClass : UInt64
  nodes : Array (Option Node)
  deriving Inhabited

structure Plan where
  delegatedPairs : Array UInt64
  delegatedNominals : Array UInt64
  deriving Inhabited

private def classLike (kind : UInt8) : Bool := kind == 1
private def interfaceKind (kind : UInt8) : Bool := kind == 2

private def nodeAt (graph : Graph) (symbol : UInt64) : Option Node :=
  graph.nodes[symbol.toNat]?.getD none

/-- Collect direct and inherited delegation pairs in the same LIFO order as
`unimplementedAbstractMembers`, skipping non-class supertypes and re-entries. -/
def delegatedPairs (graph : Graph) : Array UInt64 × Array UInt64 := Id.run do
  let mut pairs : Array UInt64 := #[]
  let mut delegatedQueue : Array UInt64 := #[]
  let mut classQueue : Array UInt64 := #[]
  let mut visited := Array.replicate graph.nodes.size false

  if graph.rootClass.toNat < graph.nodes.size then
    visited := visited.set! graph.rootClass.toNat true

  if let some root := nodeAt graph graph.rootClass then
    classQueue := root.supertypes
    for interface in root.delegatedInterfaces do
      pairs := pairs.push graph.rootClass |>.push interface
      delegatedQueue := delegatedQueue.push interface

  while !classQueue.isEmpty do
    let ancestor := classQueue.back?.getD 0
    classQueue := classQueue.pop
    if ancestor.toNat < graph.nodes.size then
      let index := ancestor.toNat
      if !(visited[index]?.getD false) then
        if let some node := nodeAt graph ancestor then
          if classLike node.kind then
            visited := visited.set! index true
            for interface in node.delegatedInterfaces do
              pairs := pairs.push ancestor |>.push interface
              delegatedQueue := delegatedQueue.push interface
            classQueue := classQueue.append node.supertypes

  return (pairs, delegatedQueue)

/-- Follow interface supertypes from delegated interfaces, retaining each
nominal once so diamonds and malformed cycles terminate. -/
def delegatedNominals (graph : Graph) (delegatedQueue : Array UInt64) : Array UInt64 := Id.run do
  let mut pending := delegatedQueue
  let mut visited : Std.HashSet UInt64 := {}
  let mut nominals : Array UInt64 := #[]
  while !pending.isEmpty do
    let interface := pending.back?.getD 0
    pending := pending.pop
    if !visited.contains interface then
      visited := visited.insert interface
      nominals := nominals.push interface
      if let some node := nodeAt graph interface then
        for supertype in node.supertypes do
          if let some superNode := nodeAt graph supertype then
            if interfaceKind superNode.kind then
              pending := pending.push supertype
  return nominals

def plan (graph : Graph) : Plan :=
  let (pairs, delegatedQueue) := delegatedPairs graph
  { delegatedPairs := pairs, delegatedNominals := delegatedNominals graph delegatedQueue }

end ParserProofs.AbstractMemberDelegationTraversal

end

section
set_option warningAsError true

namespace ParserProofs.InheritedInterfaceAccessors

structure Accessors where
  getter : Bool
  setter : Bool

structure Candidate where
  isMutable : Bool
  getterMatches : Bool
  setterMatches : Bool

def step (accessors : Accessors) (supportsSetter : Bool) (candidate : Candidate) :
    Accessors × Bool :=
  let getter := accessors.getter || candidate.getterMatches
  let setter := accessors.setter ||
    (supportsSetter && candidate.isMutable && candidate.setterMatches)
  (⟨getter, setter⟩, getter && (!supportsSetter || setter))

theorem read_only_owner_stops_at_first_getter (accessors : Accessors) (candidate : Candidate) :
    (step accessors false candidate).2 = (accessors.getter || candidate.getterMatches) := by
  simp [step]

theorem read_only_candidate_cannot_add_setter (accessors : Accessors) (supportsSetter : Bool)
    (candidate : Candidate) (h : candidate.isMutable = false) :
    (step accessors supportsSetter candidate).1.setter = accessors.setter := by
  simp [step, h]

theorem read_only_owner_cannot_add_setter (accessors : Accessors) (candidate : Candidate) :
    (step accessors false candidate).1.setter = accessors.setter := by
  simp [step]

theorem mutable_owner_stops_when_both_accessors_are_found (accessors : Accessors)
    (candidate : Candidate) :
    (step accessors true candidate).2 = true ↔
      (step accessors true candidate).1.getter = true ∧
      (step accessors true candidate).1.setter = true := by
  simp [step]

end ParserProofs.InheritedInterfaceAccessors

end

end

section

namespace ParserProofs.OverrideVisibility

inductive Visibility where
  | privateMember
  | internalMember
  | protectedMember
  | publicMember
  deriving DecidableEq

inductive Comparison where
  | equal
  | narrower
  | wider
  | incomparable
  deriving DecidableEq

def compare : Visibility → Visibility → Comparison
  | .privateMember, .privateMember
  | .internalMember, .internalMember
  | .protectedMember, .protectedMember
  | .publicMember, .publicMember => .equal
  | .privateMember, _ | _, .publicMember => .narrower
  | _, .privateMember | .publicMember, _ => .wider
  | .internalMember, .protectedMember | .protectedMember, .internalMember => .incomparable

def atMost (a b : Visibility) : Prop :=
  a = b ∨ a = .privateMember ∨ b = .publicMember

theorem atMost_refl (a : Visibility) : atMost a a :=
  Or.inl rfl

theorem atMost_antisymm (a b : Visibility) (hab : atMost a b) (hba : atMost b a) :
    a = b := by
  cases a <;> cases b <;> simp_all [atMost]

theorem atMost_trans (a b c : Visibility) (hab : atMost a b) (hbc : atMost b c) :
    atMost a c := by
  cases a <;> cases b <;> cases c <;> simp_all [atMost]

theorem compare_eq_iff (a b : Visibility) : compare a b = .equal ↔ a = b := by
  cases a <;> cases b <;> simp [compare]

theorem compare_narrower_iff (a b : Visibility) :
    compare a b = .narrower ↔ atMost a b ∧ a ≠ b := by
  cases a <;> cases b <;> simp [compare, atMost]

theorem compare_wider_iff (a b : Visibility) :
    compare a b = .wider ↔ atMost b a ∧ a ≠ b := by
  cases a <;> cases b <;> simp [compare, atMost]

theorem compare_incomparable_iff (a b : Visibility) :
    compare a b = .incomparable ↔ ¬ atMost a b ∧ ¬ atMost b a := by
  cases a <;> cases b <;> simp [compare, atMost]

end ParserProofs.OverrideVisibility

end
