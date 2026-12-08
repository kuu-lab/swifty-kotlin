import ParserProofs.NestedCallTypeContainment

namespace ParserProofs.Tests.NestedCallTypeContainment

open ParserProofs.NestedCallTypeContainment

private abbrev Reads := Array (Nat × Option Nat)

private def recordNode (shape : Nat → Node) (type : Nat) : StateM Reads Node := do
  modify (·.push (type, none))
  return shape type

private def recordChild (edge : Nat → Nat → Option Nat) (type index : Nat) :
    StateM Reads (Option Nat) := do
  modify (·.push (type, some index))
  return edge type index

private def wideShape (type : Nat) : Node :=
  if type == 0 then ⟨.other, 10000⟩ else ⟨.nothing, 0⟩

private def wideEdge (_type index : Nat) : Option Nat :=
  if index == 0 then none else some 1

example :
    Id.run ((contains (recordNode wideShape) (recordChild wideEdge) .nothing (budget 0) 0).run #[]) ==
      (true, #[(0, none), (0, some 0), (0, some 1), (1, none)]) := by native_decide

example :
    Id.run ((contains (recordNode wideShape) (recordChild wideEdge) .nothing (budget 7) 0).run #[]) ==
      (false, #[(0, none)]) := by decide

example :
    Id.run ((contains (recordNode wideShape) (recordChild wideEdge) .nothing (budget 8) 0).run #[]) ==
      (false, #[]) := by decide

end ParserProofs.Tests.NestedCallTypeContainment
