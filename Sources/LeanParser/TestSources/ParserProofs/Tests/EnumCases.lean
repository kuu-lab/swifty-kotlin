import ParserProofs.Enum
import ParserProofs.Runtime.FrontendControlFlowRuntime
import ParserProofs.Runtime.EnumEntryFallback
import ParserProofs.Runtime.EnumRuntime

section

/- Original module: EnumConstructorToHeader. -/

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.EnumConstructorPropertyCall

open ParserProofs.EnumConstructorPropertyCall

private def getterCall (id property : String) : List UInt8 :=
  asciiBytes ("$enumConstructorProperty$" ++ id ++ "$" ++ property)

example : parsePlaceholder (getterCall "2147483647" "value") 1 true =
    some ⟨.getter, 2147483647, asciiBytes "value"⟩ := by decide
example : parsePlaceholder (getterCall "-2147483648" "value") 1 true =
    some ⟨.getter, 2147483648, asciiBytes "value"⟩ := by decide
example : parsePlaceholder (getterCall "2147483648" "value") 1 true = none := by decide
example : parsePlaceholder (getterCall "-2147483649" "value") 1 true = none := by decide
example : parsePlaceholder (getterCall "7" "") 1 true = none := by decide
example : parsePlaceholder (asciiBytes "$enumConstructorProperty$7") 1 true = none := by decide
example : parsePlaceholder (getterCall "7" "a$b$c") 1 true =
    some ⟨.getter, 7, asciiBytes "a$b$c"⟩ := by decide
example : parsePlaceholder (getterCall "7" "value") 2 true = none := by decide
example : parsePlaceholder (getterCall "7" "value") 1 false = none := by decide
example : planRewrite .getter true true false false 20 4 1 = ⟨true, false, 4⟩ := by decide
example : planRewrite .setter true true false true 20 4 1 = ⟨true, false, 1⟩ := by decide
example : planRewrite .getter true true true false 20 4 1 = ⟨true, true, 0⟩ := by decide
example : planRewrite .getter false true false false 20 4 1 = ⟨false, false, 0⟩ := by decide
example : planRewrite .getter true false false false 20 4 1 = ⟨false, false, 0⟩ := by decide

end ParserProofs.Tests.EnumConstructorPropertyCall
end

section
namespace ParserProofs.Tests.EnumEntryConstructorInitialization

open ParserProofs

private def parameter (supplied isVararg hasDefault : Bool) : EnumEntryConstructorParameter :=
  { supplied, isVararg, hasDefault }

example : enumEntryConstructorDefaultEvaluationOrder [
    parameter true false false,
    parameter false false true,
    parameter false true false,
    parameter false true true,
    parameter true false true
  ] = [1, 3] := by decide

private def suppliedParameters (count : Nat) : List EnumEntryConstructorParameter :=
  List.replicate count (parameter true false false)

example : enumEntryConstructorDefaultEvaluationOrder
    (suppliedParameters 64 ++ [parameter false false true]) = [64] := by decide

end ParserProofs.Tests.EnumEntryConstructorInitialization
end

section
namespace ParserProofs.Tests.EnumHeaderScan

open ParserProofs

private def other : Nat := 0
private def lbrace : Nat := 1
private def rbrace : Nat := 2
private def lparen : Nat := 3
private def rparen : Nat := 4
private def lessThan : Nat := 7
private def greaterThan : Nat := 8
private def comma : Nat := 9
private def bySoft : Nat := 12
private def objectKw : Nat := 13
private def whenKw : Nat := 14
private def nl (cls : Nat) : Nat := cls + 64
private def decl (cls : Nat) : Nat := cls + 64 + 128

-- Check the generated runtime row as well as the model outcome.
private def wire (words : Array UInt64) : UInt8 × UInt64 :=
  let result := Runtime.EnumHeaderScan.run ⟨words⟩
  (result.bodyFound, result.index)

#guard wire #[] == (0, 0)
#guard wire #[0, 1] == (1, 1)
#guard wire #[0, 2] == (0, 1)
#guard wire #[0, 0] == (0, 2)
#guard wire #[0, 3, 1, 2, 4, 1] == (1, 5)
#guard wire #[12, 13, 1, 2, 1] == (1, 4)
#guard wire #[0, 192] == (0, 1)

-- A bare top-level `{` ends the header as the body start.
example : ehScanHeader [other, lbrace] = .bodyFound 1 := by decide

-- A top-level `}` ends the header without a body.
example : ehScanHeader [other, rbrace] = .noBody 1 := by decide

-- EOF ends the header at the input length.
example : ehScanHeader [other, other] = .noBody 2 := by decide

-- A newline before a declaration-start token ends the header.
example : ehScanHeader [other, decl other] = .noBody 1 := by decide

-- Braces inside parens do not end the header; the close paren restores top level.
example : ehScanHeader [other, lparen, lbrace, rbrace, rparen, lbrace] = .bodyFound 5 := by decide

-- Angle brackets suppress the top-level scan until closed.
example : ehScanHeader [lessThan, lbrace, rbrace, greaterThan, lbrace] = .bodyFound 4 := by decide

-- A lambda directly after `by` continues the delegate expression: its braces
-- are content, and the body's `{` comes after.
example : ehScanHeader [bySoft, lbrace, rbrace, lbrace] = .bodyFound 3 := by decide

-- Without `by`, a lambda-looking brace is the body start.
example : ehScanHeader [other, lbrace] = .bodyFound 1 := by decide

-- `by object` waits for the object literal body: the first `{` continues the delegate.
example : ehScanHeader [bySoft, objectKw, lbrace, rbrace, lbrace] = .bodyFound 4 := by decide

-- A comma before the brace resets `sawBy`, so the brace is the body start.
example : ehScanHeader [bySoft, comma, lbrace] = .bodyFound 2 := by decide

-- `by when` — the brace after `when` continues the delegate expression.
example : ehScanHeader [bySoft, whenKw, lbrace, rbrace, lbrace] = .bodyFound 4 := by decide

end ParserProofs.Tests.EnumHeaderScan
end

end

section

/- Original module: EnumDeclarationDispatch. -/

namespace TypeArguments.FFI

example : encodeTopLevelDispatch (directTopLevelDispatch (decodeKind 63)) = 2 := by decide

example :
    enumBodyStartsDeclaration ⟨2, fun index =>
      if index = 0 then { kind := .companionKeyword } else { kind := .objectKeyword }⟩
      0 (pure .notDeclaration) = pure true := by rfl

end TypeArguments.FFI

end

section

/- Original module: EnumEntryFallback. -/

namespace ParserProofs.Tests.EnumEntryFallback

open ParserProofs.Runtime.EnumEntryFallback
open TypeArguments.FFI

private def rangesFromKinds (tokens : Array Kind) : List (Nat × Nat) :=
  (segmentRanges (fun index => tokens[index]?.getD .other) tokens.size).toList

example : rangesFromKinds #[.identifier, .openBrace, .comma, .enumKeyword, .comma, .comma,
    .companionKeyword, .semicolon, .identifier, .closeBrace] = [(3, 4), (6, 7)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openParen, .identifier, .comma, .identifier,
    .closeParen, .comma, .companionKeyword, .closeBrace, .identifier] = [(1, 7), (8, 9)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openBrace, .identifier, .semicolon, .identifier,
    .closeBrace, .comma, .companionKeyword, .closeBrace] = [(1, 7), (8, 9)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openBracket, .identifier, .comma, .identifier,
    .closeBracket, .openAngle, .identifier, .comma, .identifier, .closeAngle, .comma,
    .companionKeyword] = [(1, 12), (13, 14)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openBrace, .funKeyword, .identifier,
    .closeBrace, .comma, .constructorKeyword, .comma, .companionKeyword, .semicolon] =
    [(9, 10)] := by
  decide

example : rangesFromKinds #[.identifier, .comma, .identifier, .semicolon, .closeBrace] = [] := by
  decide

end ParserProofs.Tests.EnumEntryFallback

end

section

/- Original module: EnumLazyInitTriggersWire. -/

namespace ParserProofs.Tests.EnumLazyInitTriggersWire

open ParserProofs.Runtime.EnumLazyInitTriggers

private def noSymbol : UInt64 := 18446744073709551615

-- The companion wins over the block; a later explicit companion call
-- initializes its enum unless the current function is that initializer.
#guard (run ⟨#[4, 0, 7, 0, 5, 6, 8, 9, 1, 4, noSymbol, noSymbol]⟩).words == #[7, 5, 7, 6]
#guard (run ⟨#[4, 0, 7, 0, noSymbol, noSymbol, 8]⟩).words == #[7, 8]
#guard (run ⟨#[4, 2, 7, 0, 5, 6, 8]⟩).words.isEmpty

-- Empty result can be valid. Invalid lengths and opcodes are not.
#guard (run ⟨#[4, 0]⟩).valid
#guard !(run ⟨#[4, 0, 7]⟩).valid
#guard !(run ⟨#[4, 0, 7, 2, 5, 6, 8]⟩).valid

end ParserProofs.Tests.EnumLazyInitTriggersWire

end

section

/-! ## Enum constructor property byte packing -/

namespace ParserProofs.Tests.EnumConstructorPropertyWire

open ParserProofs.Runtime.EnumConstructorPropertyParse

private def getter := run ⟨"$enumConstructorProperty$-2147483648$value".toUTF8, 1, true⟩
private def setter := run ⟨"$enumPropertySetter$7$日本語".toUTF8, 2, true⟩
private def wrongArity := run ⟨"$enumConstructorProperty$7$value".toUTF8, 2, true⟩

#guard getter.valid && getter.access == 1 && getter.classIDBits == 2147483648 &&
  getter.propertyByteCount == 5 && getter.helperByteCount == 30 &&
  getter.packedBytes == #[0x6E652465756C6176, 0x7274736E6F436D75, 0x6F7250726F746375, 0x6176247974726570, 0x65756C]
#guard setter.valid && setter.access == 2 && setter.classIDBits == 7 &&
  setter.propertyByteCount == 9 && setter.helperByteCount == 29 &&
  setter.packedBytes == #[0xAAE8AC9CE6A597E6, 0x72506D756E65249E, 0x655379747265706F, 0xA597E62472657474, 0x9EAAE8AC9CE6]
#guard !wrongArity.valid && wrongArity.access == 0 && wrongArity.classIDBits == 0 &&
  wrongArity.propertyByteCount == 0 && wrongArity.helperByteCount == 0 && wrongArity.packedBytes.isEmpty

end ParserProofs.Tests.EnumConstructorPropertyWire

end
