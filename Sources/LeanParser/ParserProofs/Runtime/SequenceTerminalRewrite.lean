import ParserProofs.SequenceAccumulationToTerminal

namespace ParserProofs.Runtime.SequenceTerminalRewrite

open ParserProofs.SequenceTerminalRewrite

structure Input where
  operation : UInt8
  sequenceReceiver : Bool
  arrayReceiver : Bool
  rangeReceiver : Bool
  ulongRangeReceiver : Bool
  charRangeReceiver : Bool
  deriving DecidableEq

structure Result where
  action : ParserProofs.SequenceTerminalRewrite.Action
  trackList : Bool
  trackRange : Bool
  trackCharRange : Bool
  deriving DecidableEq

def operationOfCode (code : UInt8) : Operation :=
  match code with
  | 1 => .toList
  | 2 => .reversed
  | 3 => .asReversed
  | _ => .unknown

-- @describe scalar
def run (input : Input) : Result :=
  let result := ParserProofs.SequenceTerminalRewrite.plan (operationOfCode input.operation) {
    sequenceReceiver := input.sequenceReceiver
    arrayReceiver := input.arrayReceiver
    rangeReceiver := input.rangeReceiver
    ulongRangeReceiver := input.ulongRangeReceiver
    charRangeReceiver := input.charRangeReceiver
  }
  {
    action := result.action
    trackList := result.trackList
    trackRange := result.trackRange
    trackCharRange := result.trackCharRange
  }

end ParserProofs.Runtime.SequenceTerminalRewrite
