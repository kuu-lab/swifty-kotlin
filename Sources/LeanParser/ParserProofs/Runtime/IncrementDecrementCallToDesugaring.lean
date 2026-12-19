import ParserProofs.IncrementDecrementCallToDesugaring

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.IncrementDecrementCall

open ParserProofs.IncrementDecrementCall

structure Input where
  hasDispatchReceiver : Bool
  hasOmittedDefaults : Bool
  hasExternalCallee : Bool
  hasExternalStub : Bool

structure Result where
  usesDefaultStub : Bool
  virtualUsesDispatchReceiver : Bool
  argumentGroupCount : UInt64
  words : Array UInt64

private def argumentCode : ArgumentGroup → UInt64
  | .captures => 0
  | .dispatchReceiver => 1
  | .target => 2
  | .context => 3
  | .normalized => 4
  | .reified => 5
  | .defaultMasks => 6

private def dispatchCode : Dispatch → UInt64
  | .runtimeCollection => 0
  | .virtual => 1
  | .direct => 2

-- @describe word ParserProofs.Runtime.IncrementDecrementCall.run
def run (input : Input) : Result :=
  let result := plan input.hasDispatchReceiver input.hasOmittedDefaults input.hasExternalCallee input.hasExternalStub
  { usesDefaultStub := result.usesDefaultStub
    virtualUsesDispatchReceiver := result.virtualUsesDispatchReceiver
    argumentGroupCount := result.arguments.length.toUInt64
    words := (result.arguments.map argumentCode ++ result.ordinaryDispatches.map dispatchCode).toArray }

end ParserProofs.Runtime.IncrementDecrementCall
end

section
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

-- @describe word ParserProofs.Runtime.IncrementDecrementDesugaring.run
def run (input : Input) : Result :=
  match decodeTarget input.target with
  | none => ⟨255, #[]⟩
  | some target =>
    let result := plan target input.isPrefix (input.components.toList.map decodeComponent)
    ⟨encodeOrder result.order, (result.captures.map fun capture => if capture then 1 else 0).toArray⟩

end ParserProofs.Runtime.IncrementDecrementDesugaring
end
