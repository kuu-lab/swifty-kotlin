namespace ParserProofs.Runtime.JVMBitIntrinsics

inductive Origin where
  | synthetic | bundledStdlib | residualStdlib | user | classpath
  deriving DecidableEq

inductive PrimitiveReceiver where
  | other | float | double
  deriving DecidableEq

inductive Intrinsic where
  | floatToRawIntBits | floatToIntBits
  | doubleToRawLongBits | doubleToLongBits
  | intBitsToFloat | longBitsToDouble
  deriving DecidableEq

def select (callee : String) (calleeParts : Nat) (origin : Origin)
    (receiver : PrimitiveReceiver) (companion : String) (companionParts : Nat)
    (argumentCount : Nat) (spread : Bool) : Option Intrinsic :=
  if calleeParts != 2 then none
  else match origin with
    | .user | .classpath => none
    | .synthetic | .bundledStdlib | .residualStdlib =>
      match argumentCount, spread with
      | 0, false =>
        match receiver with
        | .float =>
          if callee == "kotlin.toRawBits" then some .floatToRawIntBits
          else if callee == "kotlin.toBits" then some .floatToIntBits else none
        | .double =>
          if callee == "kotlin.toRawBits" then some .doubleToRawLongBits
          else if callee == "kotlin.toBits" then some .doubleToLongBits else none
        | .other => none
      | 1, false =>
        if callee != "kotlin.fromBits" || companionParts != 3 then none
        else if companion == "kotlin.Float.Companion" then some .intBitsToFloat
        else if companion == "kotlin.Double.Companion" then some .longBitsToDouble
        else none
      | _, _ => none

theorem userNeverSelected (callee companion : String) (calleeParts companionParts argumentCount : Nat)
    (receiver : PrimitiveReceiver) (spread : Bool) :
    select callee calleeParts .user receiver companion companionParts argumentCount spread = none := by
  simp [select]

theorem classpathNeverSelected (callee companion : String) (calleeParts companionParts argumentCount : Nat)
    (receiver : PrimitiveReceiver) (spread : Bool) :
    select callee calleeParts .classpath receiver companion companionParts argumentCount spread = none := by
  simp [select]

theorem spreadNeverSelected (callee companion : String) (calleeParts companionParts argumentCount : Nat)
    (origin : Origin) (receiver : PrimitiveReceiver) :
    select callee calleeParts origin receiver companion companionParts argumentCount true = none := by
  cases origin <;> cases argumentCount <;> simp [select]
  all_goals split <;> rfl

example : select "kotlin.toRawBits" 2 .bundledStdlib .float "" 0 0 false = some .floatToRawIntBits := by decide
example : select "kotlin.toBits" 2 .bundledStdlib .float "" 0 0 false = some .floatToIntBits := by decide
example : select "kotlin.toRawBits" 2 .residualStdlib .double "" 0 0 false = some .doubleToRawLongBits := by decide
example : select "kotlin.toBits" 2 .residualStdlib .double "" 0 0 false = some .doubleToLongBits := by decide
example : select "kotlin.fromBits" 2 .residualStdlib .other "kotlin.Float.Companion" 3 1 false = some .intBitsToFloat := by decide
example : select "kotlin.fromBits" 2 .synthetic .other "kotlin.Double.Companion" 3 1 false = some .longBitsToDouble := by decide
example : select "kotlin.fromBits" 2 .residualStdlib .other "other.Float.Companion" 3 1 false = none := by decide
example : select "kotlin.toBits" 1 .bundledStdlib .float "" 0 0 false = none := by decide
example : select "ext.toBits" 2 .residualStdlib .float "" 0 0 false = none := by decide

@[export kswiftk_lean_jvm_select_bit_intrinsic]
def run (callee : String) (calleeParts : USize) (origin receiver : UInt8)
    (companion : String) (companionParts argumentCount : USize) (spread : Bool) : UInt8 :=
  let origin := match origin with
    | 0 => Origin.synthetic
    | 1 => .bundledStdlib
    | 2 => .residualStdlib
    | 3 => .user
    | _ => .classpath
  let receiver := match receiver with
    | 1 => PrimitiveReceiver.float
    | 2 => .double
    | _ => .other
  match select callee calleeParts.toNat origin receiver companion companionParts.toNat argumentCount.toNat spread with
  | none => 0
  | some .floatToRawIntBits => 1
  | some .floatToIntBits => 2
  | some .doubleToRawLongBits => 3
  | some .doubleToLongBits => 4
  | some .intBitsToFloat => 5
  | some .longBitsToDouble => 6

end ParserProofs.Runtime.JVMBitIntrinsics
