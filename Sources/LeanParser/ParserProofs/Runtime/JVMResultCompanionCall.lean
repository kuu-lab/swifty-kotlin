/- Record-shaped JVM Result companion lowering decision for the word binding. -/
import ParserProofs.JVMResultCompanionCall

namespace ParserProofs.Runtime.JVMResultCompanionCall

structure CallInput where
  names : ByteArray
  isResolved : Bool
  isUserDeclaration : Bool
  argumentCount : Nat
  stdlibOnly : Bool

structure CallResult where
  lowering : ParserProofs.JVMResultCompanionCall.Lowering
  argumentEvaluationCount : UInt8

private def splitNames : List UInt8 → List UInt8 × List UInt8
  | [] => ([], [])
  | 0 :: rest => ([], rest)
  | byte :: rest =>
    let (owner, callee) := splitNames rest
    (byte :: owner, callee)

-- @describe word
def run (input : CallInput) : CallResult :=
  let (ownerName, calleeName) := splitNames input.names.toList
  let decision := ParserProofs.JVMResultCompanionCall.decide {
    ownerName := ownerName
    calleeName := calleeName
    isResolved := input.isResolved
    isUserDeclaration := input.isUserDeclaration
    argumentCount := input.argumentCount
    stdlibOnly := input.stdlibOnly
  }
  ⟨decision.lowering, decision.argumentEvaluationCount⟩

end ParserProofs.Runtime.JVMResultCompanionCall
