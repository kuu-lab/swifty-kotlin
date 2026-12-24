import ParserProofs.ClassInitializationAndFlowPlans

namespace ParserProofs.Runtime.KIRDefaultFieldInitializer

open ParserProofs.KIRDefaultFieldInitializer

structure Input where
  field : FieldKind
  nullability : Nullability
  literal : LiteralKind
  bits : UInt64

structure Result where
  shouldOmit : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨isDefaultValue input.field input.nullability input.literal input.bits⟩

end ParserProofs.Runtime.KIRDefaultFieldInitializer
