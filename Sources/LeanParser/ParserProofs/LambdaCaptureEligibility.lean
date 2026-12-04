namespace ParserProofs.LambdaCaptureEligibility

inductive Decision where
  | reject
  | capture
  | sameOwnerReceiver
  | enclosingInnerInstance
  | semanticSymbol
  | reifiedToken
  | contractInitialization
  deriving DecidableEq

inductive SymbolKind where
  | missing
  | ordinary
  | reifiedTypeParameter
  deriving DecidableEq

structure ScopeFacts where
  candidate : UInt32
  ownReceiver : UInt32
  firstParameter : UInt32
  lastParameter : UInt32
  hasLocalValue : Bool
  hasDelegateStorage : Bool
  hasOuterReceiver : Bool
  hasActiveReceiver : Bool

def ScopeFacts.excludes (facts : ScopeFacts) : Bool :=
  facts.candidate == facts.ownReceiver ||
    (facts.lastParameter <= facts.candidate && facts.candidate <= facts.firstParameter)

def ScopeFacts.hasBoundCapture (facts : ScopeFacts) : Bool :=
  facts.hasLocalValue || facts.hasDelegateStorage || facts.hasOuterReceiver || facts.hasActiveReceiver

def fromScope (facts : ScopeFacts) : Decision :=
  if facts.excludes then .reject
  else if facts.hasBoundCapture then .capture
  else .sameOwnerReceiver

def fromSameOwnerReceiver (available : Bool) : Decision :=
  if available then .capture else .enclosingInnerInstance

def fromEnclosingInnerInstance (available : Bool) : Decision :=
  if available then .capture else .semanticSymbol

def fromSemanticSymbol : SymbolKind → Decision
  | .missing => .reject
  | .ordinary => .contractInitialization
  | .reifiedTypeParameter => .reifiedToken

theorem ownSymbolStopsBeforeLookups (facts : ScopeFacts) (h : facts.excludes = true) :
    fromScope facts = .reject := by simp [fromScope, h]

theorem liveBindingStopsBeforeOwnerLookups (facts : ScopeFacts)
    (allowed : facts.excludes = false) (bound : facts.hasBoundCapture = true) :
    fromScope facts = .capture := by simp [fromScope, allowed, bound]

theorem availableReceiverStopsBeforeInnerLookup :
    fromSameOwnerReceiver true = .capture := rfl

theorem enclosingFieldStopsBeforeSemanticLookup :
    fromEnclosingInnerInstance true = .capture := rfl

theorem reifiedSymbolUsesOnlyToken :
    fromSemanticSymbol .reifiedTypeParameter = .reifiedToken := rfl

end ParserProofs.LambdaCaptureEligibility
