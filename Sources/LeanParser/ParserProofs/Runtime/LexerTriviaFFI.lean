import ParserProofs.LexerTrivia

namespace LexerTrivia.FFI

-- The bridge borrows an immutable buffer for this call. scan only reads indices below count.
@[extern "kswiftk_lean_lexer_trivia_byte"]
private opaque byteAt (base count index : USize) : UInt8

private def kindCode : Kind → UInt64
  | .stop => 0
  | .spaces => 1
  | .tabs => 2
  | .newline => 3
  | .shebang => 4
  | .lineComment => 5
  | .blockComment => 6

@[export kswiftk_lean_lexer_trivia_scan]
def scanBytes (base count start : USize) : UInt64 :=
  scanWith (fun i => byteAt base count i.toUSize) count.toNat start.toNat fun kind endOffset =>
    (endOffset.toUInt64 <<< 3) ||| kindCode kind

end LexerTrivia.FFI
