import ParserProofs.IterationResolutionPlans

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

-- @describe scalar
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
