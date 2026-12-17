import ParserProofs.IncrementDecrementCallToDesugaring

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

-- @describe word
def run (input : Input) : Result :=
  let result := plan input.hasDispatchReceiver input.hasOmittedDefaults input.hasExternalCallee input.hasExternalStub
  { usesDefaultStub := result.usesDefaultStub
    virtualUsesDispatchReceiver := result.virtualUsesDispatchReceiver
    argumentGroupCount := result.arguments.length.toUInt64
    words := (result.arguments.map argumentCode ++ result.ordinaryDispatches.map dispatchCode).toArray }

end ParserProofs.Runtime.IncrementDecrementCall
