/-
Record-shaped verification type tag decision for the generated word binding.
-/
import ParserProofs.VerificationTypeTag

namespace ParserProofs.Runtime.VerificationTypeTag

structure Input where
  isHandlerSlot : UInt8
  uninitializedCell : UInt64
  isThis : UInt8
  kindCell : UInt64

structure Result where
  tag : UInt64
  aux : UInt64

def decodeKind (cell : UInt64) : ParserProofs.StackTypeKind :=
  match cell with
  | 0 => .intLike
  | 1 => .floatLike
  | 2 => .doubleLike
  | 3 => .longLike
  | _ => .referenceLike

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
  let uninitialized := if input.uninitializedCell == (18446744073709551615 : UInt64) then none else some input.uninitializedCell.toNat
  let tag := ParserProofs.verificationTag (input.isHandlerSlot != 0) uninitialized (input.isThis != 0) (decodeKind input.kindCell)
  let encoded := encodeTag tag
  ⟨encoded.1, encoded.2⟩

end ParserProofs.Runtime.VerificationTypeTag
