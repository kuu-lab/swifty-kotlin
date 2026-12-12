import ParserProofs.AnonymousExposure

namespace ParserProofs.Runtime.AnonymousExposure

open ParserProofs.AnonymousExposure

/-- Typed word ABI input. The leading array contains one word per direct
    supertype; non-zero means the row is `kotlin.Any`. Fixed fields carry the
    independent root, node, synthetic identity, and nullability facts. -/
structure ScanInput where
  supertypes : Array UInt64
  ownerIsPrivate : Bool
  isRoot : Bool
  nodeIsClass : Bool
  symbolIsClass : Bool
  symbolIsSynthetic : Bool
  symbolIsObjectLiteralSynthetic : Bool
  nullability : UInt8

structure ScanResult where
  action : UInt8
  selectedIndex : UInt64
  nullability : UInt8

private def decodeNullability : UInt8 → Nullability
  | 0 => .nonNull
  | 1 => .nullable
  | _ => .platformType

private def encodeNullability : Nullability → UInt8
  | .nonNull => 0
  | .nullable => 1
  | .platformType => 2

private def noSelection : UInt64 := 0xffffffffffffffff

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let query : Query := {
    ownerIsPrivate := input.ownerIsPrivate
    isRoot := input.isRoot
    nodeIsClass := input.nodeIsClass
    symbolIsClass := input.symbolIsClass
    symbolIsSynthetic := input.symbolIsSynthetic
    symbolIsObjectLiteralSynthetic := input.symbolIsObjectLiteralSynthetic
    supertypes := input.supertypes.toList.map fun word => ⟨(word != 0)⟩
    nullability := decodeNullability input.nullability
  }
  let nullability := encodeNullability (replacementNullability query)
  match decide query with
  | .keepPrivate => ⟨0, noSelection, nullability⟩
  | .descend => ⟨1, noSelection, nullability⟩
  | .keepNominal => ⟨2, noSelection, nullability⟩
  | .exposeSupertype index => ⟨3, index.toUInt64, nullability⟩
  | .exposeAny => ⟨4, noSelection, nullability⟩
  | .rejectMultipleSupertypes => ⟨5, noSelection, nullability⟩

end ParserProofs.Runtime.AnonymousExposure
