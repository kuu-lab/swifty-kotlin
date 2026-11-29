import ParserProofs.Runtime.SemicolonScanning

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
    | .openBrace => braceBodyBoundary input stopAtEOF (index + 1) (braceDepthStep depth .openBrace) fuel
    | .closeBrace =>
      if depth == 1 then .closed index
      else braceBodyBoundary input stopAtEOF (index + 1) (braceDepthStep depth .closeBrace) fuel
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
  simp [braceBodyBoundary, opening, braceDepthStep]

theorem braceBodyPassesInnerClose
    (closing : (input.get index).kind = .closeBrace) (nested : 1 < depth) :
    braceBodyBoundary input mode index depth (fuel + 1) =
      braceBodyBoundary input mode (index + 1) (depth - 1) fuel := by
  simp [braceBodyBoundary, closing, Nat.ne_of_gt nested, braceDepthStep]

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

end TypeArguments.FFI
