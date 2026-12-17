import ParserProofs.EnumEntryOverrideToStorage

namespace ParserProofs.Runtime.EnumEntryOverride

open ParserProofs.EnumEntryOverride

structure Input where
  check : UInt8
  answer : UInt8

structure Result where
  action : UInt8

private def decode (input : Input) : Option Observation :=
  match input.check, input.answer with
  | 6, 0 => some (.parentIsOverridable (some false))
  | 6, 1 => some (.parentIsOverridable (some true))
  | 6, 2 => some (.parentIsOverridable none)
  | check, answer =>
    if answer > 1 then none
    else
      let value := answer == 1
      match check with
      | 0 => some (.hasCandidates value)
      | 1 => some (.isFunction value)
      | 2 => some (.hasSourceBackedFunction value)
      | 3 => some (.hasCompleteFunctionIndex value)
      | 4 => some (.hasCompleteOtherMemberIndex value)
      | 5 => some (.hasFunctionNamesake value)
      | _ => none

private def encode : Action → UInt8
  | .checkParent => 0
  | .checkMemberKind => 1
  | .checkSourceBackedFunction => 2
  | .checkFunctionIndex => 3
  | .checkOtherMemberIndex => 4
  | .checkFunctionNamesake => 5
  | .reportOverrideNothing => 6
  | .reportFinalParent => 7
  | .finish => 8

-- @describe scalar
def run (input : Input) : Result :=
  match decode input with
  | some observation => ⟨encode (next observation)⟩
  | none => ⟨255⟩

end ParserProofs.Runtime.EnumEntryOverride
