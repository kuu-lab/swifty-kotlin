import Std

namespace ParserProofs.JVMFinalizerPlan

private def exitsFrame (loopDepths : Array Nat) (leavingLoop leavingInline : Option Nat)
    (index : Nat) : Bool :=
  (leavingLoop.all fun depth => decide (depth ≤ loopDepths[index]!)) &&
    (leavingInline.all fun depth => decide (depth ≤ index))

def exitedFinalizerIndices (loopDepths : Array Nat) (leavingLoop leavingInline : Option Nat) :
    List Nat :=
  (List.range loopDepths.size).reverse.takeWhile (exitsFrame loopDepths leavingLoop leavingInline)

theorem exitedFinalizerIndices_prefix (loopDepths : Array Nat) (leavingLoop leavingInline : Option Nat) :
    exitedFinalizerIndices loopDepths leavingLoop leavingInline <+: (List.range loopDepths.size).reverse :=
  List.takeWhile_prefix _

def liveFinalizerRegions (regionDepth : Nat) (activeStarts : Array Bool) : List Nat :=
  (List.range activeStarts.size).filter fun index => decide (regionDepth ≤ index) && activeStarts[index]!

theorem mem_liveFinalizerRegions_iff {regionDepth index : Nat} {activeStarts : Array Bool} :
    index ∈ liveFinalizerRegions regionDepth activeStarts ↔
      index < activeStarts.size ∧ regionDepth ≤ index ∧ activeStarts[index]! = true := by
  simp [liveFinalizerRegions]

end ParserProofs.JVMFinalizerPlan
