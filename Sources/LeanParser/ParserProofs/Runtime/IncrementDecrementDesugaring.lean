import ParserProofs.IncrementDecrementCallToDesugaring

namespace ParserProofs.Runtime.IncrementDecrementDesugaring

open ParserProofs.IncrementDecrementDesugaring

structure Input where
  components : Array UInt64
  target : UInt8
  isPrefix : Bool

structure Result where
  order : UInt8
  captures : Array UInt64

def encodeOrder : EvaluationOrder → UInt8
  | .saveThenAssign => 0
  | .assignThenSave => 1
  | .assignThenRead => 2

def decodeTarget : UInt8 → Option Target
  | 0 => some .name
  | 1 => some .member
  | 2 => some .indexed
  | _ => none

def decodeComponent : UInt64 → Component
  | 0 => .name
  | 1 => .thisReference
  | 2 => .integerLiteral
  | _ => .expression

-- @describe word
def run (input : Input) : Result :=
  match decodeTarget input.target with
  | none => ⟨255, #[]⟩
  | some target =>
    let result := plan target input.isPrefix (input.components.toList.map decodeComponent)
    ⟨encodeOrder result.order, (result.captures.map fun capture => if capture then 1 else 0).toArray⟩

end ParserProofs.Runtime.IncrementDecrementDesugaring
