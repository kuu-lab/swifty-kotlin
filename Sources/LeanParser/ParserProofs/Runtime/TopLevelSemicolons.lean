import ParserProofs.Runtime.SemicolonScanning
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace TypeArguments.FFI

def topLevelSemicolonSpanEnd (input : Input) (index depth : Nat) : Nat → Nat
  | 0 => index
  | fuel + 1 =>
    let kind := (input.get index).kind
    if dropsSemicolonAtTopLevel kind (depth != 0) then index
    else topLevelSemicolonSpanEnd input (index + 1) (braceDepthStep depth kind) fuel

def retainedTopLevelSemicolonIndices (input : Input) (index depth : Nat) : Nat → List Nat
  | 0 => []
  | fuel + 1 =>
    let kind := (input.get index).kind
    if dropsSemicolonAtTopLevel kind (depth != 0) then
      retainedTopLevelSemicolonIndices input (index + 1) 0 fuel
    else index :: retainedTopLevelSemicolonIndices input (index + 1) (braceDepthStep depth kind) fuel

theorem topLevelSemicolonSpanEndStopsAtCurrent
    (drop : dropsSemicolonAtTopLevel (input.get index).kind (depth != 0) = true) :
    topLevelSemicolonSpanEnd input index depth (fuel + 1) = index := by
  simp [topLevelSemicolonSpanEnd, drop]

theorem topLevelSemicolonSpanEndAdvancesOverRetainedToken
    (keep : dropsSemicolonAtTopLevel (input.get index).kind (depth != 0) = false) :
    topLevelSemicolonSpanEnd input index depth (fuel + 1) =
      topLevelSemicolonSpanEnd input (index + 1) (braceDepthStep depth (input.get index).kind) fuel := by
  simp [topLevelSemicolonSpanEnd, keep]

theorem topLevelSemicolonSpanEndAtOrAfterStart :
    index ≤ topLevelSemicolonSpanEnd input index depth fuel := by
  induction fuel generalizing index depth with
  | zero => exact Nat.le_refl _
  | succ fuel ih =>
    rw [topLevelSemicolonSpanEnd]
    split
    · exact Nat.le_refl _
    · exact Nat.le_trans (Nat.le_succ _) ih

theorem topLevelSemicolonSpanEndWithinBudget :
    topLevelSemicolonSpanEnd input index depth fuel ≤ index + fuel := by
  induction fuel generalizing index depth with
  | zero => simp [topLevelSemicolonSpanEnd]
  | succ fuel ih =>
    rw [topLevelSemicolonSpanEnd]
    split
    · omega
    · have bound := ih (index := index + 1) (depth := braceDepthStep depth (input.get index).kind)
      omega

theorem topLevelSemicolonSpanEndAdvancesPastRetainedToken
    (keep : dropsSemicolonAtTopLevel (input.get index).kind (depth != 0) = false) :
    index < topLevelSemicolonSpanEnd input index depth (fuel + 1) := by
  rw [topLevelSemicolonSpanEndAdvancesOverRetainedToken keep]
  exact Nat.lt_of_lt_of_le (Nat.lt_succ_self index) topLevelSemicolonSpanEndAtOrAfterStart

theorem retainedTopLevelSemicolonIndicesInOrder :
    (retainedTopLevelSemicolonIndices input index depth fuel).Sublist (List.range' index fuel) := by
  induction fuel generalizing index depth with
  | zero => exact .slnil
  | succ fuel ih =>
    rw [List.range'_succ, retainedTopLevelSemicolonIndices]
    split
    · exact .cons _ ih
    · exact .cons_cons _ ih

theorem topLevelSemicolonSpanReplaysFilter :
    let stop := topLevelSemicolonSpanEnd input index depth fuel
    retainedTopLevelSemicolonIndices input index depth fuel =
      List.range' index (stop - index) ++
        retainedTopLevelSemicolonIndices input (stop + 1) 0 (fuel - (stop - index + 1)) := by
  induction fuel generalizing index depth with
  | zero => simp [topLevelSemicolonSpanEnd, retainedTopLevelSemicolonIndices]
  | succ fuel ih =>
    simp only [topLevelSemicolonSpanEnd, retainedTopLevelSemicolonIndices]
    split
    · simp
    · let kind := (input.get index).kind
      let stop := topLevelSemicolonSpanEnd input (index + 1) (braceDepthStep depth kind) fuel
      change index :: retainedTopLevelSemicolonIndices input (index + 1) (braceDepthStep depth kind) fuel =
        List.range' index (stop - index) ++
          retainedTopLevelSemicolonIndices input (stop + 1) 0 (fuel + 1 - (stop - index + 1))
      have after : index + 1 ≤ stop := topLevelSemicolonSpanEndAtOrAfterStart
      have span : stop - index = stop - (index + 1) + 1 := by omega
      rw [span, List.range'_succ, List.cons_append]
      have remaining : fuel + 1 - (stop - (index + 1) + 1 + 1) =
          fuel - (stop - (index + 1) + 1) := by omega
      rw [remaining]
      exact congrArg (List.cons index) (ih (index := index + 1) (depth := braceDepthStep depth kind))

/-- End of the span starting at `start` up to the next semicolon at brace
depth zero, encoded as `end + 1`. -/
@[export kswiftk_lean_top_level_semicolon_span]
def topLevelSemicolonSpanFFI (context count start : USize) : IO UInt64 :=
  let input := callbackInput context count
  pure ((topLevelSemicolonSpanEnd input start.toNat 0 (input.count - start.toNat)).toUInt64 + 1)

end TypeArguments.FFI
