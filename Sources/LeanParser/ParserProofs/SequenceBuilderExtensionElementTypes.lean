namespace ParserProofs.SequenceBuilderExtensionElementTypes

inductive CallSyntax where
  | unqualified
  | memberCall
  | safeMemberCall
  deriving DecidableEq, Repr

inductive CandidateKind where
  | none
  | scopeExtension
  | memberExtension
  deriving DecidableEq, Repr

inductive TypeProjection where
  | none
  | invariant
  | inProjection
  | outProjection
  | star
  deriving DecidableEq, Repr

structure CallFacts where
  callSyntax : CallSyntax
  explicitReceiver : Option Nat
  candidate : CandidateKind
  expressionTypeIsValid : Bool
  signatureHasReceiver : Bool
  implicitExtensionReceiver : Option Nat
  outerReceiver : Option Nat
  receiverIsSequenceScope : Bool
  projection : TypeProjection
  projectedType : Nat
  deriving DecidableEq, Repr

inductive Event where
  | enterLambda (receiver : Option Nat)
  | exitLambda
  | call (facts : CallFacts)
  deriving DecidableEq, Repr

def callUsesBuilder (builder active : Nat) (call : CallFacts) : Bool :=
  match call.callSyntax with
  | .unqualified =>
    match call.implicitExtensionReceiver with
    | some receiver => receiver == builder
    | none =>
      match call.candidate with
      | .memberExtension => active == builder
      | _ =>
        match call.outerReceiver with
        | some receiver => receiver == builder
        | none => active == builder
  | .memberCall | .safeMemberCall => call.explicitReceiver == some builder

def projectedElementType (projection : TypeProjection) (type : Nat) : Option Nat :=
  match projection with
  | .invariant | .inProjection | .outProjection => some type
  | .none | .star => none

def selectElementType (builder active : Nat) (call : CallFacts) : Option Nat :=
  if callUsesBuilder builder active call
      && call.candidate != .none
      && call.expressionTypeIsValid
      && call.signatureHasReceiver
      && call.receiverIsSequenceScope then
    projectedElementType call.projection call.projectedType
  else
    none

def collectElementTypes (builder : Nat) : List Event → Nat → List Nat → List Nat
  | [], _, _ => []
  | Event.enterLambda receiver :: rest, active, stack =>
    collectElementTypes builder rest (receiver.getD active) (active :: stack)
  | Event.exitLambda :: rest, active, stack =>
    match stack with
    | [] => collectElementTypes builder rest active []
    | parent :: parents => collectElementTypes builder rest parent parents
  | Event.call facts :: rest, active, stack =>
    match selectElementType builder active facts with
    | some type => type :: collectElementTypes builder rest active stack
    | none => collectElementTypes builder rest active stack

def sequenceBuilderElementTypes (builder : Nat) (events : List Event) : List Nat :=
  collectElementTypes builder events builder []

def optionFromFields (present value : Nat) : Option Nat :=
  if present == 0 then none else some value

def decodeCallSyntax : Nat → Option CallSyntax
  | 0 => some .unqualified
  | 1 => some .memberCall
  | 2 => some .safeMemberCall
  | _ => none

def decodeCandidateKind : Nat → Option CandidateKind
  | 0 => some .none
  | 1 => some .scopeExtension
  | 2 => some .memberExtension
  | _ => none

def decodeProjection : Nat → Option TypeProjection
  | 0 => some .none
  | 1 => some .invariant
  | 2 => some .inProjection
  | 3 => some .outProjection
  | 4 => some .star
  | _ => none

def decodeEvents : List Nat → Option (List Event)
  | [] => some []
  | 0 :: hasReceiver :: receiver :: rest => do
    let remaining ← decodeEvents rest
    pure (Event.enterLambda (optionFromFields hasReceiver receiver) :: remaining)
  | 1 :: rest => do
    let remaining ← decodeEvents rest
    pure (Event.exitLambda :: remaining)
  | 2 :: syntaxCode :: explicitPresent :: explicitReceiver :: candidateCode :: typeValid :: signatureHasReceiver
      :: implicitPresent :: implicitReceiver :: outerPresent :: outerReceiver :: scopeMatch :: projectionCode
      :: projectedType :: rest => do
    let callSyntax ← decodeCallSyntax syntaxCode
    let candidate ← decodeCandidateKind candidateCode
    let projection ← decodeProjection projectionCode
    let remaining ← decodeEvents rest
    let facts : CallFacts := {
      callSyntax := callSyntax
      explicitReceiver := optionFromFields explicitPresent explicitReceiver
      candidate := candidate
      expressionTypeIsValid := typeValid != 0
      signatureHasReceiver := signatureHasReceiver != 0
      implicitExtensionReceiver := optionFromFields implicitPresent implicitReceiver
      outerReceiver := optionFromFields outerPresent outerReceiver
      receiverIsSequenceScope := scopeMatch != 0
      projection := projection
      projectedType := projectedType
    }
    pure (Event.call facts :: remaining)
  | _ => none

end ParserProofs.SequenceBuilderExtensionElementTypes
