/-
Receiver precedence for implicit JVM member-property lowering.
-/
namespace ParserProofs.Runtime.JVMImplicitReceiverSelection

structure Input where
  localShadow : UInt8
  specialJavaClass : UInt8
  specialReceiverAvailable : UInt8
  memberNameMatches : UInt8
  contextualReceiverAvailable : UInt8
  extensionReceiverAvailable : UInt8
  thisReceiverAvailable : UInt8

structure Result where
  decision : UInt8
  deriving DecidableEq

-- @describe scalar
def run (input : Input) : Result :=
  if input.localShadow == 1 then ⟨0⟩
  else if input.specialJavaClass == 1 && input.specialReceiverAvailable == 1 then ⟨1⟩
  else if input.memberNameMatches != 1 then ⟨0⟩
  else if input.contextualReceiverAvailable == 1 then ⟨2⟩
  else if input.extensionReceiverAvailable == 1 then ⟨3⟩
  else if input.thisReceiverAvailable == 1 then ⟨4⟩
  else ⟨5⟩

theorem local_shadow_blocks_special_java_class :
    run ⟨1, 1, 1, 1, 1, 1, 1⟩ = ⟨0⟩ := by decide

theorem contextual_precedes_extension_and_this :
    run ⟨0, 0, 0, 1, 1, 1, 1⟩ = ⟨2⟩ := by decide

theorem extension_precedes_this :
    run ⟨0, 0, 0, 1, 0, 1, 1⟩ = ⟨3⟩ := by decide

theorem this_is_last_fallback :
    run ⟨0, 0, 0, 1, 0, 0, 1⟩ = ⟨4⟩ := by decide

theorem matching_member_without_receiver_is_reported :
    run ⟨0, 0, 0, 1, 0, 0, 0⟩ = ⟨5⟩ := by decide

end ParserProofs.Runtime.JVMImplicitReceiverSelection
