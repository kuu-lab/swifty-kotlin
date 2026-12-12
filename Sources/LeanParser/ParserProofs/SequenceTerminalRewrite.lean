namespace ParserProofs.SequenceTerminalRewrite

inductive Operation where
  | toList
  | reversed
  | asReversed
  | unknown
  deriving DecidableEq

inductive Action where
  | none
  | sequenceToList
  | arrayToList
  | rangeToList
  | charRangeToList
  | rangeReversed
  deriving DecidableEq

structure ReceiverFacts where
  sequenceReceiver : Bool := false
  arrayReceiver : Bool := false
  rangeReceiver : Bool := false
  ulongRangeReceiver : Bool := false
  charRangeReceiver : Bool := false
  deriving DecidableEq

structure Result where
  action : Action
  trackList : Bool
  trackRange : Bool
  trackCharRange : Bool
  deriving DecidableEq

def noRewrite : Result := ⟨.none, false, false, false⟩

def plan (operation : Operation) (receiver : ReceiverFacts) : Result :=
  match operation with
  | .toList =>
    if receiver.arrayReceiver then ⟨.arrayToList, true, false, false⟩
    else if receiver.sequenceReceiver then ⟨.sequenceToList, true, false, false⟩
    else if receiver.rangeReceiver && !receiver.ulongRangeReceiver then
      if receiver.charRangeReceiver then ⟨.charRangeToList, true, false, false⟩
      else ⟨.rangeToList, true, false, false⟩
    else noRewrite
  | .reversed =>
    if receiver.rangeReceiver && !receiver.ulongRangeReceiver then
      ⟨.rangeReversed, false, true, receiver.charRangeReceiver⟩
    else noRewrite
  | .asReversed | .unknown => noRewrite

theorem arrayPrecedesSequence (receiver : ReceiverFacts) :
    (plan .toList { receiver with arrayReceiver := true }).action = .arrayToList := by
  simp [plan]

theorem sequenceToListTracksList :
    plan .toList { sequenceReceiver := true } = ⟨.sequenceToList, true, false, false⟩ := by
  rfl

theorem arrayToListTracksList :
    plan .toList { arrayReceiver := true } = ⟨.arrayToList, true, false, false⟩ := by
  rfl

theorem unsignedRangeToListFallsThrough :
    plan .toList { rangeReceiver := true, ulongRangeReceiver := true } = noRewrite := by
  rfl

theorem charRangeUsesCharacterConversion :
    plan .toList { rangeReceiver := true, charRangeReceiver := true } =
      ⟨.charRangeToList, true, false, false⟩ := by
  rfl

theorem ordinaryRangeUsesRangeConversion :
    plan .toList { rangeReceiver := true } = ⟨.rangeToList, true, false, false⟩ := by
  rfl

theorem unsignedRangeReversedFallsThrough :
    plan .reversed { rangeReceiver := true, ulongRangeReceiver := true } = noRewrite := by
  rfl

theorem characterRangeReversePreservesKind :
    plan .reversed { rangeReceiver := true, charRangeReceiver := true } =
      ⟨.rangeReversed, false, true, true⟩ := by
  rfl

theorem ordinaryRangeReverseTracksRange :
    plan .reversed { rangeReceiver := true } = ⟨.rangeReversed, false, true, false⟩ := by
  rfl

theorem asReversedFallsThrough (receiver : ReceiverFacts) :
    plan .asReversed receiver = noRewrite := by
  rfl

end ParserProofs.SequenceTerminalRewrite
