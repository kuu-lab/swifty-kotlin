import ParserProofs.LSPProtocolPlans
import ParserProofs.Runtime.DiagnosticOrder
import ParserProofs.Runtime.LSPCodeToHover
import ParserProofs.Runtime.LSPDocumentAndCodeActionRuntime

section

/- Original test module: DiagnosticCases. -/

section

/- Original module: DiagnosticJSON. -/

set_option warningAsError true

namespace ParserProofs.Tests.DiagnosticJSON

open ParserProofs.DiagnosticJSON

example : quote "" = "\"\"" := by rw [quote, String.foldl_eq_foldl_toList]; decide +kernel

example :
    quote (String.ofList ((List.range 32).map Char.ofNat)) =
      ("\"\\u0000\\u0001\\u0002\\u0003\\u0004\\u0005\\u0006\\u0007\\b\\t\\n\\u000B\\f\\r\\u000E\\u000F" ++
        "\\u0010\\u0011\\u0012\\u0013\\u0014\\u0015\\u0016\\u0017\\u0018\\u0019\\u001A\\u001B\\u001C\\u001D\\u001E\\u001F\"") := by
  rw [quote, String.foldl_eq_foldl_toList]; decide +kernel

example : quote "é/é/日本語/😀/\"/\\" = "\"é/é/日本語/😀/\\\"/\\\\\"" := by rw [quote, String.foldl_eq_foldl_toList]; decide +kernel

private def wire (bytes : ByteArray) : Bool × UInt64 × Array UInt64 :=
  let result := ParserProofs.Runtime.DiagnosticJSONQuote.run ⟨bytes⟩
  (result.valid, result.byteCount, result.packedBytes)

#guard wire ByteArray.empty == (true, 2, #[0x2222])
#guard wire "abcde".toUTF8 == (true, 7, #[0x22656463626122])
#guard wire "abcdef".toUTF8 == (true, 8, #[0x2266656463626122])
#guard wire "abcdefg".toUTF8 == (true, 9, #[0x6766656463626122, 0x22])
#guard wire "é".toUTF8 == (true, 4, #[0x22a9c322])
#guard wire "\n".toUTF8 == (true, 4, #[0x226e5c22])
#guard wire (ByteArray.mk #[255]) == (false, 0, #[])

end ParserProofs.Tests.DiagnosticJSON

end

section

/- Original module: DiagnosticOrder. -/

namespace ParserProofs.Tests.DiagnosticOrder

open ParserProofs.Runtime.DiagnosticOrder

example :
    (run ⟨#[1, 0, 0, 0, 0, 0,
            0, 4, 9, 1, 3, 8,
            0, 4, 9, 1, 3, 8,
            0, 4, 9, 1, 3, 7,
            0, 4, 9, 1, 2, 9,
            0, 4, 9, 0, 9, 9,
            0, 4, 8, 3, 9, 9,
            0, 3, 9, 3, 9, 9]⟩).indices = #[7, 6, 5, 4, 3, 1, 2, 0] := by cbv

example : (run ⟨#[0, 1, 2]⟩).indices = #[] := by decide

end ParserProofs.Tests.DiagnosticOrder

end

end

section

/- Original test module: LSPProtocolCases. -/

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

private def wsWidth (bytes : ByteArray) (index : Nat) : Nat :=
  ParserProofs.JSONRPCFrame.unicodeWhitespaceWidthAt
    (ParserProofs.JSONRPCFrame.ByteInput.ofArray bytes) index

-- Check every third byte against the original explicit accepted set.
#guard (List.range 256).all (fun n =>
  wsWidth (ByteArray.mk #[0xE2, 0x80, UInt8.ofNat n]) 0 ==
    (if [128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 175].contains n then 3 else 0))
#guard wsWidth (ByteArray.mk #[0xE2]) 0 == 0
#guard wsWidth (ByteArray.mk #[0xE2, 0x80]) 0 == 0
#guard wsWidth (ByteArray.mk #[0xE2, 0x80, 0xAF]) 3 == 0
#guard wsWidth (ByteArray.mk #[0, 0xE2, 0x80, 0x8A, 255]) 1 == 3
#guard wsWidth (ByteArray.mk #[0, 0xE2, 0x80]) 1 == 0
#guard wsWidth (ByteArray.mk #[0xE2, 0x81, 0x9F]) 0 == 3
#guard wsWidth (ByteArray.mk #[0xE3, 0x80, 0x80]) 0 == 3
#guard wsWidth (ByteArray.mk #[0xE1, 0x9A, 0x80]) 0 == 3
#guard wsWidth (ByteArray.mk #[0xC2, 0xA0]) 0 == 2
#guard wsWidth (ByteArray.mk #[9]) 0 == 1
#guard wsWidth (ByteArray.mk #[10]) 0 == 0
#guard wsWidth (ByteArray.mk #[0xE2, 0x80, 0xA8]) 0 == 0

private def wire (bytes : ByteArray) (maxBody maxHeader : UInt64) : UInt64 × UInt64 × UInt64 × UInt64 :=
  let result := ParserProofs.Runtime.JSONRPCFrame.run ⟨bytes, maxBody, maxHeader⟩
  (result.action, result.first, result.second, result.third)

#guard wire ByteArray.empty 100 0 == (0, 0, 0, 0)
#guard wire ByteArray.empty 100 0x7fffffffffffffff == (0, 0, 0, 0)
#guard wire ByteArray.empty 100 0x8000000000000000 == (1, 1, 0, 0)
#guard wire ByteArray.empty 100 0xffffffffffffffff == (1, 1, 0, 0)
#guard wire "Content-Length: 2\r\n\r\n{}".toUTF8 2 100 == (5, 21, 2, 23)
#guard wire "Content-Length: 2\r\n\r\n{}".toUTF8 0x8000000000000000 100 == (3, 21, 2, 0)
#guard wire "Content-Length: 2\r\n\r\n{}".toUTF8 0xffffffffffffffff 100 == (3, 21, 2, 0)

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

private def wireConst (words : Array UInt64) : UInt64 × UInt64 × UInt64 :=
  let result := ParserProofs.Runtime.LSPEditRangeConst.run ⟨words⟩
  (result.status, result.first, result.second)

private def wireOverride (words : Array UInt64) : UInt64 × UInt64 :=
  let result := ParserProofs.Runtime.LSPEditRangeOverride.run ⟨words⟩
  (result.status, result.pos)

#guard wireConst #[4, 0xffffffffffffffff, 10, 15, 3, 1, 17, 20] == (1, 10, 17)
#guard wireConst #[4, 3, 10, 15, 3, 1, 17, 20, 99, 99, 99] == (1, 10, 15)
#guard wireConst #[4, 7, 10, 15, 3, 1, 17] == (0, 0, 0)
#guard wireOverride #[1, 2, 10, 13, 2, 3, 20, 23, 99] == (1, 20)
#guard wireOverride #[1, 3, 0xffffffffffffffff, 0xffffffffffffffff] == (1, 0xffffffffffffffff)
#guard wireOverride #[1, 3, 20] == (0, 0)
#guard wireOverride #[] == (0, 0)

end ParserProofs.Tests

end

section

/- Original module: LSPCodeActionsAndHover (shared edit-token examples retained above). -/

namespace ParserProofs.Tests.LSPCodeActionRequestRange

open ParserProofs.Runtime.LSPCodeActionRequestRange

private def zero : UInt64 := 0x8000000000000000

example : (run ⟨zero, zero, zero + 2, zero, zero + 2, zero⟩).accepted = true := by decide
example : (run ⟨zero + 2, zero, zero + 2, zero, zero + 2, zero⟩).accepted = true := by decide
example : (run ⟨zero, zero - 1, zero + 2, zero, zero + 2, zero⟩).accepted = false := by decide
example : (run ⟨zero, zero, zero + 1, zero - 1, zero + 2, zero⟩).accepted = false := by decide
example : (run ⟨zero, zero + 1, zero, zero, zero + 2, zero⟩).accepted = false := by decide
example : (run ⟨zero, zero, zero + 2, zero + 1, zero + 2, zero⟩).accepted = false := by decide

end ParserProofs.Tests.LSPCodeActionRequestRange

namespace ParserProofs.Tests.LSPCodeActionSourceRoute

open ParserProofs.Runtime.LSPCodeActionSourceRoute

example : select true "KSWIFTK-SEMA-OVERRIDE" = .explicitEdits := by decide
example : select true "unknown" = .explicitEdits := by decide
example : select false "KSWIFTK-SEMA-OVERRIDE" = .insertOverride := by decide
example : select false "KSWIFTK-SEMA-0080" = .removeConst := by decide
example : select false "KSWIFTK-SEMA-00800" = .none := by decide

end ParserProofs.Tests.LSPCodeActionSourceRoute

namespace ParserProofs.Tests.LSPHoverMarkdown

open ParserProofs.Runtime.LSPHoverMarkdown

example : render none (some "property") none = none := by decide
example : render none none (some "Int") = some "```kotlin\nInt\n```" := by decide
example : render (some "名前") (some "property") (some "String") =
    some "```kotlin\n名前: String\n```\n\nproperty" := by decide
example : render (some "f") none none = some "```kotlin\nf\n```" := by decide
example : (run ⟨ByteArray.mk #[255], some 1, none, none⟩).present =
    false := by decide

example : (run ⟨"unused".toUTF8, some 1, none, none⟩).present = false := by decide

end ParserProofs.Tests.LSPHoverMarkdown

namespace ParserProofs.Tests.LSPReferenceSymbol

open ParserProofs.Runtime.LSPReferenceSymbol

example (identifier call callableTarget callableValue : UInt8) :
    (run ⟨identifier, call, callableTarget, callableValue⟩).source =
      compute identifier call callableTarget callableValue := rfl

end ParserProofs.Tests.LSPReferenceSymbol

end

end
