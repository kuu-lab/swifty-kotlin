namespace ParserProofs.Runtime.JVMTailrecCandidate

structure Input where
  isSelfCall : Bool
  isExtension : Bool
  isSafeCall : Bool
  isMemberCall : Bool
  hasMethod : Bool
  receiverIsThis : Bool
  receiverBindingMatches : Bool

structure Result where
  eligible : Bool

def eligible (isSelfCall isExtension isSafeCall isMemberCall hasMethod
    receiverIsThis receiverBindingMatches : Bool) : Bool :=
  isSelfCall && (!isSafeCall || isExtension) &&
    (!(isMemberCall && hasMethod && !isExtension) || (receiverIsThis && receiverBindingMatches))

-- @describe scalar
def run (input : Input) : Result :=
  ⟨eligible input.isSelfCall input.isExtension input.isSafeCall
      input.isMemberCall input.hasMethod input.receiverIsThis
      input.receiverBindingMatches⟩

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
