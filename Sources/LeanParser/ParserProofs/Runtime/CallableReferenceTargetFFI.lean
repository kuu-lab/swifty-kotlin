import ParserProofs.CallableReferenceTarget

namespace ParserProofs.Runtime.CallableReferenceTargetFFI

open ParserProofs.CallableReferenceTarget

@[extern "kswiftk_lean_callable_reference_read_candidate"]
private opaque readCandidate (context index : USize) : UInt32

@[extern "kswiftk_lean_callable_reference_expected_context"]
private opaque expectedContextCode (context : USize) : IO UInt8

@[extern "kswiftk_lean_callable_reference_probe_binding"]
private opaque bindingCode (context : USize) (probe : UInt8) (candidate : UInt32) : IO UInt8

@[extern "kswiftk_lean_callable_reference_allows_unmatched"]
private opaque allowsUnmatched (context : USize) (candidate : UInt32) : IO Bool

private def expectedContext (context : USize) : IO ExpectedContext := do
  return match ← expectedContextCode context with
  | 0 => .unconstrained
  | 1 => .returnOnly
  | 2 => .function false
  | 3 => .function true
  | _ => .invalid

private def bindingFor (context : USize) (probe : Probe) (candidate : Nat) : IO (Option Binding) := do
  let probeCode : UInt8 := match probe with
    | .returnOnly => 0
    | .exactFunction => 1
    | .relaxedReturn => 2
  return match ← bindingCode context probeCode (UInt32.ofNat candidate) with
  | 1 => some ⟨false, false⟩
  | 2 => some ⟨false, true⟩
  | 3 => some ⟨true, false⟩
  | 4 => some ⟨true, true⟩
  | _ => none

@[export kswiftk_lean_callable_reference_target_compute]
def compute (context count : USize) : IO UInt64 := do
  let candidates := (List.range count.toNat).map fun index =>
    (readCandidate context (USize.ofNat index)).toNat
  let selected ← choose candidates (expectedContext context) (bindingFor context)
    (fun candidate => allowsUnmatched context (UInt32.ofNat candidate))
  return UInt64.ofNat (selected.map (· + 1) |>.getD 0)

end ParserProofs.Runtime.CallableReferenceTargetFFI
