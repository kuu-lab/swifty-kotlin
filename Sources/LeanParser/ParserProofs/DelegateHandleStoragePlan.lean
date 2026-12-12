set_option warningAsError true

namespace ParserProofs.DelegateHandleStoragePlan

def ownerTopLevel : Nat := 0
def ownerClass : Nat := 1
def ownerInterface : Nat := 2
def ownerObject : Nat := 3
def ownerEnumClass : Nat := 4
def ownerOther : Nat := 5

def useGlobal : Nat := 0
def useDispatchField : Nat := 1
def useImplicitField : Nat := 2
def useEnumPropertyHelper : Nat := 3

def choose (ownerKind : Nat) (isObjectLiteralProperty hasFieldOffset hasDispatchReceiver hasImplicitReceiver hasEnumStorageName : Bool) : Nat :=
  if ownerKind == ownerEnumClass && hasImplicitReceiver && hasEnumStorageName then useEnumPropertyHelper
  else if hasFieldOffset &&
      (ownerKind == ownerClass || ownerKind == ownerInterface ||
        (ownerKind == ownerObject && isObjectLiteralProperty)) then
    if hasDispatchReceiver then useDispatchField
    else if hasImplicitReceiver then useImplicitField
    else useGlobal
  else useGlobal

theorem enumHelperPrecedesAnAvailableInstanceField :
    choose ownerEnumClass false true true true true = useEnumPropertyHelper := by native_decide

theorem classAndInterfaceFieldsPreferTheDispatchReceiver :
    choose ownerClass false true true true false = useDispatchField ∧
    choose ownerInterface false true true true false = useDispatchField ∧
    choose ownerClass false true false true false = useImplicitField := by native_decide

theorem objectLiteralUsesAFieldButSingletonObjectUsesGlobalStorage :
    choose ownerObject true true false true false = useImplicitField ∧
    choose ownerObject false true false true false = useGlobal := by native_decide

theorem topLevelAndOtherOwnersUseGlobalStorage :
    choose ownerTopLevel false true true true false = useGlobal ∧
    choose ownerOther false true true true true = useGlobal := by native_decide

theorem missingFieldOrReceiverUsesGlobalStorage :
    choose ownerClass false false true true false = useGlobal ∧
    choose ownerClass false true false false false = useGlobal := by native_decide

end ParserProofs.DelegateHandleStoragePlan
