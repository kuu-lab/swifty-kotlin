import ParserProofs.MemberPropertyToTransform

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.MemberPropertyRecheck

structure Input where
  hasGetter : Bool
  hasInitializer : Bool
  hasDelegate : Bool
  hasBackingField : Bool
  hasNestedClasses : Bool

structure Result where
  recheck : Bool

-- @describe scalar ParserProofs.Runtime.MemberPropertyRecheck.run
def run (input : Input) : Result :=
  ⟨ParserProofs.MemberPropertyRecheck.needsRecheck
      input.hasGetter input.hasInitializer input.hasDelegate
      input.hasBackingField input.hasNestedClasses⟩

end ParserProofs.Runtime.MemberPropertyRecheck
end

section
namespace ParserProofs.Runtime.MemberSiteModifiers

open ParserProofs.MemberSiteModifiers

structure Input where
  owner : UInt8
  member : UInt8
  modifiers : UInt32
  covered : UInt32
  hasOverrideKeyword : UInt8

structure Result where
  diagnostics : UInt16

private def decodeOwner : UInt8 → Option Owner
  | 1 => some .interface
  | 2 => some .annotationClass
  | _ => none

private def decodeMember : UInt8 → Option Member
  | 1 => some .function
  | 2 => some .property
  | 3 => some .nestedNominal
  | _ => none

-- Bit positions in CompilerCore.Modifiers.
private def bit : Modifier → UInt32
  | .internalScope => (1 : UInt32) <<< 1
  | .privateScope => (1 : UInt32) <<< 2
  | .protectedScope => (1 : UInt32) <<< 3
  | .final => (1 : UInt32) <<< 4
  | .external => (1 : UInt32) <<< 18
  | .override => (1 : UInt32) <<< 26

private def encode : Diagnostic → UInt16
  | .modifier .internalScope => 1
  | .modifier .final => 2
  | .modifier .external => 3
  | .modifier .privateScope => 4
  | .modifier .protectedScope => 5
  | .modifier .override => 6
  | .overrideKeyword => 7

-- Consecutive four-bit diagnostic codes in emission order, starting at the low bits.
private def pack : List Diagnostic → UInt16
  | [] => 0
  | diagnostic :: rest => encode diagnostic ||| (pack rest <<< 4)

-- @describe scalar ParserProofs.Runtime.MemberSiteModifiers.run
def run (input : Input) : Result :=
  match decodeOwner input.owner, decodeMember input.member with
  | some owner, some member =>
    ⟨pack (plan owner member (fun modifier => input.modifiers &&& bit modifier != 0)
      (fun modifier => input.covered &&& bit modifier != 0) (input.hasOverrideKeyword != 0))⟩
  | _, _ => ⟨0⟩

end ParserProofs.Runtime.MemberSiteModifiers
end

section
namespace ParserProofs.Runtime.MemberTransformInferencePlan

open ParserProofs.MemberTransformInference

structure Input where
  operation : UInt8
  expectedUseful : UInt8
  expectedSequence : UInt8
  iterableAvailable : UInt8
  sequenceAvailable : UInt8
  isFallback : UInt8
  emittedError : UInt8

structure Result where
  packedPlan : UInt32

-- @describe scalar ParserProofs.Runtime.MemberTransformInferencePlan.run
def run (input : Input) : Result :=
  ⟨decide input.operation.toNat (input.expectedUseful != 0) (input.expectedSequence != 0)
    (input.iterableAvailable != 0) (input.sequenceAvailable != 0) (input.isFallback != 0)
    (input.emittedError != 0)⟩

end ParserProofs.Runtime.MemberTransformInferencePlan
end
