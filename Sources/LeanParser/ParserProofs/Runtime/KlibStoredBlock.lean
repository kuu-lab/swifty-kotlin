/-
Record-shaped DEFLATE stored-block plan for the generated fixed word binding.
Input is the exact eight-word layout of the hand-written binding; output is a
status word (0 success / 1 truncated / 2 len mismatch / 3 output limit /
4 malformed input) with the five plan fields fixed.
-/
import ParserProofs.KlibStoredBlock

namespace ParserProofs.Runtime.KlibStoredBlock

open ParserProofs.KlibStoredBlock

structure InputRow where
  bitCount : UInt64
  index : UInt64
  inputCount : UInt64
  outputRemaining : UInt64
  lenLo : UInt64
  lenHi : UInt64
  nlenLo : UInt64
  nlenHi : UInt64

structure Result where
  status : UInt64
  alignedPosition : UInt64
  length : UInt64
  copyStart : UInt64
  copyEnd : UInt64
  nextPosition : UInt64

private def byteInWord (word : UInt64) : Option Nat :=
  if word.toNat < 256 then some word.toNat else none

-- @describe word
def run (input : InputRow) : Result :=
  if input.index.toNat > input.inputCount.toNat then ⟨4, 0, 0, 0, 0, 0⟩ else
  match byteInWord input.lenLo, byteInWord input.lenHi, byteInWord input.nlenLo, byteInWord input.nlenHi with
  | some lenLo, some lenHi, some nlenLo, some nlenHi =>
    let planInput : Input := {
      bitCount := input.bitCount.toNat
      index := input.index.toNat
      inputCount := input.inputCount.toNat
      outputRemaining := input.outputRemaining.toNat
      lenLo := lenLo
      lenHi := lenHi
      nlenLo := nlenLo
      nlenHi := nlenHi
    }
    match plan planInput with
    | .ok result =>
      ⟨0, UInt64.ofNat result.alignedPosition, UInt64.ofNat result.length,
        UInt64.ofNat result.copyStart, UInt64.ofNat result.copyEnd, UInt64.ofNat result.nextPosition⟩
    | .error .truncatedInput => ⟨1, 0, 0, 0, 0, 0⟩
    | .error .lenMismatch => ⟨2, 0, 0, 0, 0, 0⟩
    | .error .outputLimit => ⟨3, 0, 0, 0, 0, 0⟩
  | _, _, _, _ => ⟨4, 0, 0, 0, 0, 0⟩

end ParserProofs.Runtime.KlibStoredBlock
