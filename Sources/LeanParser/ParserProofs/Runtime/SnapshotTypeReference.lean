import ParserProofs.SnapshotTypeReference

set_option warningAsError true

namespace ParserProofs.Runtime.SnapshotTypeReference

open ParserProofs.SnapshotTypeReference

structure Input where
  discriminator : UInt8
  availableFields : UInt16
  captured : UInt8

structure Result where
  discriminator : UInt8

-- @describe scalar
@[inline] def run (input : Input) : Result :=
  let present := fun field : Field => (input.availableFields &&& field.bit) != 0
  match decision input.discriminator present (input.captured != 0) with
  | none => ⟨0⟩
  | some kind => ⟨kind.code⟩

end ParserProofs.Runtime.SnapshotTypeReference
