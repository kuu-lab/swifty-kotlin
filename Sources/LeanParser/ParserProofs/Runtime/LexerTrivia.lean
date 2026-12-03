/-
Record-shaped lexer trivia scan for the generated word binding.
-/
import ParserProofs.LexerTrivia

namespace ParserProofs.Runtime.LexerTrivia

structure ScanInput where
  bytes : ByteArray
  start : UInt64

structure ScanResult where
  endOffset : UInt64
  kind : UInt8

private def kindCode : LexerTrivia.Kind → UInt8
  | .stop => 0
  | .spaces => 1
  | .tabs => 2
  | .newline => 3
  | .shebang => 4
  | .lineComment => 5
  | .blockComment => 6

def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes
  let result := LexerTrivia.scan (fun index => bytes.get! index) bytes.size input.start.toNat
  ⟨UInt64.ofNat result.endOffset, kindCode result.kind⟩

end ParserProofs.Runtime.LexerTrivia
