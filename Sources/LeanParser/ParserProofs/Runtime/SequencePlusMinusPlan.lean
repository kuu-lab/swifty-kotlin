import ParserProofs.SequencePlusMinusRewrite

namespace ParserProofs.Runtime.SequencePlusMinusPlan

structure DecisionInput where
  operation : UInt8
  receiverIsTracked : UInt8
  argument : UInt8
  hasResult : UInt8

structure DecisionResult where
  action : UInt8
  tracksSequenceResult : UInt8

def operationFromTag (tag : UInt8) : Option ParserProofs.SequencePlusMinusOperation :=
  if tag == 0 then some .plus
  else if tag == 1 then some .plusElement
  else if tag == 2 then some .minus
  else if tag == 3 then some .minusElement
  else none

def argumentFromTag (tag : UInt8) : Option ParserProofs.SequencePlusMinusArgument :=
  if tag == 0 then some .element
  else if tag == 1 then some .sequence
  else if tag == 2 then some .list
  else if tag == 3 then some .array
  else if tag == 4 then some .set
  else if tag == 5 then some .map
  else none

def actionTag (action : ParserProofs.SequencePlusMinusAction) : UInt8 :=
  match action with
  | .notApplicable => 0
  | .plusCollection => 1
  | .plusSingleElement => 2
  | .plusElement => 3
  | .minusElement => 4
  | .preserveSourceCall => 5

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  let plan := match operationFromTag input.operation, argumentFromTag input.argument with
    | some operation, some argument =>
        ParserProofs.selectSequencePlusMinusPlan
          (input.receiverIsTracked != 0) operation argument (input.hasResult != 0)
    | _, _ => { action := .notApplicable, tracksSequenceResult := false }
  {
    action := actionTag plan.action
    tracksSequenceResult := if plan.tracksSequenceResult then 1 else 0
  }

end ParserProofs.Runtime.SequencePlusMinusPlan
