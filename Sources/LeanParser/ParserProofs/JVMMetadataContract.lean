namespace ParserProofs.JVMMetadataContract

inductive Effect where
  | normalReturn (parameterReference : Nat)
  | callsInPlace (parameterReference invocation : Nat)
  deriving DecidableEq, Repr

def invocation : Nat → Option Nat
  | 1 => some 0
  | 2 => some 1
  | 3 => some 2
  | _ => none

def normalReturn (parameterCount condition : Nat) : Option Effect :=
  if condition < parameterCount then some (.normalReturn (condition + 1)) else none

def plan (parameterCount condition : Nat) (calls : List (Nat × Nat)) : List Effect :=
  (normalReturn parameterCount condition).toList ++
    (calls.mergeSort (fun a b => a.1 ≤ b.1)).filterMap fun (parameter, kind) =>
      (invocation kind).map fun invocationKind => .callsInPlace (parameter + 1) invocationKind

theorem normalReturn_outOfRange (parameterCount condition : Nat)
    (h : parameterCount ≤ condition) : normalReturn parameterCount condition = none := by
  simp [normalReturn, Nat.not_lt.mpr h]

theorem noEffects : plan 1 1 [(0, 0)] = [] := by native_decide

theorem effectsInMetadataOrder :
    plan 5 2 [(4, 3), (1, 2), (0, 0), (3, 1)] =
      [.normalReturn 3, .callsInPlace 2 1, .callsInPlace 4 0, .callsInPlace 5 2] := by native_decide

end ParserProofs.JVMMetadataContract
