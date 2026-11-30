import ParserProofs.SymbolRecognition

set_option warningAsError true

namespace SymbolRecognition.FFI

def inputBytes (first second third fourth fifth count : UInt8) : List UInt8 :=
  [first, second, third, fourth, fifth].take count.toNat

def encodeRecognition : Option Recognition → UInt64
  | none => 0
  | some result => UInt64.ofNat (result.consumed * 256 + result.symbolCode + 1)

def encodedWidth (value : UInt64) : Nat := value.toNat / 256

theorem encodeNoMatchConsumesNothing : encodedWidth (encodeRecognition none) = 0 := by
  rfl

@[export kswiftk_lean_symbol_recognition_from_bytes]
def recognizeFromBytes (first second third fourth fifth count : UInt8) : UInt64 :=
  encodeRecognition (recognize (inputBytes first second third fourth fifth count))

end SymbolRecognition.FFI
