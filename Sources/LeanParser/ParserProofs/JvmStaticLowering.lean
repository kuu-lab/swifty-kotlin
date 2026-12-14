namespace ParserProofs.JvmStaticLowering

structure WrapperLayout where
  parameterOffset : UInt8
  returnsValue : Bool
  deriving DecidableEq

def wrapperLayout (parameterCount valueParameterCount : Nat) (returnsUnit : Bool) : WrapperLayout :=
  ⟨if parameterCount == valueParameterCount + 1 then 1 else 0, !returnsUnit⟩

structure CallMetadata where
  canThrow : Bool
  hasThrownResult : Bool
  isSuperCall : Bool
  hasQualifiedSuperType : Bool
  deriving DecidableEq

structure CallPlan where
  argumentOffset : UInt8
  metadata : CallMetadata
  deriving DecidableEq

def callPlan (isVirtual dropsReceiver hasArguments : Bool) (metadata : CallMetadata) : CallPlan :=
  ⟨if !isVirtual && dropsReceiver && hasArguments then 1 else 0,
   { metadata with
     isSuperCall := !isVirtual && metadata.isSuperCall
     hasQualifiedSuperType := !isVirtual && metadata.hasQualifiedSuperType }⟩

theorem wrapperLayout_explicitReceiver (valueParameterCount : Nat) (returnsUnit : Bool) :
    wrapperLayout (valueParameterCount + 1) valueParameterCount returnsUnit = ⟨1, !returnsUnit⟩ := by
  simp [wrapperLayout]

theorem callPlan_direct (dropsReceiver hasArguments : Bool) (metadata : CallMetadata) :
    callPlan false dropsReceiver hasArguments metadata =
      ⟨if dropsReceiver && hasArguments then 1 else 0, metadata⟩ := by
  cases metadata
  rfl

theorem callPlan_virtual (dropsReceiver hasArguments : Bool) (metadata : CallMetadata) :
    callPlan true dropsReceiver hasArguments metadata =
      ⟨0, { metadata with isSuperCall := false, hasQualifiedSuperType := false }⟩ := by
  rfl

theorem callPlan_empty (isVirtual dropsReceiver : Bool) (metadata : CallMetadata) :
    (callPlan isVirtual dropsReceiver false metadata).argumentOffset = 0 := by
  simp [callPlan]

end ParserProofs.JvmStaticLowering
