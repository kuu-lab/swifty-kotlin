import Init.Omega

set_option warningAsError true

namespace ParserProofs.EnumConstructorPropertyCall

/-- UTF-8 bytes for compile-time ASCII constants. -/
def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def getterPrefix : List UInt8 := asciiBytes "$enumConstructorProperty$"
def setterPrefix : List UInt8 := asciiBytes "$enumPropertySetter$"
def dollarByte : UInt8 := 0x24

inductive AccessKind where
  | none
  | getter
  | setter
deriving Repr, DecidableEq

def accessPrefix : AccessKind → List UInt8
  | .none => []
  | .getter => getterPrefix
  | .setter => setterPrefix

def accessCode : AccessKind → UInt8
  | .none => 0
  | .getter => 1
  | .setter => 2

def accessFromCode : UInt8 → AccessKind
  | 1 => .getter
  | 2 => .setter
  | _ => .none

/-- The stable helper name deliberately has no owner symbol ID component.
    The enum's fully-qualified owner scopes the helper at use sites. -/
def stableHelperName (access : AccessKind) (property : List UInt8) : List UInt8 :=
  accessPrefix access ++ property

structure PlaceholderParse where
  access : AccessKind
  classIDBits : Nat
  propertyBytes : List UInt8
deriving Repr, DecidableEq

def hasPrefixBytes (bytes expectedPrefix : List UInt8) : Bool :=
  bytes.take expectedPrefix.length == expectedPrefix

def selectAccess (bytes : List UInt8) (argumentCount : Nat) (symbolIsNil : Bool) : Option AccessKind :=
  if symbolIsNil && argumentCount == 1 && hasPrefixBytes bytes getterPrefix then
    some .getter
  else if symbolIsNil && argumentCount == 2 && hasPrefixBytes bytes setterPrefix then
    some .setter
  else
    none

/-- Split at the first separator, preserving every later separator in the suffix. -/
def splitAtFirst (needle : UInt8) : List UInt8 → Option (List UInt8 × List UInt8)
  | [] => none
  | byte :: rest =>
    if byte == needle then
      some ([], rest)
    else
      match splitAtFirst needle rest with
      | none => none
      | some (before, after) => some (byte :: before, after)

def unsignedDigitsValueLoop : List UInt8 → Nat → Option Nat
  | [], value => some value
  | byte :: rest, value =>
    if byte.toNat >= 48 && byte.toNat <= 57 then
      unsignedDigitsValueLoop rest (value * 10 + byte.toNat - 48)
    else
      none

def unsignedDigitsValue : List UInt8 → Option Nat
  | [] => none
  | bytes => unsignedDigitsValueLoop bytes 0

/-- Parse the same signed decimal shape as Swift's `Int32.init?(_:)`, but
    return the two's-complement bit pattern for transport in a machine word. -/
def parseInt32Bits : List UInt8 → Option Nat
  | [] => none
  | sign :: rest =>
    if sign == 43 then
      match unsignedDigitsValue rest with
      | none => none
      | some magnitude =>
        if magnitude <= 2147483647 then some magnitude else none
    else if sign == 45 then
      match unsignedDigitsValue rest with
      | none => none
      | some magnitude =>
        if magnitude <= 2147483648 then some ((4294967296 - magnitude) % 4294967296) else none
    else
      match unsignedDigitsValue (sign :: rest) with
      | none => none
      | some magnitude =>
        if magnitude <= 2147483647 then some magnitude else none

/-- Parse `$enumConstructorProperty$<owner>$<property>` and
    `$enumPropertySetter$<owner>$<property>` placeholders. The owner ID is
    only a lookup key in the caller's symbol table; the stable helper emitted
    from the parse is independent of that ID. -/
def parsePlaceholder (bytes : List UInt8) (argumentCount : Nat) (symbolIsNil : Bool) :
    Option PlaceholderParse :=
  match selectAccess bytes argumentCount symbolIsNil with
  | none => none
  | some access =>
    let remainder := bytes.drop (accessPrefix access).length
    match splitAtFirst dollarByte remainder with
    | none => none
    | some (digits, property) =>
      if property.isEmpty then
        none
      else
        match parseInt32Bits digits with
        | none => none
        | some classIDBits => some ⟨access, classIDBits, property⟩

structure RewritePlan where
  rewrite : Bool
  useExistingResult : Bool
  resultType : Nat
deriving Repr, DecidableEq

/-- Property lookup failure intentionally falls back to `Any`; setter
    temporaries are always `Unit`. -/
def temporaryResultType (access : AccessKind) (propertyTypeAvailable : Bool)
    (propertyType anyType unitType : Nat) : Nat :=
  match access with
  | .setter => unitType
  | .getter => if propertyTypeAvailable then propertyType else anyType
  | .none => 0

/-- Decide whether the placeholder can be rewritten and which result slot the
    rewritten call must use. An existing result always wins; otherwise the
    temporary type follows the accessor-specific rule above. Missing owner or
    helper resolution preserves the original instruction. -/
def planRewrite (access : AccessKind) (classIsEnum helperFound resultExists propertyTypeAvailable : Bool)
    (propertyType anyType unitType : Nat) : RewritePlan :=
  match access with
  | .none => ⟨false, false, 0⟩
  | .getter | .setter =>
    if !classIsEnum || !helperFound then
      ⟨false, false, 0⟩
    else if resultExists then
      ⟨true, true, 0⟩
    else
      ⟨true, false, temporaryResultType access propertyTypeAvailable propertyType anyType unitType⟩

theorem stable_helper_uses_access_prefix (access : AccessKind) (property : List UInt8) :
    stableHelperName access property = accessPrefix access ++ property := rfl

theorem getter_helper_shape (property : List UInt8) :
    stableHelperName .getter property = getterPrefix ++ property := rfl

theorem setter_helper_shape (property : List UInt8) :
    stableHelperName .setter property = setterPrefix ++ property := rfl

theorem unresolved_property_getter_falls_back_to_any (propertyType anyType unitType : Nat) :
    temporaryResultType .getter false propertyType anyType unitType = anyType := rfl

theorem resolved_property_getter_uses_property_type (propertyType anyType unitType : Nat) :
    temporaryResultType .getter true propertyType anyType unitType = propertyType := rfl

theorem setter_always_uses_unit (available : Bool) (propertyType anyType unitType : Nat) :
    temporaryResultType .setter available propertyType anyType unitType = unitType := rfl

theorem existing_getter_result_never_allocates (propertyTypeAvailable : Bool)
    (propertyType anyType unitType : Nat) :
    planRewrite .getter true true true propertyTypeAvailable propertyType anyType unitType =
      ⟨true, true, 0⟩ := rfl

theorem existing_setter_result_never_allocates (propertyTypeAvailable : Bool)
    (propertyType anyType unitType : Nat) :
    planRewrite .setter true true true propertyTypeAvailable propertyType anyType unitType =
      ⟨true, true, 0⟩ := rfl

theorem missing_helper_preserves_original (access : AccessKind) (classIsEnum resultExists : Bool)
    (propertyTypeAvailable : Bool) (propertyType anyType unitType : Nat) :
    (planRewrite access classIsEnum false resultExists propertyTypeAvailable propertyType anyType unitType).rewrite = false := by
  cases access <;> simp [planRewrite]

theorem non_enum_owner_preserves_original (access : AccessKind) (helperFound resultExists : Bool)
    (propertyTypeAvailable : Bool) (propertyType anyType unitType : Nat) :
    (planRewrite access false helperFound resultExists propertyTypeAvailable propertyType anyType unitType).rewrite = false := by
  cases access <;> simp [planRewrite]

theorem invalid_access_preserves_original (classIsEnum helperFound resultExists propertyTypeAvailable : Bool)
    (propertyType anyType unitType : Nat) :
    planRewrite .none classIsEnum helperFound resultExists propertyTypeAvailable propertyType anyType unitType =
      ⟨false, false, 0⟩ := rfl

private def getterCall (id property : String) : List UInt8 :=
  asciiBytes ("$enumConstructorProperty$" ++ id ++ "$" ++ property)

private def setterCall (id property : String) : List UInt8 :=
  asciiBytes ("$enumPropertySetter$" ++ id ++ "$" ++ property)

theorem getter_parse_extracts_id_and_property_instance :
    parsePlaceholder (getterCall "42" "rgb") 1 true =
      some ⟨.getter, 42, asciiBytes "rgb"⟩ := by
  native_decide

theorem setter_parse_extracts_id_and_property_instance :
    parsePlaceholder (setterCall "-1" "value") 2 true =
      some ⟨.setter, 4294967295, asciiBytes "value"⟩ := by
  native_decide

theorem property_may_contain_later_dollar_instance :
    parsePlaceholder (getterCall "7" "a$b") 1 true =
      some ⟨.getter, 7, asciiBytes "a$b"⟩ := by
  native_decide

theorem signed_decimal_boundaries_match_int32_instance :
    parseInt32Bits (asciiBytes "2147483647") = some 2147483647 ∧
    parseInt32Bits (asciiBytes "2147483648") = none ∧
    parseInt32Bits (asciiBytes "-2147483648") = some 2147483648 ∧
    parseInt32Bits (asciiBytes "-2147483649") = none ∧
    parseInt32Bits (asciiBytes "+42") = some 42 := by
  native_decide

theorem malformed_placeholders_are_rejected_instance :
    parsePlaceholder (getterCall "7" "") 1 true = none ∧
    parsePlaceholder (asciiBytes "$enumConstructorProperty$7rgb") 1 true = none ∧
    parsePlaceholder (asciiBytes "$enumConstructorProperty$x$rgb") 1 true = none ∧
    parsePlaceholder (getterCall "7" "rgb") 2 true = none ∧
    parsePlaceholder (setterCall "7" "rgb") 1 true = none ∧
    parsePlaceholder (getterCall "7" "rgb") 1 false = none := by
  native_decide

theorem getter_rewrite_plan_instances :
    planRewrite .getter true true false false 20 4 1 = ⟨true, false, 4⟩ ∧
    planRewrite .getter true true false true 20 4 1 = ⟨true, false, 20⟩ ∧
    planRewrite .setter true true false true 20 4 1 = ⟨true, false, 1⟩ := by
  native_decide

end ParserProofs.EnumConstructorPropertyCall
