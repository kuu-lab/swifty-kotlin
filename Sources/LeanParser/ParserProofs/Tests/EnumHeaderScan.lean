import ParserProofs.EnumHeaderScan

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
example : ehScanHeader [other, lbrace] = .bodyFound 1 := by native_decide

-- A top-level `}` ends the header without a body.
example : ehScanHeader [other, rbrace] = .noBody 1 := by native_decide

-- EOF ends the header at the input length.
example : ehScanHeader [other, other] = .noBody 2 := by native_decide

-- A newline before a declaration-start token ends the header.
example : ehScanHeader [other, decl other] = .noBody 1 := by native_decide

-- Braces inside parens do not end the header; the close paren restores top level.
example : ehScanHeader [other, lparen, lbrace, rbrace, rparen, lbrace] = .bodyFound 5 := by native_decide

-- Angle brackets suppress the top-level scan until closed.
example : ehScanHeader [lessThan, lbrace, rbrace, greaterThan, lbrace] = .bodyFound 4 := by native_decide

-- A lambda directly after `by` continues the delegate expression: its braces
-- are content, and the body's `{` comes after.
example : ehScanHeader [bySoft, lbrace, rbrace, lbrace] = .bodyFound 3 := by native_decide

-- Without `by`, a lambda-looking brace is the body start.
example : ehScanHeader [other, lbrace] = .bodyFound 1 := by native_decide

-- `by object` waits for the object literal body: the first `{` continues the delegate.
example : ehScanHeader [bySoft, objectKw, lbrace, rbrace, lbrace] = .bodyFound 4 := by native_decide

-- A comma before the brace resets `sawBy`, so the brace is the body start.
example : ehScanHeader [bySoft, comma, lbrace] = .bodyFound 2 := by native_decide

-- `by when` — the brace after `when` continues the delegate expression.
example : ehScanHeader [bySoft, whenKw, lbrace, rbrace, lbrace] = .bodyFound 4 := by native_decide

end ParserProofs.Tests.EnumHeaderScan
