import ParserProofs.ObjectLiteralPropertyPlan

namespace ParserProofs.Runtime.ObjectLiteralPropertyRouting

structure Input where
  tokens : Array UInt64

structure Result where
  declarationPosition : UInt64
  useDeclarationBuilder : Bool
  suffixCandidates : Array UInt64

-- The low bit identifies the suffix; the remaining bits hold its one-based position.
private def encodeSuffix : ObjectLiteralPropertySuffix → UInt64
  | .accessors position => UInt64.ofNat (2 * position)
  | .delegate position => UInt64.ofNat (2 * position + 1)

-- @describe word
def run (input : Input) : Result :=
  let plan := planObjectLiteralProperty (input.tokens.toList.map UInt64.toNat)
  ⟨UInt64.ofNat plan.declarationPosition, plan.useDeclarationBuilder,
    (plan.suffixCandidates.map encodeSuffix).toArray⟩

end ParserProofs.Runtime.ObjectLiteralPropertyRouting
