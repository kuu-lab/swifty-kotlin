import ParserProofs.InterpreterCallee

namespace ParserProofs.Runtime.InterpreterCallee

open ParserProofs.InterpreterCallee

structure ScanInput where
  bytes : ByteArray
  linkNameLength : UInt64
  namePartCount : UInt64
  hasBody : Bool
  hasSignature : Bool
  hasReceiver : Bool
  contextReceiverCount : UInt64
  parameterCount : UInt64
  firstParameterType : UInt64
  stringType : UInt64

structure ScanResult where
  kind : Callee

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let split := input.linkNameLength.toNat
  let linkName := (String.fromUTF8? (input.bytes.extract 0 split)).getD ""
  let symbolName := (String.fromUTF8? (input.bytes.extract split input.bytes.size)).getD ""
  let signature := if !input.hasSignature then none else
    some ⟨input.hasReceiver, input.contextReceiverCount, input.parameterCount,
      input.firstParameterType⟩
  let callee := resolveCallee input.hasBody linkName symbolName input.namePartCount
    signature input.stringType
  ⟨callee⟩

end ParserProofs.Runtime.InterpreterCallee
