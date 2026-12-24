import ParserProofs.Runtime.CallableRuntime

namespace ParserProofs.Tests.CallableConflictScalar

open ParserProofs.Runtime.CallableConflictFFI

example (incoming existing context : UInt8) :
    (run ⟨incoming, existing, context⟩).comparison =
      compare incoming existing context := rfl

end ParserProofs.Tests.CallableConflictScalar
