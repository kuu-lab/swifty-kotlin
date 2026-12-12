import ParserProofs.CallableReferenceInferenceContext

namespace ParserProofs.Runtime.CallableReferenceInferenceContext

open ParserProofs.CallableReferenceInferenceContext

structure Input where
  words : Array UInt64
  nodeWordCount : UInt64
  childCount : UInt64

structure Result where
  valid : Bool
  contains : Bool
  postponed : UInt64

-- @describe word
def run (input : Input) : Result :=
  let absent := (0 : UInt64) - 1
  let nodeEnd := input.nodeWordCount.toNat
  let childEnd := nodeEnd + input.childCount.toNat
  if childEnd > input.words.size then ⟨false, false, absent⟩ else
  let nodes := input.words.extract 0 nodeEnd
  let children := input.words.extract nodeEnd childEnd
  let parameters := Std.HashSet.ofArray (input.words.extract childEnd input.words.size)
  match summarize nodes children parameters with
  | some summary => ⟨true, summary.contains, summary.postponed.getD absent⟩
  | none => ⟨false, false, absent⟩

end ParserProofs.Runtime.CallableReferenceInferenceContext
