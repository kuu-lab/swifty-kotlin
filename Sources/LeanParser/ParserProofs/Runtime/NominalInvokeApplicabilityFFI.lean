import ParserProofs.NominalInvokeApplicability

namespace ParserProofs.Runtime.NominalInvokeApplicabilityFFI

open ParserProofs.NominalInvokeApplicability

def tierCode : Tier → UInt8
  | .member => 0
  | .dispatchExtension => 1
  | .scopedExtension => 2

@[extern "kswiftk_lean_nominal_invoke_read_tier"]
opaque readTier (context : USize) (tier : UInt8) : IO UInt8

@[export kswiftk_lean_nominal_invoke_select_tier]
def selectTier (context : USize) : IO UInt64 := do
  let selected ← select fun tier => do
    match (← readTier context (tierCode tier)).toNat with
    | 0 => pure .empty
    | 1 => pure .inapplicable
    | 2 => pure .applicable
    | _ => throw (IO.userError "Invalid nominal invoke tier status")
  return selected.map (fun tier => UInt64.ofNat (tierCode tier).toNat) |>.getD 3

@[export kswiftk_lean_nominal_invoke_lambda_matches_arity]
def matchLambda (arity expected : UInt64) (hasExpected acceptsUnknown : UInt8) : UInt8 :=
  let expectedArity := if hasExpected == 0 then none else some expected.toNat
  if lambdaMatchesArity arity.toNat expectedArity (acceptsUnknown != 0) then 1 else 0

end ParserProofs.Runtime.NominalInvokeApplicabilityFFI
