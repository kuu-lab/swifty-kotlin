import ParserProofs.Runtime.StatementBoundaries
import ParserProofs.Runtime.FrontendControlFlowRuntime

namespace ParserProofs.Tests.ParserBoundaryScalars

open ParserProofs.Runtime

example (kind : UInt8) :
    (ParserBeforeNewline.run ⟨kind⟩).continues =
      TypeArguments.FFI.continuesBeforeNewlineFrom kind := rfl

example (kind : UInt8) :
    (ParserSplitOnNewline.run ⟨kind⟩).splits =
      TypeArguments.FFI.shouldSplitOnNewlineFrom kind := rfl

example (kind inBlock newline : UInt8) :
    (ParserStatementStop.run ⟨kind, inBlock, newline⟩).stops =
      TypeArguments.FFI.shouldStopStatementFrom kind inBlock newline := rfl

example (kind : UInt8) :
    (ParserControlFlowBody.run ⟨kind⟩).dispatch =
      TypeArguments.FFI.dispatchControlFlowBodyFrom kind := rfl

end ParserProofs.Tests.ParserBoundaryScalars
