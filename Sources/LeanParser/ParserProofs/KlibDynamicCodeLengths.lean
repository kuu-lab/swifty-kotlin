/-
  DEFLATE dynamic code-length repeat expansion.

  The production bit reader supplies one already-decoded code-length token and
  the token's extra bits. This module specifies how that token extends the
  code-length vector: symbol 16 repeats only the immediately preceding length,
  while symbols 17 and 18 append only zeros.
-/

set_option warningAsError true

namespace ParserProofs.KlibDynamicCodeLengths

inductive DclError where
  | repeatWithNoPreviousLength
  | repeatOverflow
  | zeroOverflow
  | invalidSymbol (symbol : Nat)
  deriving DecidableEq, Repr

inductive DclExpansion where
  | success (appended : List Nat)
  | error (error : DclError)
  deriving DecidableEq, Repr

/-- Expand one decoded token. `position` is the number of lengths already
    produced and `previous` is the length at `position - 1` when one exists. -/
def dclExpand (target position previous symbol extra : Nat) : DclExpansion :=
  if symbol ≤ 15 then
    .success [symbol]
  else if symbol = 16 then
    if position = 0 then
      .error .repeatWithNoPreviousLength
    else if position + (extra + 3) ≤ target then
      .success (List.replicate (extra + 3) previous)
    else
      .error .repeatOverflow
  else if symbol = 17 then
    if position + (extra + 3) ≤ target then
      .success (List.replicate (extra + 3) 0)
    else
      .error .zeroOverflow
  else if symbol = 18 then
    if position + (extra + 11) ≤ target then
      .success (List.replicate (extra + 11) 0)
    else
      .error .zeroOverflow
  else
    .error (.invalidSymbol symbol)

theorem dclExpand16_at_start_rejected (target previous extra : Nat) :
    dclExpand target 0 previous 16 extra = .error .repeatWithNoPreviousLength := by
  unfold dclExpand
  have notLiteral : ¬ 16 ≤ 15 := by omega
  simp [notLiteral]

theorem dclExpand16_success_exact_output
    {target position previous extra : Nat} {appended : List Nat}
    (expanded : dclExpand target position previous 16 extra = .success appended) :
    appended = List.replicate (extra + 3) previous := by
  by_cases atStart : position = 0
  · simp [dclExpand, atStart] at expanded
  · by_cases fits : position + (extra + 3) ≤ target
    · simp [dclExpand, atStart, fits] at expanded
      exact expanded.symm
    · simp [dclExpand, atStart, fits] at expanded

theorem dclExpand17_success_exact_output {target position previous extra : Nat} {appended : List Nat}
    (expanded : dclExpand target position previous 17 extra = .success appended) :
    appended = List.replicate (extra + 3) 0 := by
  by_cases fits : position + (extra + 3) ≤ target
  · simp [dclExpand, fits] at expanded
    exact expanded.symm
  · simp [dclExpand, fits] at expanded

theorem dclExpand18_success_exact_output {target position previous extra : Nat} {appended : List Nat}
    (expanded : dclExpand target position previous 18 extra = .success appended) :
    appended = List.replicate (extra + 11) 0 := by
  by_cases fits : position + (extra + 11) ≤ target
  · simp [dclExpand, fits] at expanded
    exact expanded.symm
  · simp [dclExpand, fits] at expanded

/-- A successful token expansion never carries the intermediate output position
    beyond the declared literal+distance length count. Literal tokens rely on
    the production loop invariant that another token is requested only while
    `position < target`; repeat tokens carry the check in their own result. -/
theorem dclExpand_success_within_target
    {target position previous symbol extra : Nat} {appended : List Nat}
    (positionWithin : position < target)
    (expanded : dclExpand target position previous symbol extra = .success appended) :
    position + appended.length ≤ target := by
  by_cases literal : symbol ≤ 15
  · simp [dclExpand, literal] at expanded
    rw [← expanded]
    simp
    omega
  · by_cases is16 : symbol = 16
    · subst symbol
      by_cases atStart : position = 0
      · simp [dclExpand, atStart] at expanded
      · by_cases fits : position + (extra + 3) ≤ target
        · simp [dclExpand, atStart, fits] at expanded
          rw [← expanded]
          simp
          exact fits
        · simp [dclExpand, atStart, fits] at expanded
    · by_cases is17 : symbol = 17
      · subst symbol
        by_cases fits : position + (extra + 3) ≤ target
        · simp [dclExpand, fits] at expanded
          rw [← expanded]
          simp
          exact fits
        · simp [dclExpand, fits] at expanded
      · by_cases is18 : symbol = 18
        · subst symbol
          by_cases fits : position + (extra + 11) ≤ target
          · simp [dclExpand, fits] at expanded
            rw [← expanded]
            simp
            exact fits
          · simp [dclExpand, fits] at expanded
        · simp [dclExpand, literal, is16, is17, is18] at expanded

/-- Applying a token to a forward-order length vector is exactly expansion of
    that token followed by concatenation. -/
def dclApplyToken (target : Nat) (lengths : List Nat) (symbol extra : Nat) :
    Except DclError (List Nat) :=
  match dclExpand target lengths.length (lengths.getLast?.getD 0) symbol extra with
  | .success appended => .ok (lengths ++ appended)
  | .error error => .error error

theorem dclApplyToken_success_within_target
    {target : Nat} {lengths next : List Nat} {symbol extra : Nat}
    (positionWithin : lengths.length < target)
    (applied : dclApplyToken target lengths symbol extra = .ok next) :
    next.length ≤ target := by
  unfold dclApplyToken at applied
  cases expansion : dclExpand target lengths.length (lengths.getLast?.getD 0) symbol extra with
  | success appended =>
    rw [expansion] at applied
    cases applied
    have within := dclExpand_success_within_target positionWithin expansion
    simp [List.length_append]
    omega
  | error error =>
    rw [expansion] at applied
    cases applied

/-- Batch specification used by proofs: processing stops as soon as the target
    length is reached, reports incomplete input when tokens run out early, and
    propagates the first token error. -/
inductive DclRunResult where
  | complete (lengths : List Nat)
  | incomplete (lengths : List Nat)
  | error (error : DclError)
  deriving DecidableEq, Repr

def dclRunTokens (target : Nat) (tokens : List (Nat × Nat)) (lengths : List Nat) : DclRunResult :=
  match tokens with
  | [] =>
    if lengths.length = target then
      .complete lengths
    else
      .incomplete lengths
  | (symbol, extra) :: rest =>
    if lengths.length = target then
      .complete lengths
    else
      match dclApplyToken target lengths symbol extra with
      | .ok next => dclRunTokens target rest next
      | .error error => .error error

theorem dclRunTokens_complete_length
    {target : Nat} {tokens : List (Nat × Nat)} {lengths final : List Nat}
    (within : lengths.length ≤ target)
    (ran : dclRunTokens target tokens lengths = .complete final) :
    final.length = target := by
  induction tokens generalizing lengths with
  | nil =>
    rw [dclRunTokens] at ran
    by_cases atTarget : lengths.length = target
    · simp [atTarget] at ran
      rw [← ran]
      exact atTarget
    · simp [atTarget] at ran
  | cons token rest ih =>
    rw [dclRunTokens] at ran
    by_cases atTarget : lengths.length = target
    · simp [atTarget] at ran
      rw [← ran]
      exact atTarget
    · simp [atTarget] at ran
      obtain ⟨symbol, extra⟩ := token
      cases expansion : dclApplyToken target lengths symbol extra with
      | ok next =>
        rw [expansion] at ran
        have ltTarget : lengths.length < target := by omega
        have nextWithin := dclApplyToken_success_within_target ltTarget expansion
        exact ih nextWithin ran
      | error error =>
        rw [expansion] at ran
        cases ran

/-- The zero-repeat examples pin down the RFC 1951 repeat widths. -/
theorem dcl_zero_repeat_widths :
    dclExpand 140 0 0 17 0 = .success (List.replicate 3 0) ∧
    dclExpand 140 0 0 17 7 = .success (List.replicate 10 0) ∧
    dclExpand 140 0 0 18 0 = .success (List.replicate 11 0) ∧
    dclExpand 140 0 0 18 127 = .success (List.replicate 138 0) := by
  native_decide

/-- Boundary-sized expansions succeed and a one-element-larger expansion is
    rejected before exceeding the output table. -/
theorem dcl_repeat_boundary_examples :
    dclExpand 5 2 4 16 0 = .success [4, 4, 4] ∧
    dclExpand 5 2 4 16 1 = .error .repeatOverflow ∧
    dclExpand 5 2 4 17 0 = .success [0, 0, 0] ∧
    dclExpand 5 2 4 17 1 = .error .zeroOverflow := by
  native_decide

end ParserProofs.KlibDynamicCodeLengths
