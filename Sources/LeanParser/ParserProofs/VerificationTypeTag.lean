namespace ParserProofs

inductive VerificationTag where
  | top
  | uninitializedThis
  | uninitializedAt (offset : Nat)
  | intTag
  | floatTag
  | doubleTag
  | longTag
  | objectTag
  deriving DecidableEq, Repr

inductive StackTypeKind where
  | intLike
  | floatLike
  | doubleLike
  | longLike
  | referenceLike
  deriving DecidableEq, Repr

def verificationTag (isHandlerSlot : Bool) (uninitialized : Option Nat) (isThis : Bool) (kind : StackTypeKind) : VerificationTag :=
  if isHandlerSlot then .top
  else match uninitialized with
    | some offset => if isThis then .uninitializedThis else .uninitializedAt offset
    | none =>
      match kind with
      | .intLike => .intTag
      | .floatLike => .floatTag
      | .doubleLike => .doubleTag
      | .longLike => .longTag
      | .referenceLike => .objectTag

theorem uninitialized_never_typed (isHandlerSlot : Bool) (offset : Nat) (isThis : Bool) (kind : StackTypeKind) :
    verificationTag isHandlerSlot (some offset) isThis kind = .top
    ∨ verificationTag isHandlerSlot (some offset) isThis kind = .uninitializedThis
    ∨ ∃ off, verificationTag isHandlerSlot (some offset) isThis kind = .uninitializedAt off := by
  unfold verificationTag
  cases isHandlerSlot <;> cases isThis <;> simp

theorem handler_slot_is_top (uninitialized : Option Nat) (isThis : Bool) (kind : StackTypeKind) :
    verificationTag true uninitialized isThis kind = .top := by
  unfold verificationTag
  rfl

end ParserProofs
