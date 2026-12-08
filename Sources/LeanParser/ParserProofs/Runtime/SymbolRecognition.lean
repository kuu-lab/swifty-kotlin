/-
Record-shaped symbol recognition for the generated scalar binding.
-/
import ParserProofs.SymbolRecognition

namespace ParserProofs.Runtime.SymbolRecognition

structure RecognitionInput where
  first : UInt8
  second : UInt8
  third : UInt8
  fourth : UInt8
  fifth : UInt8
  count : UInt8

structure RecognitionResult where
  matched : UInt8
  consumed : UInt8
  symbolCode : UInt8

-- @describe scalar
def run (input : RecognitionInput) : RecognitionResult :=
  let bytes := [input.first, input.second, input.third, input.fourth, input.fifth].take input.count.toNat
  match SymbolRecognition.recognize bytes with
  | none => ⟨0, 0, 0⟩
  | some result => ⟨1, UInt8.ofNat result.consumed, UInt8.ofNat result.symbolCode⟩

end ParserProofs.Runtime.SymbolRecognition
