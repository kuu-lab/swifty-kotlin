namespace ParserProofs.JVMValueSemantics

inductive Method where
  | equals
  | hashCode
  | toString
  deriving DecidableEq, Repr

inductive Carrier where
  | invalid
  | boolean
  | int
  | long
  | float
  | double
  | byte
  | short
  | char
  | uint
  | ulong
  | ubyte
  | ushort
  | string
  | primitiveArray
  | objectArray
  | reference
  deriving DecidableEq, Repr

inductive ResultKind where
  | boolean
  | int
  | string
  deriving DecidableEq, Repr

inductive EqualityPolicy where
  | direct
  | floatCompare
  | doubleCompare
  deriving DecidableEq, Repr

inductive HashPolicy where
  | primitiveArray
  | objectArray
  | primitiveSigned
  | primitiveUnsigned
  | objects
  deriving DecidableEq, Repr

inductive RenderPolicy where
  | primitiveArray
  | objectArray
  | appendBoolean
  | appendInt
  | appendLong
  | appendFloat
  | appendDouble
  | appendChar
  | appendString
  | appendObject
  deriving DecidableEq, Repr

inductive Policy where
  | equality (plan : EqualityPolicy)
  | hash (plan : HashPolicy)
  | render (plan : RenderPolicy)
  deriving DecidableEq, Repr

structure SignaturePlan where
  result : ResultKind
  hasAnyParameter : Bool
  parameterNamedOther : Bool
  kotlinParameterNullable : Bool
  isOperator : Bool
  nonSynthetic : Bool
  javaParameterMetadata : Bool
  access : Nat
  deriving DecidableEq, Repr

structure Decision where
  generate : Bool
  order : Nat
  signature : SignaturePlan
  policy : Policy
  deriving DecidableEq, Repr

def rank : Method → Nat
  | .equals => 0
  | .hashCode => 1
  | .toString => 2

def methodOrder : List Method := [.equals, .hashCode, .toString]

def signature : Method → SignaturePlan
  | .equals =>
    { result := .boolean
      hasAnyParameter := true
      parameterNamedOther := true
      kotlinParameterNullable := true
      isOperator := true
      nonSynthetic := true
      javaParameterMetadata := true
      access := 0x11 }
  | .hashCode =>
    { result := .int
      hasAnyParameter := false
      parameterNamedOther := false
      kotlinParameterNullable := false
      isOperator := false
      nonSynthetic := true
      javaParameterMetadata := false
      access := 0x11 }
  | .toString =>
    { result := .string
      hasAnyParameter := false
      parameterNamedOther := false
      kotlinParameterNullable := false
      isOperator := false
      nonSynthetic := true
      javaParameterMetadata := false
      access := 0x11 }

def equalityPolicy : Carrier → EqualityPolicy
  | .float => .floatCompare
  | .double => .doubleCompare
  | _ => .direct

def hashPolicy : Carrier → HashPolicy
  | .primitiveArray => .primitiveArray
  | .objectArray => .objectArray
  | .uint | .ulong | .ubyte | .ushort => .primitiveUnsigned
  | .boolean | .int | .long | .float | .double | .byte | .short | .char => .primitiveSigned
  | _ => .objects

def renderPolicy (carrier : Carrier) (unsignedArray : Bool) : RenderPolicy :=
  if !unsignedArray && carrier = .primitiveArray then .primitiveArray
  else if !unsignedArray && carrier = .objectArray then .objectArray
  else match carrier with
    | .boolean => .appendBoolean
    | .byte | .short | .int => .appendInt
    | .long => .appendLong
    | .float => .appendFloat
    | .double => .appendDouble
    | .char => .appendChar
    | .string => .appendString
    | _ => .appendObject

def policy (method : Method) (carrier : Carrier) (unsignedArray : Bool) : Policy :=
  match method with
  | .equals => .equality (equalityPolicy carrier)
  | .hashCode => .hash (hashPolicy carrier)
  | .toString => .render (renderPolicy carrier unsignedArray)

def decide (method : Method) (existingNonSynthetic : Bool) (carrier : Carrier) (unsignedArray : Bool) : Decision :=
  { generate := !existingNonSynthetic
    order := rank method
    signature := signature method
    policy := policy method carrier unsignedArray }

theorem canonical_method_order : methodOrder.map rank = [0, 1, 2] := rfl

theorem decision_order_is_method_rank
    (method : Method) (existingNonSynthetic : Bool) (carrier : Carrier) (unsignedArray : Bool) :
    (decide method existingNonSynthetic carrier unsignedArray).order = rank method := rfl

theorem generation_is_missing_method_complement
    (method : Method) (existingNonSynthetic : Bool) (carrier : Carrier) (unsignedArray : Bool) :
    (decide method existingNonSynthetic carrier unsignedArray).generate = !existingNonSynthetic := rfl

theorem existing_non_synthetic_method_suppresses_generation
    (method : Method) (carrier : Carrier) (unsignedArray : Bool) :
    (decide method true carrier unsignedArray).generate = false := rfl

theorem synthetic_only_method_does_not_suppress_generation
    (method : Method) (carrier : Carrier) (unsignedArray : Bool) :
    (decide method false carrier unsignedArray).generate = true := rfl

theorem equals_metadata :
    (signature .equals).result = .boolean ∧
    (signature .equals).hasAnyParameter = true ∧
    (signature .equals).parameterNamedOther = true ∧
    (signature .equals).kotlinParameterNullable = true ∧
    (signature .equals).isOperator = true ∧
    (signature .equals).javaParameterMetadata = true ∧
    (signature .equals).access = 0x11 := by
  simp [signature]

theorem parameterless_metadata (method : Method) (h : method = .hashCode ∨ method = .toString) :
    (signature method).hasAnyParameter = false ∧
    (signature method).parameterNamedOther = false ∧
    (signature method).isOperator = false ∧
    (signature method).javaParameterMetadata = false ∧
    (signature method).access = 0x11 := by
  cases h <;> subst method <;> simp [signature]

theorem float_equality_uses_float_compare :
    equalityPolicy .float = .floatCompare := rfl

theorem double_equality_uses_double_compare :
    equalityPolicy .double = .doubleCompare := rfl

theorem non_floating_equality_is_direct (carrier : Carrier)
    (notFloat : carrier ≠ .float) (notDouble : carrier ≠ .double) :
    equalityPolicy carrier = .direct := by
  cases carrier <;> simp [equalityPolicy] at notFloat notDouble ⊢

theorem array_hash_policy_exact (carrier : Carrier) :
    (hashPolicy carrier = .primitiveArray ↔ carrier = .primitiveArray) ∧
    (hashPolicy carrier = .objectArray ↔ carrier = .objectArray) := by
  cases carrier <;> simp [hashPolicy]

def isUnsignedScalar : Carrier → Bool
  | .uint | .ulong | .ubyte | .ushort => true
  | _ => false

theorem unsigned_scalars_hash_with_unsigned_impl (carrier : Carrier)
    (unsigned : isUnsignedScalar carrier = true) :
    hashPolicy carrier = .primitiveUnsigned := by
  cases carrier <;> simp [isUnsignedScalar, hashPolicy] at unsigned ⊢

theorem primitive_array_renders_with_arrays_toString :
    renderPolicy .primitiveArray false = .primitiveArray := rfl

theorem object_array_renders_with_arrays_toString :
    renderPolicy .objectArray false = .objectArray := rfl

theorem unsigned_arrays_render_as_objects (carrier : Carrier)
    (array : carrier = .primitiveArray ∨ carrier = .objectArray) :
    renderPolicy carrier true = .appendObject := by
  cases array <;> subst carrier <;> rfl

theorem byte_and_short_render_widened_to_int (carrier : Carrier)
    (narrow : carrier = .byte ∨ carrier = .short) :
    renderPolicy carrier false = .appendInt := by
  cases narrow <;> subst carrier <;> rfl

theorem unsigned_scalars_render_as_objects (carrier : Carrier)
    (unsigned : isUnsignedScalar carrier = true) :
    renderPolicy carrier false = .appendObject := by
  cases carrier <;> simp [isUnsignedScalar, renderPolicy] at unsigned ⊢

end ParserProofs.JVMValueSemantics
