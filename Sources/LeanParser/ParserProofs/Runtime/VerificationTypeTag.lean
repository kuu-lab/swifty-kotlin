/-
Record-shaped verification type tag decision for the generated word binding.
-/
import ParserProofs.VerificationTypeTag

namespace ParserProofs.Runtime.VerificationTypeTag

structure Input where
  isHandlerSlot : Bool
  uninitializedCell : Option UInt64
  isThis : Bool
  kind : ParserProofs.StackTypeKind

structure Result where
  tag : UInt64
  aux : UInt64

def encodeTag (tag : ParserProofs.VerificationTag) : UInt64 × UInt64 :=
  match tag with
  | .top => (0, 0)
  | .uninitializedThis => (6, 0)
  | .uninitializedAt offset => (8, UInt64.ofNat offset)
  | .intTag => (1, 0)
  | .floatTag => (2, 0)
  | .doubleTag => (3, 0)
  | .longTag => (4, 0)
  | .objectTag => (7, 0)

-- @describe word
def run (input : Input) : Result :=
  let uninitialized := input.uninitializedCell.map UInt64.toNat
  let tag := ParserProofs.verificationTag input.isHandlerSlot uninitialized input.isThis input.kind
  let encoded := encodeTag tag
  ⟨encoded.1, encoded.2⟩

end ParserProofs.Runtime.VerificationTypeTag
