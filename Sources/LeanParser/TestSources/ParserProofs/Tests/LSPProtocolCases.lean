import ParserProofs.LSPDiagnostics

section
namespace ParserProofs.Tests.JSONRPCFrameExamples

open ParserProofs.JSONRPCFrame

example :
    framePlan (ByteInput.ofArray "Content-Length: 2\r\n\r\n{}".toUTF8) 100 100 =
      consumeFramePlan 21 2 23 := by
  decide

example :
    framePlan (ByteInput.ofArray "Content-Length: -1\r\n\r\n{}".toUTF8) 100 100 =
      dropHeaderPlan 22 := by
  decide

example :
    framePlan (ByteInput.ofArray "Content-Length: 3\r\n\r\n{}".toUTF8) 100 100 =
      needBodyPlan 24 21 3 := by
  decide

example :
    parseContentLength
      (ByteInput.ofArray "Content-Length:\nContent-Length: 2".toUTF8) 33 = .value 2 := by
  decide

example :
    parseContentLength
      (ByteInput.ofArray "Content-Length: no\nContent-Length: 2".toUTF8) 36 = .invalid := by
  decide

example :
    parseContentLength
      (ByteInput.ofArray "Content-Length\u2003:\u00a02\u3000".toUTF8) 24 = .value 2 := by
  decide

end ParserProofs.Tests.JSONRPCFrameExamples

end

section
namespace ParserProofs.Tests

open ParserProofs

def mk (cls fm ir gws s e : Nat) : LSPEditToken := ⟨cls, fm, ir, gws, s, e⟩

-- override: first in-range fun start.
example : overrideInsertion [mk 1 1 1 0 10 13] = some 10 := by decide

-- override: skips tokens outside the range.
example : overrideInsertion [mk 1 1 0 0 10 13, mk 2 1 1 0 20 23] = some 20 := by decide

-- override: skips other-file tokens.
example : overrideInsertion [mk 1 0 1 0 10 13, mk 3 1 1 0 30 33] = some 30 := by decide

-- override: other token kinds don't match.
example : overrideInsertion [mk 0 1 1 0 10 13] = none := by decide

-- override: val matches.
example : overrideInsertion [mk 2 1 1 0 5 8] = some 5 := by decide

-- override: no tokens → none.
example : overrideInsertion ([] : List LSPEditToken) = none := by decide

-- const removal with whitespace gap extends to var start.
example : constRemoval [mk 4 1 1 1 10 15, mk 3 1 0 0 17 20] = some (10, 17) := by decide

-- const removal with non-whitespace gap ends at const end.
example : constRemoval [mk 4 1 1 0 10 15, mk 3 1 0 0 17 20] = some (10, 15) := by decide

-- const without a following var → none.
example : constRemoval [mk 4 1 1 1 10 15, mk 0 1 0 0 17 20] = none := by decide

-- const as last token → none.
example : constRemoval [mk 4 1 1 1 10 15] = none := by decide

-- const outside the diagnostic range is skipped.
example : constRemoval [mk 4 1 0 1 1 6, mk 0 1 1 0 7 8, mk 4 1 1 1 10 15, mk 3 1 0 0 17 20] = some (10, 17) := by decide

-- var in a different file rejects the removal.
example : constRemoval [mk 4 1 1 1 10 15, mk 3 0 0 0 17 20] = none := by decide

end ParserProofs.Tests

end
