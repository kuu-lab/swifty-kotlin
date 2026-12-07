import ParserProofs.CaptureVariance

namespace ParserProofs.AliasParameterVariance

inductive Edge where
  | child (type : UInt32) (variance : CaptureVariance)
  | star

inductive Node where
  | parameter (symbol : UInt32)
  | branches (edges : List Edge)

private def positionBit : CaptureVariance → UInt8
  | .out => 1
  | .input => 2
  | .invariant => 4

def positions [Monad m] (load : UInt32 → m Node) (parameter : UInt32) :
    Nat → CaptureVariance → UInt32 → m UInt8
  | 0, _, _ => pure (positionBit .invariant)
  | fuel + 1, variance, type => do
    match ← load type with
    | .parameter symbol => pure (if symbol == parameter then positionBit variance else 0)
    | .branches edges =>
      edges.foldlM (fun mask edge => do
        match edge with
        | .star => pure mask
        | .child inner direction =>
          let nested ← positions load parameter fuel (composeVariance variance direction) inner
          pure (mask ||| nested)) 0

def declaredVarianceTag : UInt8 → UInt64
  | 0 => 0
  | 1 => 1
  | 2 => 2
  | _ => 3

theorem exhausted_budget (load : UInt32 → Id Node) (parameter root : UInt32)
    (variance : CaptureVariance) :
    positions load parameter 0 variance root = 4 := rfl

theorem star_has_no_occurrence (parameter root : UInt32) (fuel : Nat)
    (variance : CaptureVariance) :
    positions (m := Id) (fun _ => .branches [.star]) parameter (fuel + 1) variance root = 0 := rfl

theorem same_depth_covariant_and_contravariant_are_invariant (parameter : UInt32) :
    declaredVarianceTag (positions (m := Id)
      (fun type => if type == 0 then .branches [.child 1 .out, .child 1 .input]
        else .parameter parameter) parameter 2 .out 0) = 3 := by
  simp [positions, composeVariance, positionBit, declaredVarianceTag, List.foldlM, bind, pure]
  decide

end ParserProofs.AliasParameterVariance
