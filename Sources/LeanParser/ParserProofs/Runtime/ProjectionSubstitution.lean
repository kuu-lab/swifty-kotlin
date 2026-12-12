import ParserProofs.Runtime.TypeVarianceBoundsRuntime

namespace ParserProofs.Runtime.ProjectionSubstitution

open ParserProofs.ProjectionComposition

structure Input where
  steps : Array UInt64

structure Result where
  terminal : UInt64
  projection : UInt8
  conflicts : UInt64

-- The low two bits encode the projection, and the high bits hold the next
-- index. Zero ends the path, and a backward index refers to a visited node.
def decodeStep (word : UInt64) : SubstitutionStep :=
  let projection := match word &&& 3 with
    | 0 => UseSite.invariant
    | 1 => .out
    | 2 => .«in»
    | _ => .star
  ⟨projection, (word >>> 2).toNat⟩

-- @describe word
def run (input : Input) : Result :=
  let result := resolveSubstitution (input.steps.map decodeStep)
  ⟨result.terminal.toUInt64, (ProjectionComposition.encode (compose .invariant result.projection)).toUInt8,
    result.conflicts.toUInt64⟩

end ParserProofs.Runtime.ProjectionSubstitution
