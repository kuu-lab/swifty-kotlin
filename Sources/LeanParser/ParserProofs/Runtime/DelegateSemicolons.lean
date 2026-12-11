import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace TypeArguments.FFI

def dropsDelegateSemicolon (kind : Kind) (depth : GroupDepth) : Bool :=
  kind == .semicolon && !depth.isNested

theorem dropsDelegateSemicolonIff :
    dropsDelegateSemicolon kind depth = true ↔ kind = .semicolon ∧ depth.isNested = false := by
  simp [dropsDelegateSemicolon]

theorem keepsDelegateSemicolonInGroup (depth : GroupDepth) (nested : depth.isNested = true) :
    dropsDelegateSemicolon .semicolon depth = false := by
  simp [dropsDelegateSemicolon, nested]

def delegateExpressionSpanEnd (input : Input) (index : Nat) (depth : GroupDepth) : Nat → Nat
  | 0 => index
  | fuel + 1 =>
    let kind := (input.get index).kind
    if dropsDelegateSemicolon kind depth then index
    else delegateExpressionSpanEnd input (index + 1) (depth.step kind) fuel

def retainedDelegateIndices (input : Input) (index : Nat) (depth : GroupDepth) : Nat → List Nat
  | 0 => []
  | fuel + 1 =>
    let kind := (input.get index).kind
    if dropsDelegateSemicolon kind depth then retainedDelegateIndices input (index + 1) {} fuel
    else index :: retainedDelegateIndices input (index + 1) (depth.step kind) fuel

theorem retainedDelegateIndicesInOrder :
    (retainedDelegateIndices input index depth fuel).Sublist (List.range' index fuel) := by
  induction fuel generalizing index depth with
  | zero => exact .slnil
  | succ fuel ih =>
    rw [List.range'_succ, retainedDelegateIndices]
    split
    · exact .cons _ ih
    · exact .cons_cons _ ih

theorem delegateSpanEndAtOrAfterStart : index ≤ delegateExpressionSpanEnd input index depth fuel := by
  induction fuel generalizing index depth with
  | zero => exact Nat.le_refl _
  | succ fuel ih =>
    rw [delegateExpressionSpanEnd]
    split
    · exact Nat.le_refl _
    · exact Nat.le_trans (Nat.le_succ _) ih

theorem delegateExpressionSpanReplaysFilter :
    let stop := delegateExpressionSpanEnd input index depth fuel
    retainedDelegateIndices input index depth fuel =
      List.range' index (stop - index) ++
        retainedDelegateIndices input (stop + 1) {} (fuel - (stop - index + 1)) := by
  induction fuel generalizing index depth with
  | zero => simp [delegateExpressionSpanEnd, retainedDelegateIndices]
  | succ fuel ih =>
    simp only [delegateExpressionSpanEnd, retainedDelegateIndices]
    split
    · simp
    · let kind := (input.get index).kind
      let stop := delegateExpressionSpanEnd input (index + 1) (depth.step kind) fuel
      change index :: retainedDelegateIndices input (index + 1) (depth.step kind) fuel =
        List.range' index (stop - index) ++
          retainedDelegateIndices input (stop + 1) {} (fuel + 1 - (stop - index + 1))
      have after : index + 1 ≤ stop := delegateSpanEndAtOrAfterStart
      have span : stop - index = stop - (index + 1) + 1 := by omega
      rw [span, List.range'_succ, List.cons_append]
      have remaining : fuel + 1 - (stop - (index + 1) + 1 + 1) =
          fuel - (stop - (index + 1) + 1) := by omega
      rw [remaining]
      exact congrArg (List.cons index) (ih (index := index + 1) (depth := depth.step kind))

/-- Scans one delegate-expression span starting at `start` and returns `endIndex + 1`.
    Zero is reserved for invalid inputs so the Swift side can fall back. -/
@[export kswiftk_lean_delegate_semicolon_span]
def delegateSemicolonSpanFFI (context count start : USize) : IO UInt64 := do
  if start > count then return 0
  let input := callbackInput context count
  let endIndex := delegateExpressionSpanEnd input start.toNat {} (count.toNat - start.toNat)
  return endIndex.toUInt64 + 1

end TypeArguments.FFI
