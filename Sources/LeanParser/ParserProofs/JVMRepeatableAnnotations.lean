import Std.Data.HashMap

namespace ParserProofs.JVMRepeatableAnnotations

private structure Groups where
  order : Array UInt64 := #[]
  members : Std.HashMap UInt64 (List Nat) := {}

private def Groups.add (groups : Groups) (descriptor : UInt64) (index : Nat) : Groups :=
  match groups.members[descriptor]? with
  | none => ⟨groups.order.push descriptor, groups.members.insert descriptor [index]⟩
  | some indices => { groups with members := groups.members.insert descriptor (index :: indices) }

def groupIndices (descriptors : Array UInt64) : Array (List Nat) := Id.run do
  let mut groups : Groups := {}
  for index in [:descriptors.size] do
    groups := groups.add descriptors[index]! index
  return groups.order.map fun descriptor => (groups.members.getD descriptor []).reverse

inductive ContainerDecision where
  | missingContainer
  | explicitContainerConflict
  | useContainer
  deriving Repr, DecidableEq

def decideContainer (hasContainer hasExplicitContainer : Bool) : ContainerDecision :=
  if !hasContainer then .missingContainer
  else if hasExplicitContainer then .explicitContainerConflict
  else .useContainer

theorem missingContainerTakesPriority (hasExplicitContainer : Bool) :
    decideContainer false hasExplicitContainer = .missingContainer := rfl

theorem explicitContainerConflicts :
    decideContainer true true = .explicitContainerConflict := rfl

theorem resolvedContainerCanBeUsed :
    decideContainer true false = .useContainer := rfl

end ParserProofs.JVMRepeatableAnnotations
