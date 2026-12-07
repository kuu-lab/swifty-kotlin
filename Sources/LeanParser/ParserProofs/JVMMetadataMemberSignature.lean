namespace ParserProofs.JVMMetadataMemberSignature

inductive Eligibility where
  | hidden
  | explicitOnly
  | explicitOrInferred
  deriving DecidableEq

def sourceVisible (flags : UInt32) : Bool :=
  let visibility := (flags >>> 1) &&& 7
  visibility == 2 || visibility == 3

def suspendFunction (flags : UInt32) : Bool :=
  (flags &&& (8192 : UInt32)) != 0

def eligibility (flags : UInt32) (hasReceiver : Bool) : Eligibility :=
  if !sourceVisible flags then .hidden
  else if hasReceiver || suspendFunction flags then .explicitOnly
  else .explicitOrInferred

theorem hidden_skips_signature (flags : UInt32) (hasReceiver : Bool)
    (h : sourceVisible flags = false) :
    eligibility flags hasReceiver = .hidden := by
  simp [eligibility, h]

theorem receiver_or_suspend_allows_explicit_only (flags : UInt32) (hasReceiver : Bool)
    (visible : sourceVisible flags = true) (blocked : (hasReceiver || suspendFunction flags) = true) :
    eligibility flags hasReceiver = .explicitOnly := by
  simp [eligibility, visible, blocked]

theorem plain_visible_member_allows_inference (flags : UInt32)
    (visible : sourceVisible flags = true) (regular : suspendFunction flags = false) :
    eligibility flags false = .explicitOrInferred := by
  simp [eligibility, visible, regular]

end ParserProofs.JVMMetadataMemberSignature
