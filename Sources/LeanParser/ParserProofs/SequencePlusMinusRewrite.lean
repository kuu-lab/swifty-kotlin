namespace ParserProofs

inductive SequencePlusMinusOperation where
  | plus
  | plusElement
  | minus
  | minusElement
  deriving DecidableEq, Inhabited

inductive SequencePlusMinusArgument where
  | element
  | sequence
  | list
  | array
  | set
  | map
  deriving DecidableEq, Inhabited

inductive SequencePlusMinusAction where
  | notApplicable
  | plusCollection
  | plusSingleElement
  | plusElement
  | minusElement
  | preserveSourceCall
  deriving DecidableEq, Inhabited

structure SequencePlusMinusPlan where
  action : SequencePlusMinusAction
  tracksSequenceResult : Bool
  deriving DecidableEq, Inhabited

def isRuntimeCollectionArgument (argument : SequencePlusMinusArgument) : Bool :=
  match argument with
  | .sequence | .list | .array => true
  | .element | .set | .map => false

def selectSequencePlusMinusPlan
    (receiverIsTracked : Bool)
    (operation : SequencePlusMinusOperation)
    (argument : SequencePlusMinusArgument)
    (hasResult : Bool) : SequencePlusMinusPlan :=
  let action :=
    if !receiverIsTracked then .notApplicable
    else match operation with
      | .plus =>
          if isRuntimeCollectionArgument argument then .plusCollection
          else if argument == .set then .preserveSourceCall
          else .plusSingleElement
      | .plusElement => .plusElement
      | .minus =>
          if isRuntimeCollectionArgument argument || argument == .set then .preserveSourceCall
          else .minusElement
      | .minusElement => .minusElement
  let tracksSequenceResult := hasResult && (match action with
    | .notApplicable | .preserveSourceCall => false
    | .plusCollection | .plusSingleElement | .plusElement | .minusElement => true)
  { action, tracksSequenceResult }

theorem sequencePlusWithoutReceiverIsNotApplicable
    (operation : SequencePlusMinusOperation)
    (argument : SequencePlusMinusArgument)
    (hasResult : Bool) :
    (selectSequencePlusMinusPlan false operation argument hasResult).action = .notApplicable := by
  cases operation <;> cases argument <;> cases hasResult <;>
    simp [selectSequencePlusMinusPlan, isRuntimeCollectionArgument]

theorem sequencePlusSetPreservesSourceCall (hasResult : Bool) :
    (selectSequencePlusMinusPlan true .plus .set hasResult).action = .preserveSourceCall := rfl

theorem sequenceMinusSetPreservesSourceCall (hasResult : Bool) :
    (selectSequencePlusMinusPlan true .minus .set hasResult).action = .preserveSourceCall := rfl

theorem sequencePlusMapUsesSingleElement (hasResult : Bool) :
    (selectSequencePlusMinusPlan true .plus .map hasResult).action = .plusSingleElement := rfl

theorem sequenceMinusMapUsesSingleElement (hasResult : Bool) :
    (selectSequencePlusMinusPlan true .minus .map hasResult).action = .minusElement := rfl

theorem explicitElementOperationsStayElements (argument : SequencePlusMinusArgument) (hasResult : Bool) :
    (selectSequencePlusMinusPlan true .plusElement argument hasResult).action = .plusElement ∧
    (selectSequencePlusMinusPlan true .minusElement argument hasResult).action = .minusElement := by
  cases argument <;> cases hasResult <;> simp [selectSequencePlusMinusPlan, isRuntimeCollectionArgument]

theorem preservedSourceCallDoesNotTrackResult (operation : SequencePlusMinusOperation) (argument : SequencePlusMinusArgument) :
    (selectSequencePlusMinusPlan true operation argument true).action = .preserveSourceCall →
    !(selectSequencePlusMinusPlan true operation argument true).tracksSequenceResult := by
  cases operation <;> cases argument <;>
    simp [selectSequencePlusMinusPlan, isRuntimeCollectionArgument]

end ParserProofs
