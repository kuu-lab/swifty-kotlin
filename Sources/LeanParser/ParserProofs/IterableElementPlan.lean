set_option warningAsError true

namespace ParserProofs.IterableElementPlan

private def utf8 (text : String) : List UInt8 := text.toUTF8.toList

/-- The Iterable element-access family recognized by the collection fast path. -/
inductive CalleeKind where
  | elementAt
  | elementAtOrElse
  | elementAtOrNull
  | other
  deriving DecidableEq

/-- The only non-trivial callback type shape in this family. Swift owns the
    type-system nodes for `Int` and the receiver element type; Lean selects
    which shape, if any, the callee requires. -/
inductive DefaultLambdaShape where
  | none
  | intToElement
  deriving DecidableEq

/-- Source overloads are attempted in declaration-family order. -/
inductive SourceBindPolicy where
  | none
  | listThenIterable
  deriving DecidableEq

structure ReceiverFacts where
  isSequenceReceiver : Bool
  isCollectionReceiver : Bool
  isIterableReceiver : Bool
  argumentCount : Nat
  safeCall : Bool

structure Plan where
  applies : Bool
  arityAccepted : Bool
  expectedArgumentCount : Nat
  defaultLambdaShape : DefaultLambdaShape
  nullableElementResult : Bool
  wrapResultForSafeCall : Bool
  sourceBindPolicy : SourceBindPolicy
  unmarkHOFArgumentsAfterBind : Bool

def calleeKind (bytes : List UInt8) : CalleeKind :=
  if bytes == utf8 "elementAt" then .elementAt
  else if bytes == utf8 "elementAtOrElse" then .elementAtOrElse
  else if bytes == utf8 "elementAtOrNull" then .elementAtOrNull
  else .other

def isFamilyCallee : CalleeKind → Bool
  | .elementAt | .elementAtOrElse | .elementAtOrNull => true
  | .other => false

def receiverEligible (facts : ReceiverFacts) : Bool :=
  !facts.isSequenceReceiver && (facts.isCollectionReceiver || facts.isIterableReceiver)

def expectedArgumentCount : CalleeKind → Nat
  | .elementAtOrElse => 2
  | .elementAt | .elementAtOrNull => 1
  | .other => 0

def defaultLambdaShape : CalleeKind → DefaultLambdaShape
  | .elementAtOrElse => .intToElement
  | _ => .none

def nullableElementResult (kind : CalleeKind) : Bool :=
  match kind with
  | .elementAtOrNull => true
  | _ => false

def selectPlan (kind : CalleeKind) (facts : ReceiverFacts) : Plan :=
  let applies := isFamilyCallee kind && receiverEligible facts
  {
    applies := applies
    arityAccepted := applies && facts.argumentCount == expectedArgumentCount kind
    expectedArgumentCount := expectedArgumentCount kind
    defaultLambdaShape := defaultLambdaShape kind
    nullableElementResult := nullableElementResult kind
    wrapResultForSafeCall := applies && facts.safeCall
    sourceBindPolicy := if applies then .listThenIterable else .none
    unmarkHOFArgumentsAfterBind := applies
  }

theorem exact_family_spellings_are_recognized_instance :
    calleeKind (utf8 "elementAt") = .elementAt ∧
      calleeKind (utf8 "elementAtOrElse") = .elementAtOrElse ∧
      calleeKind (utf8 "elementAtOrNull") = .elementAtOrNull ∧
      calleeKind (utf8 "elementAtOr") = .other ∧
      calleeKind (utf8 "first") = .other := by
  native_decide

theorem applies_iff_family_and_receiver_eligible (kind : CalleeKind) (facts : ReceiverFacts) :
    (selectPlan kind facts).applies = true ↔
      isFamilyCallee kind = true ∧ receiverEligible facts = true := by
  simp [selectPlan, Bool.and_eq_true]

theorem receiver_eligibility_excludes_sequence_and_requires_collection_or_iterable
    (facts : ReceiverFacts) :
    receiverEligible facts = true ↔
      facts.isSequenceReceiver = false ∧
        (facts.isCollectionReceiver = true ∨ facts.isIterableReceiver = true) := by
  cases facts with
  | mk sequence collection iterable argumentCount safeCall =>
      cases sequence <;> cases collection <;> cases iterable <;> simp [receiverEligible]

theorem family_arities_instance :
    expectedArgumentCount .elementAt = 1 ∧
      expectedArgumentCount .elementAtOrElse = 2 ∧
      expectedArgumentCount .elementAtOrNull = 1 ∧
      expectedArgumentCount .other = 0 := by
  native_decide

theorem arity_acceptance_requires_applicable_exact_count (kind : CalleeKind) (facts : ReceiverFacts) :
    (selectPlan kind facts).arityAccepted = true ↔
      (selectPlan kind facts).applies = true ∧
        facts.argumentCount = expectedArgumentCount kind := by
  simp [selectPlan, Bool.and_eq_true, beq_iff_eq]

theorem int_to_element_default_only_for_or_else (kind : CalleeKind) :
    defaultLambdaShape kind = .intToElement ↔ kind = .elementAtOrElse := by
  cases kind <;> simp [defaultLambdaShape]

theorem nullable_element_result_only_for_or_null (kind : CalleeKind) :
    nullableElementResult kind = true ↔ kind = .elementAtOrNull := by
  cases kind <;> simp [nullableElementResult]

theorem safe_call_wraps_only_applicable_calls (kind : CalleeKind) (facts : ReceiverFacts) :
    (selectPlan kind facts).wrapResultForSafeCall = true ↔
      (selectPlan kind facts).applies = true ∧ facts.safeCall = true := by
  simp [selectPlan, Bool.and_eq_true]

theorem source_policy_is_list_then_iterable_exactly_when_applicable
    (kind : CalleeKind) (facts : ReceiverFacts) :
    (selectPlan kind facts).sourceBindPolicy = .listThenIterable ↔
      (selectPlan kind facts).applies = true := by
  by_cases applies : isFamilyCallee kind && receiverEligible facts <;> simp [selectPlan, applies]

theorem hof_unmarking_follows_applicability (kind : CalleeKind) (facts : ReceiverFacts) :
    (selectPlan kind facts).unmarkHOFArgumentsAfterBind = true ↔
      (selectPlan kind facts).applies = true := by
  simp [selectPlan]

end ParserProofs.IterableElementPlan
