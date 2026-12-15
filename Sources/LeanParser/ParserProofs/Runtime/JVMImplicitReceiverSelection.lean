/-
Receiver precedence for implicit JVM member-property lowering.
-/
namespace ParserProofs.Runtime.JVMImplicitReceiverSelection

structure Input where
  localShadow : Bool
  specialJavaClass : Bool
  specialReceiverAvailable : Bool
  memberNameMatches : Bool
  contextualReceiverAvailable : Bool
  extensionReceiverAvailable : Bool
  thisReceiverAvailable : Bool

structure Result where
  decision : UInt8
  deriving DecidableEq

-- @describe scalar
def run (input : Input) : Result :=
  if input.localShadow then ⟨0⟩
  else if input.specialJavaClass && input.specialReceiverAvailable then ⟨1⟩
  else if !input.memberNameMatches then ⟨0⟩
  else if input.contextualReceiverAvailable then ⟨2⟩
  else if input.extensionReceiverAvailable then ⟨3⟩
  else if input.thisReceiverAvailable then ⟨4⟩
  else ⟨5⟩

theorem local_shadow_blocks_special_java_class :
    run ⟨true, true, true, true, true, true, true⟩ = ⟨0⟩ := by decide

theorem contextual_precedes_extension_and_this :
    run ⟨false, false, false, true, true, true, true⟩ = ⟨2⟩ := by decide

theorem extension_precedes_this :
    run ⟨false, false, false, true, false, true, true⟩ = ⟨3⟩ := by decide

theorem this_is_last_fallback :
    run ⟨false, false, false, true, false, false, true⟩ = ⟨4⟩ := by decide

theorem matching_member_without_receiver_is_reported :
    run ⟨false, false, false, true, false, false, false⟩ = ⟨5⟩ := by decide

end ParserProofs.Runtime.JVMImplicitReceiverSelection
