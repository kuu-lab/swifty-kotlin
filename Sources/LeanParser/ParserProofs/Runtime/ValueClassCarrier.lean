/-
Record-shaped value class carrier decision for the generated word binding.
-/
import ParserProofs.ValueClassCarrier

namespace ParserProofs.Runtime.ValueClassCarrier

structure Input where
  nullable : UInt8
  underlyingIsReference : UInt8
  underlyingIsNullable : UInt8

structure Result where
  code : UInt64

-- @describe word
def run (input : Input) : Result :=
  let choice := ParserProofs.carrierStep (input.nullable != 0) (input.underlyingIsReference != 0) (input.underlyingIsNullable != 0)
  let code : UInt64 := match choice with
    | .eraseUnderlying => 0
    | .nullableReferenceUnderlying => 1
    | .keepBoxed => 2
  ⟨code⟩

end ParserProofs.Runtime.ValueClassCarrier
