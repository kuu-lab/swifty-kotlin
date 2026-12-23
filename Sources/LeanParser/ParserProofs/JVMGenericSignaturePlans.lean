import ParserProofs.ReflectionMetadata
import Std.Data.HashMap

section

namespace ParserProofs.JVMValueGenericSignature

abbrev Bytes := List UInt8

structure Carrier where
  underlying : Bytes
  input : Bytes
  parameters : List Bytes

structure LogicalType where
  descriptor : Bytes
  carrier : Option Carrier := none

private def utf8 (text : String) : Bytes := text.toUTF8.toList

private def isProjection (b : UInt8) : Bool := b == '+'.toUInt8 || b == '-'.toUInt8
private def isPrefix (b : UInt8) : Bool := b == '['.toUInt8 || isProjection b

private def takeReference (state : ScanState) (reversed : Bytes) : Bytes → Option (Bytes × Bytes)
  | [] => none
  | b :: rest =>
    if b == semiB && state.depth == 0 then
      some ((b :: reversed).reverse, rest)
    else
      takeReference (scanStep state b) (b :: reversed) rest

private def takeType (bytes : Bytes) : Option (Bytes × Bytes) := do
  let (markers, rest) := bytes.span isPrefix
  match rest with
  | [] => none
  | b :: tail =>
    if b == lB || b == tB then
      let mode := if b == lB then ScanMode.inClass else ScanMode.inTypeVar
      let (reference, remaining) ← takeReference ⟨mode, 0, [], [[]], []⟩ [b] tail
      return (markers ++ reference, remaining)
    else if b == gtB || b == ')'.toUInt8 then
      none
    else
      return (markers ++ [b], tail)

private def takeTypes (terminator : UInt8) (bytes : Bytes) :
    Nat → List Bytes → Option (List Bytes × Bytes)
  | 0, _ => none
  | fuel + 1, reversed => do
    match bytes with
    | [] => none
    | b :: rest =>
      if b == terminator then
        some (reversed.reverse, rest)
      else
        let (ty, remaining) ← takeType bytes
        takeTypes terminator remaining fuel (ty :: reversed)

private def arguments (bytes : Bytes) : Option (List Bytes) := do
  match bytes.dropWhile (· != ltB) with
  | [] => some []
  | _ :: rest =>
    let (args, _) ← takeTypes gtB rest (rest.length + 1) []
    return args

private def argumentValue (bytes : Bytes) : Bytes :=
  let value := if bytes.head?.any isProjection then bytes.drop 1 else bytes
  if value == utf8 "*" then utf8 "Ljava/lang/Object;" else value

private def substitutionMap (bindings : List (Bytes × Bytes)) : Std.HashMap Bytes Bytes := Id.run do
  let mut result : Std.HashMap Bytes Bytes := {}
  for binding in bindings do
    if !result.contains binding.1 then
      result := result.insert binding.1 binding.2
  return result

private def writeBytes (bytes : Bytes) (output : Array UInt8) : Array UInt8 := Id.run do
  let mut result := output
  for byte in bytes do
    result := result.push byte
  return result

private def writeSubstitution (bindings : Std.HashMap Bytes Bytes) (field : Bytes) :
    Nat → Array UInt8 → Option (Array UInt8)
  | 0, _ => none
  | fuel + 1, output => do
    let (markers, rest) := field.span isPrefix
    if rest.head? == some tB then
      let replacement := (bindings[rest]?).getD rest
      return writeBytes replacement (writeBytes markers output)
    let (head, group) := rest.span (· != ltB)
    match group with
    | [] => some (writeBytes field output)
    | _ :: tail =>
      let (args, suffix) ← takeTypes gtB tail (tail.length + 1) []
      let withPrefix := (writeBytes head (writeBytes markers output)).push ltB
      let rec writeArgs (remaining : List Bytes) (current : Array UInt8) : Option (Array UInt8) :=
        match remaining with
        | [] => some current
        | arg :: restArgs =>
          match writeSubstitution bindings arg fuel current with
          | none => none
          | some next => writeArgs restArgs next
      let withArgs ← writeArgs args withPrefix
      writeSubstitution bindings suffix fuel (withArgs.push gtB)

private def substitute (bindings : List (Bytes × Bytes)) (field : Bytes) (fuel : Nat) : Option Bytes :=
  match writeSubstitution (substitutionMap bindings) field fuel #[] with
  | none => none
  | some output => some output.toList

private def suppressFinalCovariance (bytes : Bytes) : Option Bytes := do
  let signature ← String.fromUTF8? (ByteArray.mk bytes.toArray)
  let names := ["String", "Integer", "Long", "Float", "Double", "Boolean", "Byte", "Short", "Character"]
  let result := names.foldl (fun text name =>
    let descriptor := "Ljava/lang/" ++ name ++ ";"
    text.replace ("+" ++ descriptor) descriptor) signature
  return utf8 result

private def usable (carrier : Carrier) : Bool :=
  !(carrier.underlying.head?.any (fun b => b == tB || b == '['.toUInt8))

private def adaptType (source : Bytes) (logical : LogicalType) (physical : Bytes)
    (isInput : Bool) : Option Bytes := do
  if logical.descriptor == physical then return source
  let some carrier := logical.carrier.filter usable | return physical
  let template := if isInput then carrier.input else carrier.underlying
  let args ← arguments source
  let bindings := (carrier.parameters.zip args).reverse.map fun (name, arg) =>
    (tB :: name ++ [semiB], argumentValue arg)
  let adapted ← if bindings.isEmpty then some template else substitute bindings template (template.length + 1)
  suppressFinalCovariance adapted

def adapt (signature : Bytes) (logicalParameters : List LogicalType) (logicalResult : LogicalType)
    (physicalParameters : List Bytes) (physicalResult : Bytes) (receiverOffset : Nat)
    (owner : Option Carrier) : Option Bytes := do
  let (formals, method) := signature.span (· != '('.toUInt8)
  let _ :: rest := method | none
  let (parameters, result) ← takeTypes ')'.toUInt8 rest (rest.length + 1) []
  if parameters.length != logicalParameters.length ||
      physicalParameters.length != parameters.length + receiverOffset then
    none
  else
    let receivers := physicalParameters.take receiverOffset
    let receivers :=
      if receiverOffset == 1 then
        (owner.filter usable).map (fun carrier => [carrier.input]) |>.getD receivers
      else receivers
    let positions := (parameters.zip logicalParameters).zip (physicalParameters.drop receiverOffset)
    let adapted ← positions.mapM fun ((source, logical), physical) => adaptType source logical physical true
    let output ← adaptType result logicalResult physicalResult false
    return formals ++ utf8 "(" ++ (receivers ++ adapted).flatten ++ utf8 ")" ++ output

theorem unchangedDescriptor (field : Bytes) (logical : LogicalType) (isInput : Bool) :
    adaptType field logical logical.descriptor isInput = some field := by
  simp [adaptType]

end ParserProofs.JVMValueGenericSignature

end

section

namespace ParserProofs

inductive ArgKind where
  | invariant
  | inKind
  | outKind
  | star
  deriving DecidableEq, Repr

inductive Variance where
  | vIn
  | vOut
  | vInvariant
  deriving DecidableEq, Repr

inductive SigPrefix where
  | plus
  | minus
  | starPrefix
  | empty
  deriving DecidableEq, Repr

/-- Automatic wildcard selection for an unprojected argument (or a projection
    redundant with the declaration-site variance). Final argument types make a
    covariant wildcard redundant because it cannot name a subtype; contravariant
    wildcards remain useful even for final argument types. @JvmWildcard forces
    the declaration-site wildcard, while suppression dominates forcing. -/
def automaticVariancePrefix (declVariance : Variance)
    (parameterPosition suppressed argumentFinal forcedWildcard : Bool) : SigPrefix :=
  if suppressed then
    .empty
  else if forcedWildcard then
    match declVariance with
    | .vOut => .plus
    | .vIn => .minus
    | .vInvariant => .empty
  else if parameterPosition then
    match declVariance with
    | .vOut => if argumentFinal then .empty else .plus
    | .vIn => .minus
    | .vInvariant => .empty
  else .empty

/-- Select the JVM signature wildcard prefix. A use-site projection that differs
    from the declaration-site variance is semantically meaningful and therefore
    stays explicit even for final types or suppressed automatic wildcards. A
    projection that repeats the declaration-site variance is redundant in Kotlin
    and follows the automatic declaration-site rule. -/
def variancePrefix (kind : ArgKind) (declVariance : Variance)
    (parameterPosition suppressed argumentFinal forcedWildcard : Bool) : SigPrefix :=
  match kind, declVariance with
  | .star, _ => .starPrefix
  | .inKind, .vIn =>
      automaticVariancePrefix declVariance parameterPosition suppressed argumentFinal forcedWildcard
  | .inKind, _ => .minus
  | .outKind, .vOut =>
      automaticVariancePrefix declVariance parameterPosition suppressed argumentFinal forcedWildcard
  | .outKind, _ => .plus
  | .invariant, _ =>
      automaticVariancePrefix declVariance parameterPosition suppressed argumentFinal forcedWildcard

theorem star_always_star (declVariance : Variance) (parameterPosition suppressed argumentFinal forcedWildcard : Bool) :
    variancePrefix .star declVariance parameterPosition suppressed argumentFinal forcedWildcard = .starPrefix := by
  cases declVariance <;> cases parameterPosition <;> cases suppressed <;> cases argumentFinal <;> cases forcedWildcard <;> rfl

theorem nonredundant_use_site_variance_wins (parameterPosition suppressed argumentFinal forcedWildcard : Bool) :
    variancePrefix .inKind .vOut parameterPosition suppressed argumentFinal forcedWildcard = .minus
    ∧ variancePrefix .inKind .vInvariant parameterPosition suppressed argumentFinal forcedWildcard = .minus
    ∧ variancePrefix .outKind .vIn parameterPosition suppressed argumentFinal forcedWildcard = .plus
    ∧ variancePrefix .outKind .vInvariant parameterPosition suppressed argumentFinal forcedWildcard = .plus := by
  cases parameterPosition <;> cases suppressed <;> cases argumentFinal <;> cases forcedWildcard <;> exact ⟨rfl, rfl, rfl, rfl⟩

theorem automatic_final_no_covariant_prefix (parameterPosition suppressed : Bool) :
    automaticVariancePrefix .vOut parameterPosition suppressed true false = .empty := by
  cases parameterPosition <;> cases suppressed <;> rfl

theorem automatic_final_contravariant_parameter_keeps_prefix :
    automaticVariancePrefix .vIn true false true false = .minus := rfl

theorem automatic_nonfinal_parameter_follows_declaration (declVariance : Variance) :
    automaticVariancePrefix declVariance true false false false =
      (match declVariance with
       | .vOut => .plus
       | .vIn => .minus
       | .vInvariant => .empty) := by
  cases declVariance <;> rfl

theorem forced_declaration_variance_ignores_position_and_finality (declVariance : Variance) (parameterPosition argumentFinal : Bool) :
    automaticVariancePrefix declVariance parameterPosition false argumentFinal true =
      (match declVariance with
       | .vOut => .plus
       | .vIn => .minus
       | .vInvariant => .empty) := by
  cases declVariance <;> cases parameterPosition <;> cases argumentFinal <;> rfl

theorem suppression_dominates_forcing (declVariance : Variance) (parameterPosition argumentFinal : Bool) :
    automaticVariancePrefix declVariance parameterPosition true argumentFinal true = .empty := by
  cases declVariance <;> cases parameterPosition <;> cases argumentFinal <;> rfl

theorem redundant_projection_follows_automatic_rule (_declVariance : Variance) (parameterPosition suppressed argumentFinal forcedWildcard : Bool) :
    variancePrefix .outKind .vOut parameterPosition suppressed argumentFinal forcedWildcard =
      automaticVariancePrefix .vOut parameterPosition suppressed argumentFinal forcedWildcard
    ∧ variancePrefix .inKind .vIn parameterPosition suppressed argumentFinal forcedWildcard =
      automaticVariancePrefix .vIn parameterPosition suppressed argumentFinal forcedWildcard := by
  cases parameterPosition <;> cases suppressed <;> cases argumentFinal <;> cases forcedWildcard <;> exact ⟨rfl, rfl⟩

end ParserProofs

end
