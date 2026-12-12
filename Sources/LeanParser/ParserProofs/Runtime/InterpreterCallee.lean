import ParserProofs.InterpreterCallee

namespace ParserProofs.Runtime.InterpreterCallee

open ParserProofs.InterpreterCallee

structure ScanInput where
  bytes : ByteArray
  linkNameLength : UInt64
  namePartCount : UInt64
  hasBody : UInt64
  hasSignature : UInt64
  hasReceiver : UInt64
  contextReceiverCount : UInt64
  parameterCount : UInt64
  firstParameterType : UInt64
  stringType : UInt64

structure ScanResult where
  kind : UInt64

private def encode : Callee → UInt64
  | .unsupported => 0
  | .user => 1
  | .builtin => 2
  | .stdlibInit => 3
  | .print => 4
  | .printString => 5
  | .println => 6
  | .printlnString => 7

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let split := input.linkNameLength.toNat
  let linkName := (String.fromUTF8? (input.bytes.extract 0 split)).getD ""
  let symbolName := (String.fromUTF8? (input.bytes.extract split input.bytes.size)).getD ""
  let signature := if input.hasSignature == 0 then none else
    some ⟨input.hasReceiver != 0, input.contextReceiverCount, input.parameterCount,
      input.firstParameterType⟩
  let callee := resolveCallee (input.hasBody != 0) linkName symbolName input.namePartCount
    signature input.stringType
  ⟨encode callee⟩

end ParserProofs.Runtime.InterpreterCallee
