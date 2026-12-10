set_option warningAsError true

namespace ParserProofs.KlibIrFlags

inductive Visibility where
  | internal
  | «private»
  | «protected»
  | «public»
  | privateToThis
  | local
  deriving Repr, DecidableEq

inductive Modality where
  | final
  | open
  | abstract
  | sealed
  deriving Repr, DecidableEq

inductive ClassKind where
  | «class»
  | interface
  | enumClass
  | enumEntry
  | annotationClass
  | object
  | companionObject
  deriving Repr, DecidableEq

inductive MemberKind where
  | declaration
  | fakeOverride
  | delegation
  | synthesized
  deriving Repr, DecidableEq

inductive Variance where
  | «in»
  | out
  | invariant
  deriving Repr, DecidableEq

/-- Boolean decisions exposed by `IrFlags`. Aliased bits are intentionally
    repeated under each declaration-specific public name. -/
structure DecodedFlags where
  visibility : Visibility
  modality : Modality
  classKind : ClassKind
  memberKind : MemberKind
  typeParameterVariance : Variance
  isData : Bool
  isExpectClass : Bool
  isValueClass : Bool
  isFunInterface : Bool
  isOperator : Bool
  isInfix : Bool
  isInline : Bool
  isTailrec : Bool
  isExternalFunction : Bool
  isSuspend : Bool
  isExpectFunction : Bool
  hasNonStableParameterNames : Bool
  isPrimaryConstructor : Bool
  isVar : Bool
  isConst : Bool
  isExpectProperty : Bool
  isInlineAccessor : Bool
  isReified : Bool
  isActual : Bool
  isFinalField : Bool
  isStaticField : Bool
  isFakeOverrideField : Bool
  isLocalVar : Bool
  deriving Repr, DecidableEq

def bit (raw : UInt64) (index : Nat) : Bool :=
  (raw >>> UInt64.ofNat index) &&& 1 == 1

def visibilityBits (raw : UInt64) : UInt64 :=
  (raw >>> 1) &&& 7

def modalityBits (raw : UInt64) : UInt64 :=
  (raw >>> 4) &&& 3

def classKindBits (raw : UInt64) : UInt64 :=
  (raw >>> 6) &&& 7

def memberKindBits (raw : UInt64) : UInt64 :=
  (raw >>> 6) &&& 3

def varianceBits (raw : UInt64) : UInt64 :=
  (raw >>> 1) &&& 3

/-- Visibility occupies bits 1–3. Encodings 6 and 7 are outside the Kotlin IR
    enum and retain the legacy Swift fallback to public. -/
def decodeVisibility (raw : UInt64) : Visibility :=
  let value := visibilityBits raw
  if value == 0 then .internal
  else if value == 1 then .«private»
  else if value == 2 then .«protected»
  else if value == 3 then .«public»
  else if value == 4 then .privateToThis
  else if value == 5 then .local
  else .«public»

/-- Modality occupies bits 4–5. The two-bit encoding is exhaustive; the final
    fallback is retained for compatibility with the previous total decoder. -/
def decodeModality (raw : UInt64) : Modality :=
  let value := modalityBits raw
  if value == 1 then .open
  else if value == 2 then .abstract
  else if value == 3 then .sealed
  else .final

/-- Class kind occupies bits 6–8. Encoding 7 is outside the Kotlin IR enum and
    falls back to class. -/
def decodeClassKind (raw : UInt64) : ClassKind :=
  let value := classKindBits raw
  if value == 1 then .interface
  else if value == 2 then .enumClass
  else if value == 3 then .enumEntry
  else if value == 4 then .annotationClass
  else if value == 5 then .object
  else if value == 6 then .companionObject
  else .«class»

/-- Member kind occupies bits 6–7. The two-bit encoding is exhaustive; the
    declaration fallback is retained for compatibility with the previous total
    decoder. -/
def decodeMemberKind (raw : UInt64) : MemberKind :=
  let value := memberKindBits raw
  if value == 1 then .fakeOverride
  else if value == 2 then .delegation
  else if value == 3 then .synthesized
  else .declaration

/-- Type-parameter variance occupies bits 1–2. Encoding 3 is outside the
    Kotlin IR enum and falls back to invariant. -/
def decodeVariance (raw : UInt64) : Variance :=
  let value := varianceBits raw
  if value == 0 then .«in»
  else if value == 1 then .out
  else .invariant

def decode (raw : UInt64) : DecodedFlags :=
  { visibility := decodeVisibility raw
    modality := decodeModality raw
    classKind := decodeClassKind raw
    memberKind := decodeMemberKind raw
    typeParameterVariance := decodeVariance raw
    isData := bit raw 10
    isExpectClass := bit raw 12
    isValueClass := bit raw 13
    isFunInterface := bit raw 14
    isOperator := bit raw 8
    isInfix := bit raw 9
    isInline := bit raw 10
    isTailrec := bit raw 11
    isExternalFunction := bit raw 12
    isSuspend := bit raw 13
    isExpectFunction := bit raw 14
    hasNonStableParameterNames := bit raw 15
    isPrimaryConstructor := bit raw 15
    isVar := bit raw 8
    isConst := bit raw 11
    isExpectProperty := bit raw 16
    isInlineAccessor := bit raw 8
    isReified := bit raw 3
    isActual := bit raw 4
    isFinalField := bit raw 4
    isStaticField := bit raw 6
    isFakeOverrideField := bit raw 7
    isLocalVar := bit raw 1 }

example : (decode ((0 : UInt64) <<< 1)).visibility = .internal := by native_decide
example : (decode ((1 : UInt64) <<< 1)).visibility = .«private» := by native_decide
example : (decode ((2 : UInt64) <<< 1)).visibility = .«protected» := by native_decide
example : (decode ((3 : UInt64) <<< 1)).visibility = .«public» := by native_decide
example : (decode ((4 : UInt64) <<< 1)).visibility = .privateToThis := by native_decide
example : (decode ((5 : UInt64) <<< 1)).visibility = .local := by native_decide
example : (decode ((6 : UInt64) <<< 1)).visibility = .«public» := by native_decide
example : (decode ((7 : UInt64) <<< 1)).visibility = .«public» := by native_decide

example : (decode ((0 : UInt64) <<< 4)).modality = .final := by native_decide
example : (decode ((1 : UInt64) <<< 4)).modality = .open := by native_decide
example : (decode ((2 : UInt64) <<< 4)).modality = .abstract := by native_decide
example : (decode ((3 : UInt64) <<< 4)).modality = .sealed := by native_decide

example : (decode ((0 : UInt64) <<< 6)).classKind = .«class» := by native_decide
example : (decode ((1 : UInt64) <<< 6)).classKind = .interface := by native_decide
example : (decode ((2 : UInt64) <<< 6)).classKind = .enumClass := by native_decide
example : (decode ((3 : UInt64) <<< 6)).classKind = .enumEntry := by native_decide
example : (decode ((4 : UInt64) <<< 6)).classKind = .annotationClass := by native_decide
example : (decode ((5 : UInt64) <<< 6)).classKind = .object := by native_decide
example : (decode ((6 : UInt64) <<< 6)).classKind = .companionObject := by native_decide
example : (decode ((7 : UInt64) <<< 6)).classKind = .«class» := by native_decide

example : (decode ((0 : UInt64) <<< 6)).memberKind = .declaration := by native_decide
example : (decode ((1 : UInt64) <<< 6)).memberKind = .fakeOverride := by native_decide
example : (decode ((2 : UInt64) <<< 6)).memberKind = .delegation := by native_decide
example : (decode ((3 : UInt64) <<< 6)).memberKind = .synthesized := by native_decide

example : (decode ((0 : UInt64) <<< 1)).typeParameterVariance = .«in» := by native_decide
example : (decode ((1 : UInt64) <<< 1)).typeParameterVariance = .out := by native_decide
example : (decode ((2 : UInt64) <<< 1)).typeParameterVariance = .invariant := by native_decide
example : (decode ((3 : UInt64) <<< 1)).typeParameterVariance = .invariant := by native_decide

example : (decode ((1 : UInt64) <<< 10)).isData = true := by native_decide
example : (decode ((1 : UInt64) <<< 10)).isInline = true := by native_decide
example : (decode ((1 : UInt64) <<< 9)).isData = false := by native_decide
example : (decode ((1 : UInt64) <<< 11)).isData = false := by native_decide
example : (decode ((1 : UInt64) <<< 15)).hasNonStableParameterNames = true := by native_decide
example : (decode ((1 : UInt64) <<< 15)).isPrimaryConstructor = true := by native_decide
example : (decode ((1 : UInt64) <<< 8)).isOperator = true := by native_decide
example : (decode ((1 : UInt64) <<< 8)).isVar = true := by native_decide
example : (decode ((1 : UInt64) <<< 8)).isInlineAccessor = true := by native_decide
example : (decode ((1 : UInt64) <<< 16)).isExpectProperty = true := by native_decide
example : (decode ((1 : UInt64) <<< 16)).hasNonStableParameterNames = false := by native_decide

end ParserProofs.KlibIrFlags
