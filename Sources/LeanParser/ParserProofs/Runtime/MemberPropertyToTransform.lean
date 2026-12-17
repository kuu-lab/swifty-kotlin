import ParserProofs.MemberPropertyToTransform

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.MemberPropertyRecheck

structure Input where
  hasGetter : UInt8
  hasInitializer : UInt8
  hasDelegate : UInt8
  hasBackingField : UInt8
  hasNestedClasses : UInt8

structure Result where
  recheck : UInt8

-- @describe scalar ParserProofs.Runtime.MemberPropertyRecheck.run
def run (input : Input) : Result :=
  ⟨if ParserProofs.MemberPropertyRecheck.needsRecheck
      (input.hasGetter != 0) (input.hasInitializer != 0) (input.hasDelegate != 0)
      (input.hasBackingField != 0) (input.hasNestedClasses != 0) then 1 else 0⟩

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
namespace ParserProofs.Runtime.MemberTransformInferenceFFI

open ParserProofs.MemberTransformInference

@[export kswiftk_lean_member_transform_inference_compute]
def compute (operation expectedUseful expectedSequence iterableAvailable sequenceAvailable isFallback emittedError : UInt8) : UInt32 :=
  decide operation.toNat (expectedUseful != 0) (expectedSequence != 0) (iterableAvailable != 0)
    (sequenceAvailable != 0) (isFallback != 0) (emittedError != 0)

end ParserProofs.Runtime.MemberTransformInferenceFFI
end
