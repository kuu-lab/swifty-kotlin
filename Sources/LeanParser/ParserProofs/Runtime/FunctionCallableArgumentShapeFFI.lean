import ParserProofs.FunctionCallableArgumentShape

namespace ParserProofs.Runtime.FunctionCallableArgumentShapeFFI

open ParserProofs.FunctionCallableArgumentShape

@[extern "kswiftk_lean_function_callable_shape_dispatch_matches"]
opaque dispatchMatches (context : USize) : IO Bool

@[extern "kswiftk_lean_function_callable_shape_probe_argument"]
opaque probeArgument (context : USize) (index : UInt64) (receiverIsExplicit : Bool) : IO Bool

private def integerParameter : UInt64 → IntegerParameter
  | 1 => .byte
  | 2 => .short
  | 3 => .long
  | 4 => .ubyte
  | 5 => .ushort
  | 6 => .ulong
  | _ => .other

@[export kswiftk_lean_function_callable_shape_argument_accepts]
def acceptsProbedArgument (tag : UInt8) (first second : UInt64) : Bool :=
  argumentAccepts (match tag with
    | 1 => .typeParameter
    | 2 => .subtype
    | 3 => .signedIntegerLiteral first.toInt64.toInt (integerParameter second)
    | 4 => .compatibleCallableReference
    | 5 => .acceptsUnknownLambdaArity
    | 6 => .lambdaArity first.toNat second.toNat
    | 7 => .unsignedIntegerLiteral first.toNat (integerParameter second)
    | _ => .incompatible)

@[export kswiftk_lean_function_callable_shape_accepts]
def acceptsFromSwift (context : USize) (site : UInt8)
    (hasReceiver nonNull hasTypeArguments hasLabels hasSpread : Bool)
    (parameterCount inferredCount argumentCount : UInt64) : IO UInt64 := do
  let callSite := match site with
    | 0 => some CallSite.boundValue
    | 1 => some CallSite.memberProperty
    | 2 => some CallSite.extensionProperty
    | _ => none
  let some callSite := callSite | return 0
  let accepted ← accepts callSite hasReceiver nonNull hasTypeArguments hasLabels hasSpread
    parameterCount.toNat inferredCount.toNat argumentCount.toNat
    (fun _ => dispatchMatches context)
    (fun index => probeArgument context index.toUInt64)
  return if accepted then 1 else 0

end ParserProofs.Runtime.FunctionCallableArgumentShapeFFI
