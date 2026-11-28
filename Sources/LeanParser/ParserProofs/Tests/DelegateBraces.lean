import ParserProofs.Runtime.DelegateBraces

namespace TypeArguments.FFI

private def scanDelegateBraces (tokens : List (Kind × Bool)) (state : DelegateBraceState := {})
    (previous : Kind := .other) (markers : List Bool := []) : Bool :=
  match tokens with
  | [] => continuesDelegateBrace state previous
  | (kind, atTop) :: rest =>
    let (next, edit) := stepDelegateBraces state previous kind atTop (markers.headD false)
    let markers := match edit with
      | .unchanged => markers | .pop => markers.tail | .push marker => marker :: markers
    scanDelegateBraces rest next kind markers

example : scanDelegateBraces [
    (.byKeyword, true), (.ifKeyword, true), (.openParen, true), (.identifier, false),
    (.openParen, false), (.closeParen, false), (.closeParen, false)] = true := rfl

example : scanDelegateBraces [(.byKeyword, true), (.objectKeyword, true)] = true := rfl

example : scanDelegateBraces [
    (.byKeyword, true), (.identifier, true), (.openParen, true), (.identifier, false),
    (.openParen, false), (.closeParen, false), (.closeParen, false)] = false := rfl

end TypeArguments.FFI
