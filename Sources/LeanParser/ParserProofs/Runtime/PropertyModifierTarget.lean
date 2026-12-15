namespace ParserProofs.Runtime.PropertyModifierTarget

inductive Target where
  | localVariable | delegated | fieldless | backed | inspectGetter
  deriving DecidableEq

structure Input where
  isLocal : Bool
  hasDelegate : Bool
  isAbstract : Bool
  isExpect : Bool
  inInterface : Bool
  isMutable : Bool
  hasInitializer : Bool
  hasExplicitField : Bool
  hasType : Bool
  getterHasBody : Bool
  getterUsesField : Option Bool

structure Result where
  target : Target

def select (i : Input) : Target :=
  if i.isLocal then .localVariable
  else if i.hasDelegate then .delegated
  else if i.isAbstract || i.isExpect || i.inInterface then .fieldless
  else if i.isMutable || i.hasInitializer || i.hasExplicitField || !i.getterHasBody then .backed
  else if !i.hasType then .fieldless
  else match i.getterUsesField with
    | none => .inspectGetter
    | some true => .backed
    | some false => .fieldless

theorem delegatePrecedesStorage (i : Input) (h : i.isLocal = false) (d : i.hasDelegate = true) :
    select i = .delegated := by
  simp [select, h, d]

theorem inspectionTerminates (i : Input) (b : Bool) :
    select { i with getterUsesField := some b } ≠ .inspectGetter := by
  cases b <;> simp [select] <;> grind

-- @describe scalar
def run (input : Input) : Result := ⟨select input⟩

end ParserProofs.Runtime.PropertyModifierTarget
