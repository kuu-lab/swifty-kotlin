namespace ParserProofs.IteratorBridgePlan

inductive Callee where
  | listIterator
  | rangeIterator
  | rangeHasNext
  | iteratorHasNext
  | rangeNext
  | iteratorNext
  | listIteratorMember
  | iteratorMember
  deriving DecidableEq

structure Receiver where
  ulongRange : Bool := false
  uintType : Bool := false
  list : Bool := false
  set : Bool := false
  map : Bool := false
  ulongRangeIterator : Bool := false
  listIterator : Bool := false
  mapIterator : Bool := false
  builder : Bool := false

inductive Action where
  | unchanged
  | copyReceiver
  | listIterator
  | mapIterator
  | ulongRangeIterator
  | uintRangeIterator
  | listHasNext
  | mapHasNext
  | ulongRangeHasNext
  | builderHasNext
  | listNext
  | mapNext
  | ulongRangeNext
  | builderNext
  | iteratorNext
  deriving DecidableEq

inductive IteratorKind where
  | none
  | list
  | map
  | ulongRange
  | builder
  deriving DecidableEq

inductive ThrownChannel where
  | discard
  | keepSlot
  | preserve
  deriving DecidableEq

structure Plan where
  action : Action := .unchanged
  resultKind : IteratorKind := .none
  thrownChannel : ThrownChannel := .discard
  deriving DecidableEq

private def listIteratorPlan : Plan :=
  { action := .listIterator, resultKind := .list, thrownChannel := .keepSlot }

def plan (callee : Callee) (receiver : Receiver) : Plan :=
  match callee with
  | .listIterator => listIteratorPlan
  | .rangeIterator =>
    if receiver.ulongRange then { action := .ulongRangeIterator, resultKind := .ulongRange }
    else if receiver.uintType then { action := .uintRangeIterator }
    else if receiver.list || receiver.set then listIteratorPlan
    else if receiver.map then { action := .mapIterator, resultKind := .map }
    else if receiver.builder then { action := .copyReceiver, resultKind := .builder }
    else {}
  | .rangeHasNext | .iteratorHasNext =>
    if callee == .rangeHasNext && receiver.ulongRangeIterator then { action := .ulongRangeHasNext }
    else if receiver.listIterator then { action := .listHasNext }
    else if receiver.mapIterator then { action := .mapHasNext }
    else if receiver.builder then { action := .builderHasNext, thrownChannel := .preserve }
    else {}
  | .rangeNext | .iteratorNext =>
    if callee == .rangeNext && receiver.ulongRangeIterator then { action := .ulongRangeNext }
    else if receiver.listIterator then { action := .listNext, thrownChannel := .preserve }
    else if receiver.mapIterator then { action := .mapNext, thrownChannel := .preserve }
    else if receiver.builder then
      -- The generic entry accepts outThrown. The one-argument builder entry would leave
      -- the rethrow tail without a defined slot and turn exhaustion into a panic.
      if callee == .iteratorNext then { action := .iteratorNext, thrownChannel := .preserve }
      else { action := .builderNext }
    else {}
  | .listIteratorMember => if receiver.list then listIteratorPlan else {}
  | .iteratorMember => if receiver.list || receiver.set then listIteratorPlan else {}

theorem builder_iterator_next_preserves_thrown_channel (receiver : Receiver)
    (isBuilder : receiver.builder = true)
    (notList : receiver.listIterator = false) (notMap : receiver.mapIterator = false) :
    plan .iteratorNext receiver = { action := .iteratorNext, thrownChannel := .preserve } := by
  simp [plan, isBuilder, notList, notMap]

theorem builder_range_next_discards_thrown_channel :
    plan .rangeNext { builder := true } = { action := .builderNext } := rfl

theorem ulong_range_has_precedence (receiver : Receiver) (isULongRange : receiver.ulongRange = true) :
    plan .rangeIterator receiver = { action := .ulongRangeIterator, resultKind := .ulongRange } := by
  simp [plan, isULongRange]

end ParserProofs.IteratorBridgePlan
