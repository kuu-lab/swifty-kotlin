import ParserProofs.LSPCodeActionFilter

namespace ParserProofs.Runtime.LSPCodeActionRequestRange

open ParserProofs.LSPCodeActionFilter

structure Input where
  startLine : UInt64
  startCharacter : UInt64
  endLine : UInt64
  endCharacter : UInt64
  documentEndLine : UInt64
  documentEndCharacter : UInt64

structure Result where
  accepted : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨requestRangeIsValid
    ⟨⟨input.startLine, input.startCharacter⟩, ⟨input.endLine, input.endCharacter⟩⟩
    ⟨input.documentEndLine, input.documentEndCharacter⟩⟩

end ParserProofs.Runtime.LSPCodeActionRequestRange
