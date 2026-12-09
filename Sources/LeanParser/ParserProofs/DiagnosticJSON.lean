namespace ParserProofs.DiagnosticJSON

private def appendEscapedScalar (acc : String) (scalar : Char) : String :=
  match scalar with
  | '"' => acc ++ "\\\""
  | '\\' => acc ++ "\\\\"
  | '\x08' => acc ++ "\\b"
  | '\x0C' => acc ++ "\\f"
  | '\n' => acc ++ "\\n"
  | '\r' => acc ++ "\\r"
  | '\t' => acc ++ "\\t"
  | _ =>
    if scalar.val < 0x20 then
      let n := scalar.toNat
      let high := Nat.digitChar (n / 16)
      let low := (Nat.digitChar (n % 16)).toUpper
      ((acc ++ "\\u00").push high).push low
    else
      acc.push scalar

def quote (text : String) : String :=
  (text.foldl appendEscapedScalar "\"").push '"'

example : quote "" = "\"\"" := by native_decide

example :
    quote (String.mk ((List.range 32).map Char.ofNat)) =
      ("\"\\u0000\\u0001\\u0002\\u0003\\u0004\\u0005\\u0006\\u0007\\b\\t\\n\\u000B\\f\\r\\u000E\\u000F" ++
        "\\u0010\\u0011\\u0012\\u0013\\u0014\\u0015\\u0016\\u0017\\u0018\\u0019\\u001A\\u001B\\u001C\\u001D\\u001E\\u001F\"") := by
  native_decide

example : quote "é/é/日本語/😀/\"/\\" = "\"é/é/日本語/😀/\\\"/\\\\\"" := by native_decide

end ParserProofs.DiagnosticJSON
