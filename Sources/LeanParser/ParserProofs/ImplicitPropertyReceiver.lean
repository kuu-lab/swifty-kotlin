set_option warningAsError true

namespace ParserProofs.ImplicitPropertyReceiver

inductive Candidate where
  | backingFieldOwner
  | extensionReceiver
  | nominalOwner
  | capturedOwner
  | capturedSubtype
  | objectLiteralCapture
  | inheritedCompanion
  | activeReceiver
  deriving DecidableEq

def precedence : List Candidate :=
  [.backingFieldOwner, .extensionReceiver, .nominalOwner, .capturedOwner, .capturedSubtype,
    .objectLiteralCapture, .inheritedCompanion, .activeReceiver]

def select [Monad m] (available : Candidate → m Bool) : m (Option Candidate) :=
  precedence.findM? available

theorem backingFieldOwnerStopsLookup (other : Candidate → Bool) :
    (select (m := StateM (List Candidate)) fun candidate => do
      modify (· ++ [candidate])
      return match candidate with
        | .backingFieldOwner => true
        | candidate => other candidate).run [] =
      (some .backingFieldOwner, [.backingFieldOwner]) := by
  rfl

end ParserProofs.ImplicitPropertyReceiver
