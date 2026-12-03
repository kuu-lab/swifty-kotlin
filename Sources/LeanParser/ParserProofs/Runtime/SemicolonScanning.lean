import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace TypeArguments.FFI

def dropsSemicolonAtTopLevel (kind : Kind) (nested : Bool) : Bool :=
  kind == .semicolon && !nested

theorem dropsSemicolonAtTopLevelIff :
    dropsSemicolonAtTopLevel kind nested = true ↔ kind = .semicolon ∧ nested = false := by
  simp [dropsSemicolonAtTopLevel]

theorem keepsSemicolonWhenNested (nested : Bool) (isNested : nested = true) :
    dropsSemicolonAtTopLevel .semicolon nested = false := by
  simp [dropsSemicolonAtTopLevel, isNested]

def braceDepthStep (depth : Nat) : Kind → Nat
  | .openBrace => depth + 1
  | .closeBrace => depth - 1
  | _ => depth

theorem braceDepthStepOpens (depth : Nat) :
    braceDepthStep depth .openBrace = depth + 1 := by
  rfl

theorem braceDepthStepClosesAtZero :
    braceDepthStep 0 .closeBrace = 0 := by
  simp [braceDepthStep]

end TypeArguments.FFI
