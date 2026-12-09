/-
Record-shaped catch parameter boundary scan for the generated scan binding.
-/
import ParserProofs.CatchParameter

namespace ParserProofs.Runtime.CatchParameter

open ParserProofs

structure Input where
  tokens : Array UInt64
  annotationWidth : UInt64
  typeWidth : UInt64
  typeSuccess : UInt64

structure Result where
  hasOpenParen : Bool
  namePresent : Bool
  colonPresent : Bool
  diagDeclare : Bool
  diagExpectColon : Bool
  diagExpectType : Bool
  diagExpectClose : Bool
  consumed : UInt64

-- @describe word
def run (input : Input) : Result :=
  let outcome := catchParamScan {
    tokens := input.tokens.toList.map UInt64.toNat
    annotationWidth := input.annotationWidth.toNat
    typeWidth := input.typeWidth.toNat
    typeSuccess := input.typeSuccess != 0
  }
  ⟨outcome.hasOpenParen, outcome.namePresent, outcome.colonPresent,
   outcome.diagDeclare, outcome.diagExpectColon, outcome.diagExpectType,
   outcome.diagExpectClose, UInt64.ofNat outcome.consumed⟩

end ParserProofs.Runtime.CatchParameter
