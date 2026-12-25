import ParserProofs.IterationResolutionPlans

section


namespace ParserProofs.Runtime.CustomIteratorSelection

open ParserProofs.CustomIteratorSelection

structure ScanInput where
  bytes : ByteArray
  search : Search

structure ScanResult where
  decision : UInt64

private def decodeCandidate (bits : UInt8) : Candidate :=
  ⟨bits &&& 1 != 0, bits &&& 2 != 0, bits &&& 4 != 0, bits &&& 8 != 0,
    bits &&& 16 != 0, bits &&& 32 != 0, bits &&& 64 != 0⟩

-- @describe word ParserProofs.Runtime.CustomIteratorSelection.run
def run (input : ScanInput) : ScanResult :=
  match select input.search (input.bytes.toList.map decodeCandidate) with
  | .searchBundled => ⟨0⟩
  | .exhausted => ⟨1⟩
  | .candidate index => ⟨UInt64.ofNat (index + 2)⟩

end ParserProofs.Runtime.CustomIteratorSelection

end

section


namespace ParserProofs.Runtime.IteratorBridgePlan

open ParserProofs.IteratorBridgePlan

structure Input where
  callee : UInt8
  ulongRange : UInt8
  uintType : UInt8
  list : UInt8
  set : UInt8
  map : UInt8
  ulongRangeIterator : UInt8
  listIterator : UInt8
  mapIterator : UInt8
  builder : UInt8

structure Result where
  action : UInt8
  resultKind : UInt8
  thrownChannel : UInt8

private def decodeCallee : UInt8 → Option Callee
  | 0 => some .listIterator
  | 1 => some .rangeIterator
  | 2 => some .rangeHasNext
  | 3 => some .iteratorHasNext
  | 4 => some .rangeNext
  | 5 => some .iteratorNext
  | 6 => some .listIteratorMember
  | 7 => some .iteratorMember
  | _ => none

private def encodeAction : Action → UInt8
  | .unchanged => 0
  | .copyReceiver => 1
  | .listIterator => 2
  | .mapIterator => 3
  | .ulongRangeIterator => 4
  | .uintRangeIterator => 5
  | .listHasNext => 6
  | .mapHasNext => 7
  | .ulongRangeHasNext => 8
  | .builderHasNext => 9
  | .listNext => 10
  | .mapNext => 11
  | .ulongRangeNext => 12
  | .builderNext => 13
  | .iteratorNext => 14

private def encodeKind : IteratorKind → UInt8
  | .none => 0
  | .list => 1
  | .map => 2
  | .ulongRange => 3
  | .builder => 4

private def encodeThrownChannel : ThrownChannel → UInt8
  | .discard => 0
  | .keepSlot => 1
  | .preserve => 2

-- @describe scalar ParserProofs.Runtime.IteratorBridgePlan.run
def run (input : Input) : Result :=
  let receiver : Receiver := {
    ulongRange := input.ulongRange != 0
    uintType := input.uintType != 0
    list := input.list != 0
    set := input.set != 0
    map := input.map != 0
    ulongRangeIterator := input.ulongRangeIterator != 0
    listIterator := input.listIterator != 0
    mapIterator := input.mapIterator != 0
    builder := input.builder != 0
  }
  let decision := (decodeCallee input.callee).elim {} (fun callee => plan callee receiver)
  ⟨encodeAction decision.action, encodeKind decision.resultKind, encodeThrownChannel decision.thrownChannel⟩

end ParserProofs.Runtime.IteratorBridgePlan

end

section


namespace ParserProofs.Runtime.LoopIteratorReceiver

structure Input where
  resolvedCall : UInt8
  directIterator : UInt8
  identityExtension : UInt8

structure Result where
  receiver : UInt8

-- @describe scalar ParserProofs.Runtime.LoopIteratorReceiver.run
def run (input : Input) : Result :=
  match ParserProofs.LoopOperatorResolution.iteratorReceiver
    (input.resolvedCall != 0) (input.directIterator != 0) (input.identityExtension != 0) with
  | .callResult => ⟨0⟩
  | .receiverItself => ⟨1⟩
  | .missing => ⟨2⟩

end ParserProofs.Runtime.LoopIteratorReceiver

end

section


namespace ParserProofs.Runtime.LoopOperatorEligibility

structure Input where
  memberExtension : UInt8
  expectedMemberExtension : UInt8
  isOperator : UInt8
  zeroParameters : UInt8
  synthetic : UInt8
  sourceBacked : UInt8
  excludeUnbackedSynthetic : UInt8

structure Result where
  eligible : UInt8

-- @describe scalar ParserProofs.Runtime.LoopOperatorEligibility.run
def run (input : Input) : Result :=
  ⟨if ParserProofs.LoopOperatorResolution.eligible
    (input.memberExtension != 0) (input.expectedMemberExtension != 0)
    (input.isOperator != 0) (input.zeroParameters != 0) (input.synthetic != 0)
    (input.sourceBacked != 0) (input.excludeUnbackedSynthetic != 0) then 1 else 0⟩

end ParserProofs.Runtime.LoopOperatorEligibility

end

section


namespace ParserProofs.Runtime.LoopOperatorLookup

open ParserProofs.LoopOperatorResolution

structure Input where
  step : UInt8
  outcome : UInt8

structure Result where
  nextStep : UInt8

private def decodeStep : UInt8 → Option LookupStep
  | 0 => some .direct
  | 1 => some .memberExtension
  | 2 => some .scopedExtension
  | _ => none

private def decodeOutcome : UInt8 → Option LookupOutcome
  | 0 => some .noCandidates
  | 1 => some .unresolvedCall
  | 2 => some .resolvedCall
  | 3 => some .receiversExhausted
  | _ => none

private def encodeStep : LookupStep → UInt8
  | .direct => 0
  | .memberExtension => 1
  | .scopedExtension => 2
  | .accept => 3
  | .stop => 4

-- @describe scalar ParserProofs.Runtime.LoopOperatorLookup.run
def run (input : Input) : Result :=
  match decodeStep input.step, decodeOutcome input.outcome with
  | some step, some outcome => ⟨encodeStep (nextLookup step outcome)⟩
  | _, _ => ⟨255⟩

end ParserProofs.Runtime.LoopOperatorLookup

end
