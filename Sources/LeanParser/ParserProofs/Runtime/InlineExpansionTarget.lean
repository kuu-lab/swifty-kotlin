namespace ParserProofs.Runtime.InlineExpansionTarget

structure Input where
  hasExplicitSymbol : UInt8
  hasExplicitBody : UInt8
  hasExplicitDescriptor : UInt8
  nameCandidateCount : UInt64
  hasNamedBody : UInt8
  hasNamedDescriptor : UInt8

inductive Decision where
  | missing
  | explicitBody
  | explicitDescriptor
  | namedBody
  | namedDescriptor
  deriving DecidableEq

@[inline] def select (input : Input) : Decision :=
  if input.hasExplicitSymbol != 0 then
    if input.hasExplicitBody != 0 then .explicitBody
    else if input.hasExplicitDescriptor != 0 then .explicitDescriptor
    else .missing
  else if input.nameCandidateCount == 1 then
    if input.hasNamedBody != 0 then .namedBody
    else if input.hasNamedDescriptor != 0 then .namedDescriptor
    else .missing
  else .missing

theorem explicitSymbolBindsOnlyToItself (input : Input)
    (explicit : input.hasExplicitSymbol ≠ 0) :
    select input =
      if input.hasExplicitBody ≠ 0 then .explicitBody
      else if input.hasExplicitDescriptor ≠ 0 then .explicitDescriptor
      else .missing := by
  simp [select, explicit]

theorem absentOrAmbiguousNameDoesNotBind (input : Input)
    (unknown : input.hasExplicitSymbol = 0) (notUnique : input.nameCandidateCount ≠ 1) :
    select input = .missing := by
  simp [select, unknown, notUnique]

theorem uniqueNamePrefersAnAvailableBody (input : Input)
    (unknown : input.hasExplicitSymbol = 0) (unique : input.nameCandidateCount = 1)
    (body : input.hasNamedBody ≠ 0) :
    select input = .namedBody := by
  simp [select, unknown, unique, body]

structure Result where
  decision : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨match select input with
    | .missing => 0
    | .explicitBody => 1
    | .explicitDescriptor => 2
    | .namedBody => 3
    | .namedDescriptor => 4⟩

end ParserProofs.Runtime.InlineExpansionTarget
