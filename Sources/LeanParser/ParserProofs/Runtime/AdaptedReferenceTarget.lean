/-
Record-shaped adapted reference target and capture selection for the
generated word binding. Every input field is a fact extracted on the Swift
side; the decision itself is the pure `ParserProofs.AdaptedReferenceTarget`
logic.
-/
import ParserProofs.AdaptedReferenceTarget

namespace ParserProofs.Runtime.AdaptedReferenceTarget

open ParserProofs.AdaptedReferenceTarget

structure Input where
  sourcePresent : Bool
  sourceConstructor : Bool
  sourceStatic : Bool
  sourceOwnerInner : Bool
  collectionPresent : Bool
  collectionConstructor : Bool
  collectionStatic : Bool
  collectionOwnerInner : Bool
  collectionSupported : Bool
  foreignPresent : Bool
  foreignConstructor : Bool
  foreignStatic : Bool
  foreignOwnerInner : Bool
  textPresent : Bool
  textConstructor : Bool
  textStatic : Bool
  textOwnerInner : Bool
  hasReference : Bool
  extensionInProgram : Bool
  extensionInImports : Bool
  textExtensionReceiver : Bool
  unbound : Bool

structure Result where
  target : UInt8
  constructor : Bool
  member : Bool
  extensionMember : Bool
  innerConstructor : Bool
  needsBound : Bool
  needsDispatch : Bool
  missingTarget : Bool

def encodeTarget : TargetKind → UInt8
  | .none => 0
  | .source => 1
  | .collectionMap => 2
  | .foreign => 3
  | .text => 4

private def candidate (present isConstructor isStatic ownerIsInner : Bool) : Candidate :=
  ⟨present, isConstructor, isStatic, ownerIsInner⟩

def factsOf (input : Input) : Facts :=
  { source := candidate input.sourcePresent input.sourceConstructor input.sourceStatic input.sourceOwnerInner
    collection := candidate input.collectionPresent input.collectionConstructor input.collectionStatic input.collectionOwnerInner
    collectionSupported := input.collectionSupported
    foreign := candidate input.foreignPresent input.foreignConstructor input.foreignStatic input.foreignOwnerInner
    text := candidate input.textPresent input.textConstructor input.textStatic input.textOwnerInner
    hasReference := input.hasReference
    extensionInProgram := input.extensionInProgram
    extensionInImports := input.extensionInImports
    textExtensionReceiver := input.textExtensionReceiver
    unbound := input.unbound }

-- @describe word
def run (input : Input) : Result :=
  let result := ParserProofs.AdaptedReferenceTarget.plan (factsOf input)
  { target := encodeTarget result.target
    constructor := result.constructor
    member := result.member
    extensionMember := result.extensionMember
    innerConstructor := result.innerConstructor
    needsBound := result.needsBound
    needsDispatch := result.needsDispatch
    missingTarget := result.missingTarget }

end ParserProofs.Runtime.AdaptedReferenceTarget
