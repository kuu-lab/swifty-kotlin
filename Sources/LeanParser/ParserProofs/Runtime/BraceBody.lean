import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace TypeArguments.FFI

inductive BraceBodyBoundary where
  | closed (index : Nat)
  | exhausted (index : Nat)
  deriving DecidableEq

def braceBodyBoundary (input : Input) (stopAtEOF : Bool) (index depth : Nat) : Nat → BraceBodyBoundary
  | 0 => .exhausted index
  | fuel + 1 =>
    match (input.get index).kind with
    | .eof =>
      if stopAtEOF then .exhausted index else braceBodyBoundary input stopAtEOF (index + 1) depth fuel
    | .openBrace => braceBodyBoundary input stopAtEOF (index + 1) (depth + 1) fuel
    | .closeBrace =>
      if depth == 1 then .closed index
      else braceBodyBoundary input stopAtEOF (index + 1) (depth - 1) fuel
    | _ => braceBodyBoundary input stopAtEOF (index + 1) depth fuel

structure BraceBodyPlan where
  bodyEnd : Nat
  cursor : Nat
  balanced : Bool
  deriving DecidableEq

def planBraceBody (input : Input) (opening : Nat) (rewindIfUnclosed : Bool) : BraceBodyPlan :=
  let start := opening + 1
  match braceBodyBoundary input rewindIfUnclosed start 1 (input.count - start) with
  | .closed close => ⟨close, close + 1, true⟩
  | .exhausted stop => ⟨stop, if rewindIfUnclosed then opening else stop, false⟩

theorem braceBodyOpensNestedBrace (opening : (input.get index).kind = .openBrace) :
    braceBodyBoundary input mode index depth (fuel + 1) =
      braceBodyBoundary input mode (index + 1) (depth + 1) fuel := by
  simp [braceBodyBoundary, opening]

theorem braceBodyPassesInnerClose
    (closing : (input.get index).kind = .closeBrace) (nested : 1 < depth) :
    braceBodyBoundary input mode index depth (fuel + 1) =
      braceBodyBoundary input mode (index + 1) (depth - 1) fuel := by
  simp [braceBodyBoundary, closing, Nat.ne_of_gt nested]

theorem braceBodyStopsAtOuterClose (closing : (input.get index).kind = .closeBrace) :
    braceBodyBoundary input mode index 1 (fuel + 1) = .closed index := by
  simp [braceBodyBoundary, closing]

theorem lambdaBraceBodyLeavesEOF (eof : (input.get index).kind = .eof) :
    braceBodyBoundary input true index depth (fuel + 1) = .exhausted index := by
  simp [braceBodyBoundary, eof]

theorem lambdaBraceBodyRewindsWhenUnclosed
    (unclosed : braceBodyBoundary input true (opening + 1) 1 (input.count - (opening + 1)) =
      .exhausted stop) :
    planBraceBody input opening true = ⟨stop, opening, false⟩ := by
  simp [planBraceBody, unclosed]

theorem braceBodyPlanConsumesThroughClose
    (closed : braceBodyBoundary input mode (opening + 1) 1 (input.count - (opening + 1)) =
      .closed close) :
    planBraceBody input opening mode = ⟨close, close + 1, true⟩ := by
  simp [planBraceBody, closed]

/-- Scan a brace body starting at the opening brace `start`. Result + 1 encodes
`bodyEnd * 4 + action` where action 1 = balanced close, 2 = rewound to the
opening because the body never closed, 0 = exhausted without rewind. -/
@[export kswiftk_lean_brace_body]
def braceBodyFFI (context count start rewind : USize) : IO UInt64 :=
  let input := callbackInput context count
  let plan := planBraceBody input start.toNat (rewind != 0)
  pure ((plan.bodyEnd * 4 +
    (if plan.balanced then 1 else if plan.cursor == start.toNat then 2 else 0)).toUInt64 + 1)

end TypeArguments.FFI
