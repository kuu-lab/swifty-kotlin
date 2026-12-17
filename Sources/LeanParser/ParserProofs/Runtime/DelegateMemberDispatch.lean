namespace ParserProofs.Runtime.DelegateMemberDispatch

inductive Resolution where
  | direct
  | pending
  | virtual
  deriving DecidableEq

inductive Route where
  | direct
  | knownInterfaceSlot
  | resolveVirtual
  | resolvedVirtual
  deriving DecidableEq

inductive ArgumentGroup where
  | captures
  | dispatchReceiver
  | delegateReceiver
  | extraArguments
  deriving DecidableEq

structure CallPlan where
  route : Route
  usesDispatchReceiver : Bool
  argumentGroups : List ArgumentGroup
  deriving DecidableEq

def plan (knownInterfaceSlot hasDispatchReceiver : Bool) (resolution : Resolution) : CallPlan :=
  let virtualCall (route : Route) : CallPlan :=
    ⟨route, hasDispatchReceiver,
      if hasDispatchReceiver then [.delegateReceiver, .extraArguments] else [.extraArguments]⟩
  if knownInterfaceSlot then virtualCall .knownInterfaceSlot
  else match resolution with
  | .pending => ⟨.resolveVirtual, false, []⟩
  | .virtual => virtualCall .resolvedVirtual
  | .direct => ⟨.direct, false,
      if hasDispatchReceiver then [.captures, .dispatchReceiver, .delegateReceiver, .extraArguments]
      else [.captures, .delegateReceiver, .extraArguments]⟩

theorem knownSlotTakesPrecedence (hasReceiver : Bool) (resolution : Resolution) :
    (plan true hasReceiver resolution).route = .knownInterfaceSlot := rfl

theorem unknownSlotRequestsResolver (hasReceiver : Bool) :
    (plan false hasReceiver .pending).route = .resolveVirtual := rfl

theorem resolvedVirtualUsesSameOperands (hasReceiver : Bool) :
    (plan false hasReceiver .virtual).argumentGroups =
      (plan true hasReceiver .pending).argumentGroups ∧
    (plan false hasReceiver .virtual).usesDispatchReceiver =
      (plan true hasReceiver .pending).usesDispatchReceiver := ⟨rfl, rfl⟩

theorem directKeepsCapturePrefix (hasReceiver : Bool) :
    (plan false hasReceiver .direct).argumentGroups =
      [.captures] ++ (if hasReceiver then [.dispatchReceiver] else []) ++
        [.delegateReceiver, .extraArguments] := by
  cases hasReceiver <;> rfl

structure Input where
  knownInterfaceSlot : Bool
  hasDispatchReceiver : Bool
  resolution : UInt8

structure Result where
  route : UInt8
  usesDispatchReceiver : Bool
  argumentGroups : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let resolution := match input.resolution with
    | 1 => Resolution.pending
    | 2 => Resolution.virtual
    | _ => Resolution.direct
  let result := plan input.knownInterfaceSlot input.hasDispatchReceiver resolution
  let route := match result.route with
    | .direct => 0
    | .knownInterfaceSlot => 1
    | .resolveVirtual => 2
    | .resolvedVirtual => 3
  let encode : ArgumentGroup → UInt64
    | .captures => 0
    | .dispatchReceiver => 1
    | .delegateReceiver => 2
    | .extraArguments => 3
  ⟨route, result.usesDispatchReceiver, (result.argumentGroups.map encode).toArray⟩

end ParserProofs.Runtime.DelegateMemberDispatch
