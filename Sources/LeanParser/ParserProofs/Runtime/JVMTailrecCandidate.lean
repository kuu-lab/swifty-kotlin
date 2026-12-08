namespace ParserProofs.Runtime.JVMTailrecCandidate

structure Input where
  isSelfCall : UInt8
  isExtension : UInt8
  isSafeCall : UInt8
  isMemberCall : UInt8
  hasMethod : UInt8
  receiverIsThis : UInt8
  receiverBindingMatches : UInt8

structure Result where
  eligible : UInt8

def eligible (isSelfCall isExtension isSafeCall isMemberCall hasMethod
    receiverIsThis receiverBindingMatches : Bool) : Bool :=
  isSelfCall && (!isSafeCall || isExtension) &&
    (!(isMemberCall && hasMethod && !isExtension) || (receiverIsThis && receiverBindingMatches))

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if eligible (input.isSelfCall != 0) (input.isExtension != 0) (input.isSafeCall != 0)
      (input.isMemberCall != 0) (input.hasMethod != 0) (input.receiverIsThis != 0)
      (input.receiverBindingMatches != 0) then 1 else 0⟩

theorem eligible_eq_ordered_checks (self extensionCall safe member method thisRef matching : Bool) :
    eligible self extensionCall safe member method thisRef matching =
      (if !self then false
       else if safe && !extensionCall then false
       else if member && method && !extensionCall then
         if !thisRef then false else matching
       else true) := by
  cases self <;> cases extensionCall <;> cases safe <;> cases member <;>
    cases method <;> cases thisRef <;> cases matching <;> rfl

end ParserProofs.Runtime.JVMTailrecCandidate
