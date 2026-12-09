/-
Record-shaped callee primitive alias decision for the generated scalar binding.
-/
import ParserProofs.ExternalCalleeNames

namespace ParserProofs.Runtime.ExternalCalleeNames

structure AliasInput where
  kind : UInt8
  hasValidResolvedSymbol : UInt8

structure AliasResult where
  alias : UInt8

private def decodeKind (tag : UInt8) : ParserProofs.ExternalCalleeNames.CalleeKind :=
  match tag.toNat with
  | 1 => .stringLength
  | 2 => .bitwiseAnd
  | 3 => .bitwiseOr
  | 4 => .bitwiseXor
  | 5 => .doubleRoundToInt
  | 6 => .floatRoundToInt
  | 7 => .doubleRoundToLong
  | 8 => .floatRoundToLong
  | 9 => .assert
  | 10 => .assertLazy
  | _ => .ordinary

-- @describe scalar
def run (input : AliasInput) : AliasResult :=
  match ParserProofs.ExternalCalleeNames.primitiveAlias (decodeKind input.kind) (input.hasValidResolvedSymbol != 0) with
  | .none => ⟨0⟩
  | .bitwiseAnd => ⟨1⟩
  | .bitwiseOr => ⟨2⟩
  | .bitwiseXor => ⟨3⟩
  | .doubleRoundToInt => ⟨4⟩
  | .floatRoundToInt => ⟨5⟩
  | .doubleRoundToLong => ⟨6⟩
  | .floatRoundToLong => ⟨7⟩
  | .preconditionAssert => ⟨8⟩
  | .preconditionAssertLazy => ⟨9⟩


end ParserProofs.Runtime.ExternalCalleeNames
