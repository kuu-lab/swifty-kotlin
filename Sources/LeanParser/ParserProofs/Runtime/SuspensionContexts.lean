import ParserProofs.SuspensionContexts

namespace ParserProofs.Runtime.SuspensionContexts

structure ScanInput where
  values : Array UInt64
  functionIsSuspend : Bool

structure ScanResult where
  valid : Bool
  allowed : Bool

private def decodeLambda (word : UInt64) : Option ParserProofs.SuspensionContexts.LambdaFacts :=
  if word <= 3 then
    some {
      suppliesSuspension := word &&& 1 != 0
      inheritsInline := word &&& 2 != 0
    }
  else
    none

private def decodeLambdas : List UInt64 → Option (List ParserProofs.SuspensionContexts.LambdaFacts)
  | [] => some []
  | word :: rest =>
    match decodeLambda word, decodeLambdas rest with
    | some lambda, some tail => some (lambda :: tail)
    | _, _ => none

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match decodeLambdas input.values.toList with
  | some lambdas =>
    {
      valid := true
      allowed := ParserProofs.SuspensionContexts.allowsSuspension input.functionIsSuspend lambdas
    }
  | none => { valid := false, allowed := false }

end ParserProofs.Runtime.SuspensionContexts
