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
