import ParserProofs.ExpectActualFunctionSignature

namespace ExpectActualFunctionSignature.FFI

private def Check.code : ExpectActualFunctionSignature.Check → UInt8
  | .parameterCount => 0
  | .suspend => 1
  | .vararg => 2
  | .reified => 3
  | .classTypeParameterCount => 4
  | .ownerTypeParameters => 5
  | .bindTypeParameter => 6
  | .firstUpperBounds => 7
  | .allUpperBounds => 8
  | .receiver => 9
  | .parameters => 10
  | .returnType => 11

@[extern "kswiftk_lean_query_expect_actual_function_signature"]
private opaque query (context : USize) (stage : UInt8) (index : USize) : IO UInt8

@[export kswiftk_lean_match_expect_actual_function_signature]
def run (context expectCount actualCount : USize) (deferReturnType : UInt8) : IO UInt8 := do
  let result ← matchSignature (fun stage index => do
    return (← query context (Check.code stage) index.toUSize) != 0)
    expectCount.toNat actualCount.toNat (deferReturnType != 0)
  return if result then 1 else 0

end ExpectActualFunctionSignature.FFI
