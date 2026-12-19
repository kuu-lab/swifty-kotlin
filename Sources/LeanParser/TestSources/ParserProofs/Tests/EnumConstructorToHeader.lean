import ParserProofs.Enum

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
