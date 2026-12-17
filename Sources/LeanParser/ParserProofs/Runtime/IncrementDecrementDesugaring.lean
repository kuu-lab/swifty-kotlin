import ParserProofs.IncrementDecrementCallToDesugaring

namespace ParserProofs.Runtime.IncrementDecrementDesugaring

open ParserProofs.IncrementDecrementDesugaring

structure Input where
  components : Array UInt64
  target : Target
  isPrefix : Bool

structure Result where
  order : EvaluationOrder
  captures : Array UInt64

def decodeComponent : UInt64 → Component
  | 0 => .name
  | 1 => .thisReference
  | 2 => .integerLiteral
  | _ => .expression

-- @describe word
def run (input : Input) : Result :=
  let result := plan input.target input.isPrefix (input.components.toList.map decodeComponent)
  ⟨result.order, (result.captures.map fun capture => if capture then 1 else 0).toArray⟩

end ParserProofs.Runtime.IncrementDecrementDesugaring
