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
  lowering : UInt8
  argumentEvaluationCount : UInt8

private def loweringTag : ParserProofs.JVMResultCompanionCall.Lowering → UInt8
  | .passThrough => 0
  | .successCarrier => 1
  | .successBoxed => 2
  | .failureCarrier => 3
  | .failureBoxed => 4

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
  ⟨loweringTag decision.lowering, decision.argumentEvaluationCount⟩

end ParserProofs.Runtime.JVMResultCompanionCall
