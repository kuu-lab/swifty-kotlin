namespace ParserProofs

def sbCallOther : Nat := 0
def sbCallSequenceBuild : Nat := 1
def sbCallIteratorBuild : Nat := 2
def sbCallYield : Nat := 3
def sbCallYieldAll : Nat := 4

def sbActionNone : Nat := 0
def sbActionMarkSequenceBuild : Nat := 1
def sbActionMarkIteratorBuild : Nat := 2
def sbActionYield : Nat := 3
def sbActionYieldAll : Nat := 4

structure SequenceBuilderCallInput where
  callKind : Nat
  argumentCount : Nat
  fqNameCount : Nat
  fqName0 : Nat
  fqName1 : Nat
  fqName2 : Nat
  fqName3 : Nat
  expectedFQName0 : Nat
  expectedFQName1 : Nat
  expectedFQName2 : Nat
  expectedFQName3 : Nat
  isSuspend : Bool
  canBoxYieldValue : Bool
  deriving DecidableEq

structure SequenceBuilderCallPlan where
  action : Nat
  boxYieldValue : Bool
  canThrow : Bool
  deriving DecidableEq

def sequenceScopeOwnerMatches (input : SequenceBuilderCallInput) : Bool :=
  input.fqNameCount == 4
    && input.fqName0 == input.expectedFQName0
    && input.fqName1 == input.expectedFQName1
    && input.fqName2 == input.expectedFQName2
    && input.fqName3 == input.expectedFQName3
    && input.isSuspend

def sequenceBuilderCallPlan (input : SequenceBuilderCallInput) : SequenceBuilderCallPlan :=
  if input.callKind == sbCallSequenceBuild then
    ⟨sbActionMarkSequenceBuild, false, false⟩
  else if input.callKind == sbCallIteratorBuild then
    ⟨sbActionMarkIteratorBuild, false, false⟩
  else if input.callKind == sbCallYield
      && sequenceScopeOwnerMatches input
      && input.argumentCount == 2 then
    ⟨sbActionYield, input.canBoxYieldValue, false⟩
  else if input.callKind == sbCallYieldAll
      && sequenceScopeOwnerMatches input
      && input.argumentCount == 2 then
    ⟨sbActionYieldAll, false, true⟩
  else
    ⟨sbActionNone, false, false⟩

end ParserProofs
