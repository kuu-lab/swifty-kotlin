import ParserProofs.JsExportDeclarationPlan

namespace ParserProofs.Runtime.JsExportFunctionChecks

open ParserProofs.JsExportDeclarationPlan

structure Input where
  isSuspend : UInt8

structure Result where
  first : UInt8
  second : UInt8
  third : UInt8

private def encodeCheck : Option FunctionCheck → UInt8
  | none => 0
  | some .suspendDiagnostic => 1
  | some .parameters => 2
  | some .returnType => 3

-- @describe scalar
def run (input : Input) : Result :=
  let checks := functionChecks (input.isSuspend != 0)
  ⟨encodeCheck checks[0]?, encodeCheck checks[1]?, encodeCheck checks[2]?⟩

end ParserProofs.Runtime.JsExportFunctionChecks
