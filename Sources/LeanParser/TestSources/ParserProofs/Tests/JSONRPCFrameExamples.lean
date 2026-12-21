import ParserProofs.LSPDiagnostics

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
