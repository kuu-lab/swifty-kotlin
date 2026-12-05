namespace ParserProofs.JVMMetadataFunctionLayout

inductive ArgumentGroup where
  | context
  | receiver
  | values
  | result
  | continuation
  | nullableAny
  deriving DecidableEq

def ArgumentGroup.code : ArgumentGroup → UInt64
  | .context => 0
  | .receiver => 1
  | .values => 2
  | .result => 3
  | .continuation => 4
  | .nullableAny => 5

def ArgumentGroup.size (contextCount valueCount : Nat) : ArgumentGroup → Nat
  | .context => contextCount
  | .values => valueCount
  | _ => 1

def argumentGroups (hasReceiver isSuspend : Bool) : List ArgumentGroup :=
  [.context] ++ (if hasReceiver then [.receiver] else []) ++ [.values] ++
    (if isSuspend then [.continuation, .nullableAny] else [.result])

def arity (contextCount valueCount : Nat) (hasReceiver isSuspend : Bool) : Nat :=
  contextCount + valueCount + (if hasReceiver then 1 else 0) + (if isSuspend then 1 else 0)

def flags (isSuspend : Bool) : UInt64 := if isSuspend then 1 else 0

theorem argumentCount (contextCount valueCount : Nat) (hasReceiver isSuspend : Bool) :
    ((argumentGroups hasReceiver isSuspend).map (ArgumentGroup.size contextCount valueCount)).sum =
      arity contextCount valueCount hasReceiver isSuspend + 1 := by
  cases hasReceiver <;> cases isSuspend <;>
    simp [argumentGroups, ArgumentGroup.size, arity] <;> omega

theorem suspendSuffix (hasReceiver : Bool) :
    (argumentGroups hasReceiver true).dropLast.getLast? = some .continuation ∧
      (argumentGroups hasReceiver true).getLast? = some .nullableAny := by
  cases hasReceiver <;> decide

theorem ordinarySuffix (hasReceiver : Bool) :
    (argumentGroups hasReceiver false).getLast? = some .result := by
  cases hasReceiver <;> decide

end ParserProofs.JVMMetadataFunctionLayout
