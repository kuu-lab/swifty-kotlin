import ParserProofs.FunctionValueSAM

namespace ParserProofs.Runtime.FunctionValueSAMFFI

open ParserProofs.FunctionValueSAM

@[extern "kswiftk_lean_function_value_sam_query"]
private opaque query (context : USize) (operation : UInt8) (first second : UInt64) : IO UInt64

@[extern "kswiftk_lean_function_value_sam_write_binding"]
private opaque writeBinding (context : USize) (function interface : UInt64) : IO Unit

private def ask (context : USize) : Ask UInt64 IO := fun request =>
  let read := query context
  let flag := fun operation first second => (· != 0) <$> read operation first second
  let type := fun operation first => (fun word => if word == 0 then none else some word) <$>
    read operation first 0
  match request with
  | .samFunction interface => type 0 interface
  | .withParameterNullability function parameter => read 1 function parameter
  | .expressionType => type 2 0
  | .isFunction source => flag 3 source 0
  | .hasWitness source target => flag 4 source target
  | .namedCallCandidateCount => UInt64.toNat <$> read 5 0 0
  | .candidateReturnsFunction index => flag 6 (UInt64.ofNat index) 0
  | .wasSamConverted => flag 7 0 0
  | .isClass source => flag 8 source 0
  | .isLambda => flag 9 0 0
  | .underlyingFunction => type 10 0
  | .mappedParameter => type 11 0
  | .isClassWhenNonNullable source => flag 12 source 0
  | .isSubtype source target => flag 13 source target

@[export kswiftk_lean_function_value_sam_plan]
def plan (context : USize) (operation : UInt8) (input : UInt64) : IO UInt64 := do
  match operation with
  | 0 => expectedType (ask context) input
  | 1 =>
    let some binding ← resolvedBinding (ask context) (input != 0) | return 0
    writeBinding context binding.function binding.interface
    return if binding.rebindExpression then 2 else 1
  | _ => throw (IO.userError "Invalid function-value SAM operation")

end ParserProofs.Runtime.FunctionValueSAMFFI
