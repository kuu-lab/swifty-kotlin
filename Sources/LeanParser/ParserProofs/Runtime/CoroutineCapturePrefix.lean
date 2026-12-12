import ParserProofs.CoroutineCapturePrefix

namespace ParserProofs.Runtime.CoroutineCapturePrefix

structure Input where
  words : Array UInt64
  nameByteCount : UInt64
  valueBase : UInt64
  captureBase : UInt64
  stride : UInt64

structure Result where
  count : UInt64

-- @describe word
def run (input : Input) : Result :=
  let nameLength := input.nameByteCount.toNat
  if nameLength > input.words.size then ⟨0⟩ else
  let name := (input.words.extract 0 nameLength).toList
  match ParserProofs.CoroutineCapturePrefix.lambdaExprID name with
  | none => ⟨0⟩
  | some id =>
    let midpoint := (input.valueBase.toInt64.toInt + input.captureBase.toInt64.toInt) / 2
    let boundary := midpoint - id * Int.ofNat input.stride.toNat
    let symbols := (input.words.extract nameLength input.words.size).toList
    ⟨UInt64.ofNat (ParserProofs.CoroutineCapturePrefix.leadingCount boundary symbols)⟩

end ParserProofs.Runtime.CoroutineCapturePrefix
