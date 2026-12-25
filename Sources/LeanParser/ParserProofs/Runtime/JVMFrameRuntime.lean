import BackendProofs.JVMFramePlans

set_option warningAsError true

section

/- Original module: LocalSlotAllocation. -/

namespace ParserProofs.Runtime.LocalSlotAllocation

structure Input where
  nextSlot : UInt64
  width : UInt64

structure Result where
  next : Option Nat

-- @describe word ParserProofs.Runtime.LocalSlotAllocation.run
def run (input : Input) : Result :=
  ⟨(allocateStep input.nextSlot.toNat input.width.toNat).map Prod.snd⟩

end ParserProofs.Runtime.LocalSlotAllocation

end

section

/- Original module: MaxStackBound. -/

/-
Record-shaped max-stack site requirement for the generated word binding.
Input: base, count, then per-element width.
-/

namespace ParserProofs.Runtime.MaxStackBound

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  requirement : UInt64
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word ParserProofs.Runtime.MaxStackBound.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let base := (wordAt words 0).toNat
  let count := (wordAt words 1).toNat
  let valid := words.size == 2 + count
  let widths := (List.range count).map fun index => (wordAt words (2 + index)).toNat
  ⟨UInt64.ofNat (siteRequirement base widths), if valid then 1 else 0⟩

end ParserProofs.Runtime.MaxStackBound

end

section

/- Original module: VerificationTypeTag. -/

/-
Record-shaped verification type tag decision for the generated word binding.
-/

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

-- @describe word ParserProofs.Runtime.VerificationTypeTag.run
def run (input : Input) : Result :=
  let uninitialized := input.uninitializedCell.map UInt64.toNat
  let tag := ParserProofs.verificationTag input.isHandlerSlot uninitialized input.isThis input.kind
  let encoded := encodeTag tag
  ⟨encoded.1, encoded.2⟩

end ParserProofs.Runtime.VerificationTypeTag

end
