set_option warningAsError true

namespace ParserProofs.LexerEscapes

def simpleEscape : Nat → Option (Fin 65536)
  | 0x6E => some 10
  | 0x74 => some 9
  | 0x72 => some 13
  | 0x22 => some 34
  | 0x27 => some 39
  | 0x5C => some 92
  | 0x24 => some 36
  | 0x62 => some 8
  | _ => none

end ParserProofs.LexerEscapes
