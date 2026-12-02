-- KUU-4908: routing of unprotected throws spliced into a caller by inlining.
-- Protected throws (instructions already carrying a thrown-result slot) keep
-- their target; unprotected calls and rethrows outside any finally guard are
-- redirected to the caller's throw dispatch. Instructions inside a finally
-- guard are never rerouted.

namespace ParserProofs

/-- Abstract instruction shape relevant to throw routing. -/
inductive ThrowInstr where
  | other
  | beginGuard
  | endGuard
  | callUnprotected
  | virtualUnprotected
  | rethrow
  deriving DecidableEq, Repr

/-- Per-instruction routing decision. -/
inductive RouteAction where
  | pass
  | routeCall
  | routeRethrow
  deriving DecidableEq, Repr

/-- The routing decision for one instruction at a given guard depth.
    Only unprotected calls and rethrows outside every finally guard are routed;
    everything else passes through unchanged. -/
def routeOne (depth : Int) : ThrowInstr → RouteAction
  | .callUnprotected => if depth == 0 then .routeCall else .pass
  | .virtualUnprotected => if depth == 0 then .routeCall else .pass
  | .rethrow => if depth == 0 then .routeRethrow else .pass
  | _ => .pass

/-- The guard depth after processing one instruction. -/
def depthAfter (depth : Int) : ThrowInstr → Int
  | .beginGuard => depth + (1 : Int)
  | .endGuard => depth - (1 : Int)
  | _ => depth

/-- Scan the instruction list, emitting one routing decision per instruction. -/
def routeScan : List ThrowInstr → Int → List RouteAction
  | [], _ => []
  | i :: rest, depth => routeOne depth i :: routeScan rest (depthAfter depth i)

/-- Instructions inside a finally guard are never rerouted. -/
theorem routeOne_guarded_passes (depth : Int) (h : depth > 0) (i : ThrowInstr) :
    routeOne depth i = .pass ∨ i = .beginGuard ∨ i = .endGuard ∨ i = .other := by
  have hz : ¬(depth == 0) = true := by
    intro hb
    have : depth = 0 := of_decide_eq_true (by simpa [beq_iff_eq] using hb)
    omega
  cases i <;> simp [routeOne, hz]

/-- A rethrow inside a guard passes through unchanged. -/
theorem routeOne_guarded_rethrow (depth : Int) (h : depth > 0) :
    routeOne depth .rethrow = .pass := by
  have hz : ¬(depth == 0) = true := by
    intro hb
    have : depth = 0 := of_decide_eq_true (by simpa [beq_iff_eq] using hb)
    omega
  simp [routeOne, hz]

/-- Unprotected calls at guard depth zero are always routed. -/
theorem routeOne_top_call_routed :
    routeOne 0 .callUnprotected = .routeCall := rfl

theorem routeOne_top_virtual_routed :
    routeOne 0 .virtualUnprotected = .routeCall := rfl

/-- The scan emits exactly one decision per input instruction. -/
theorem routeScan_length (instrs : List ThrowInstr) (depth : Int) :
    (routeScan instrs depth).length = instrs.length := by
  induction instrs generalizing depth with
  | nil => rfl
  | cons i rest ih => simp [routeScan, ih]

end ParserProofs
