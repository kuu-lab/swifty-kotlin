import ParserProofs.SequenceAccumulationToTerminal

namespace ParserProofs.Runtime.SequenceTerminalRewrite

open ParserProofs.SequenceTerminalRewrite

structure Input where
  operation : UInt8
  sequenceReceiver : UInt8
  arrayReceiver : UInt8
  rangeReceiver : UInt8
  ulongRangeReceiver : UInt8
  charRangeReceiver : UInt8
  deriving DecidableEq

structure Result where
  plan : UInt8
  deriving DecidableEq

def operationOfCode (code : UInt8) : Operation :=
  match code with
  | 1 => .toList
  | 2 => .reversed
  | 3 => .asReversed
  | _ => .unknown

def actionCode : ParserProofs.SequenceTerminalRewrite.Action → UInt8
  | .none => 0
  | .sequenceToList => 1
  | .arrayToList => 2
  | .rangeToList => 3
  | .charRangeToList => 4
  | .rangeReversed => 5

-- @describe scalar
def run (input : Input) : Result :=
  let result := ParserProofs.SequenceTerminalRewrite.plan (operationOfCode input.operation) {
    sequenceReceiver := input.sequenceReceiver == 1
    arrayReceiver := input.arrayReceiver == 1
    rangeReceiver := input.rangeReceiver == 1
    ulongRangeReceiver := input.ulongRangeReceiver == 1
    charRangeReceiver := input.charRangeReceiver == 1
  }
  {
    plan := actionCode result.action |||
      ((if result.trackList then 8 else 0) : UInt8) |||
      ((if result.trackRange then 16 else 0) : UInt8) |||
      ((if result.trackCharRange then 32 else 0) : UInt8)
  }

end ParserProofs.Runtime.SequenceTerminalRewrite
