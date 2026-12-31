import Init.Data.List.Find

/-! Loop operator resolution and iterator selection/bridge plans. -/

section
namespace ParserProofs.LoopOperatorResolution

def eligible (memberExtension expectedMemberExtension isOperator zeroParameters
    synthetic sourceBacked excludeUnbackedSynthetic : Bool) : Bool :=
  memberExtension == expectedMemberExtension && isOperator && zeroParameters &&
    (!synthetic || !excludeUnbackedSynthetic || sourceBacked)

inductive LookupStep where
  | direct
  | memberExtension
  | scopedExtension
  | accept
  | stop
  deriving DecidableEq

inductive LookupOutcome where
  | noCandidates
  | unresolvedCall
  | resolvedCall
  | receiversExhausted

def nextLookup (step : LookupStep) (outcome : LookupOutcome) : LookupStep :=
  match step, outcome with
  | .direct, .noCandidates => .memberExtension
  | .direct, .receiversExhausted => .stop
  | .direct, _ => .accept
  | .memberExtension, .resolvedCall => .accept
  | .memberExtension, .receiversExhausted => .scopedExtension
  | .memberExtension, _ => .memberExtension
  | .scopedExtension, .unresolvedCall | .scopedExtension, .resolvedCall => .accept
  | _, _ => .stop

inductive IteratorReceiver where
  | callResult
  | receiverItself
  | missing
  deriving DecidableEq

def iteratorReceiver (resolvedCall directIterator identityExtension : Bool) : IteratorReceiver :=
  if directIterator && (!resolvedCall || identityExtension) then .receiverItself
  else if resolvedCall then .callResult
  else .missing

theorem rejectsWrongOwner (isOperator zeroParameters synthetic sourceBacked exclude : Bool) :
    eligible true false isOperator zeroParameters synthetic sourceBacked exclude = false ∧
    eligible false true isOperator zeroParameters synthetic sourceBacked exclude = false := by
  simp [eligible]

theorem rejectsNonzeroArity (owner expectedOwner synthetic sourceBacked exclude : Bool) :
    eligible owner expectedOwner true false synthetic sourceBacked exclude = false := by
  cases owner <;> cases expectedOwner <;> simp [eligible]

theorem syntheticSourcePolicy (owner : Bool) :
    eligible owner owner true true true false true = false ∧
    eligible owner owner true true true true true = true ∧
    eligible owner owner true true true false false = true := by
  cases owner <;> decide

theorem lookupPrecedence :
    nextLookup .direct .resolvedCall = .accept ∧
    nextLookup .direct .unresolvedCall = .accept ∧
    nextLookup .direct .noCandidates = .memberExtension ∧
    nextLookup .memberExtension .noCandidates = .memberExtension ∧
    nextLookup .memberExtension .unresolvedCall = .memberExtension ∧
    nextLookup .memberExtension .resolvedCall = .accept ∧
    nextLookup .memberExtension .receiversExhausted = .scopedExtension ∧
    nextLookup .scopedExtension .noCandidates = .stop ∧
    nextLookup .scopedExtension .unresolvedCall = .accept ∧
    nextLookup .scopedExtension .resolvedCall = .accept := by decide

theorem directIteratorRetainsCustomCall (identity : Bool) :
    iteratorReceiver true true identity = (if identity then .receiverItself else .callResult) := by
  cases identity <;> decide

theorem iteratorWithoutCall (direct : Bool) (identity : Bool) :
    iteratorReceiver false direct identity = (if direct then .receiverItself else .missing) := by
  cases direct <;> simp [iteratorReceiver]

end ParserProofs.LoopOperatorResolution
end

section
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
  | builderNext -- Reserved wire action 13; current plans use iteratorNext.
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
      -- Both tracked builder routes use the checked generic iterator entry.
      -- The legacy one-argument builder entry cannot deliver the thrown result.
      { action := .iteratorNext, thrownChannel := .preserve }
    else {}
  | .listIteratorMember => if receiver.list then listIteratorPlan else {}
  | .iteratorMember => if receiver.list || receiver.set then listIteratorPlan else {}

theorem builder_iterator_next_preserves_thrown_channel (receiver : Receiver)
    (isBuilder : receiver.builder = true)
    (notList : receiver.listIterator = false) (notMap : receiver.mapIterator = false) :
    plan .iteratorNext receiver = { action := .iteratorNext, thrownChannel := .preserve } := by
  simp [plan, isBuilder, notList, notMap]

theorem builder_range_next_preserves_thrown_channel :
    plan .rangeNext { builder := true } =
      { action := .iteratorNext, thrownChannel := .preserve } := rfl

theorem ulong_range_has_precedence (receiver : Receiver) (isULongRange : receiver.ulongRange = true) :
    plan .rangeIterator receiver = { action := .ulongRangeIterator, resultKind := .ulongRange } := by
  simp [plan, isULongRange]

end ParserProofs.IteratorBridgePlan
end

section
namespace ParserProofs.CustomIteratorSelection

structure Candidate where
  hasSymbol : Bool
  hasNoParameters : Bool
  isOperator : Bool
  isSynthetic : Bool
  isSourceBacked : Bool
  isFunction : Bool
  hasExtensionReceiver : Bool

inductive Search where
  | iteratorMember
  | hasNextMember
  | nextMember
  | bundledExtension
  deriving DecidableEq

inductive Decision where
  | candidate (index : Nat)
  | searchBundled
  | exhausted
  deriving DecidableEq

def eligible (search : Search) (candidate : Candidate) : Bool :=
  candidate.hasSymbol && candidate.hasNoParameters &&
    match search with
    | .iteratorMember =>
      candidate.isOperator && (!candidate.isSynthetic || candidate.isSourceBacked)
    | .hasNextMember | .nextMember => true
    | .bundledExtension =>
      candidate.isOperator && (!candidate.isSynthetic || candidate.isSourceBacked) &&
        candidate.isFunction && candidate.hasExtensionReceiver

def select (search : Search) (candidates : List Candidate) : Decision :=
  match candidates.findIdx? (eligible search) with
  | some index => .candidate index
  | none =>
    match search with
    | .bundledExtension => .exhausted
    | _ => .searchBundled

theorem select_candidate_iff (search : Search) (candidates : List Candidate) (index : Nat) :
    select search candidates = .candidate index ↔
      ∃ h : index < candidates.length,
        eligible search candidates[index] = true ∧
        ∀ j (hj : j < index), eligible search (candidates[j]'(Nat.lt_trans hj h)) = false := by
  have decision : select search candidates = .candidate index ↔
      candidates.findIdx? (eligible search) = some index := by
    cases found : candidates.findIdx? (eligible search) with
    | none => cases search <;> simp [select, found]
    | some selected => simp [select, found]
  simpa only [Bool.not_eq_true] using decision.trans List.findIdx?_eq_some_iff_getElem

theorem select_bundled_iff (search : Search) (candidates : List Candidate) :
    select search candidates = .searchBundled ↔
      search ≠ .bundledExtension ∧
        ∀ candidate ∈ candidates, eligible search candidate = false := by
  rw [← List.findIdx?_eq_none_iff]
  unfold select
  split
  · simp_all
  · cases search <;> simp_all

end ParserProofs.CustomIteratorSelection
end
