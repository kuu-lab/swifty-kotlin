import ParserProofs.ObjectAccessorScan

/-
Record-shaped object accessor scan for the generated word binding.
-/
namespace ParserProofs.Runtime.ObjectAccessorScan

open ParserProofs

structure Input where
  tokens : Array UInt64
  startIndex : UInt64
  allowIncomplete : Bool

structure Result where
  position : UInt64

-- @describe word ParserProofs.Runtime.ObjectAccessorScan.run
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (oaScan (input.tokens.toList.map UInt64.toNat) input.startIndex.toNat input.allowIncomplete)⟩

end ParserProofs.Runtime.ObjectAccessorScan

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

-- @describe word ParserProofs.Runtime.ObjectLiteralPropertyRouting.run
def run (input : Input) : Result :=
  let plan := planObjectLiteralProperty (input.tokens.toList.map UInt64.toNat)
  ⟨UInt64.ofNat plan.declarationPosition, plan.useDeclarationBuilder,
    (plan.suffixCandidates.map encodeSuffix).toArray⟩

end ParserProofs.Runtime.ObjectLiteralPropertyRouting
