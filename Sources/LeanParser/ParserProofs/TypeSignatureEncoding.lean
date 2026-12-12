import ParserProofs.GeneratedEnumCodes

set_option warningAsError true

namespace ParserProofs.TypeSignatureEncoding

inductive Nullability where
  | nonNull | nullable | platform

def wrap (tag body : String) : String := tag ++ "<" ++ body ++ ">"

def applyNullability (preservePlatform : Bool) (nullability : Nullability) (body : String) : String :=
  match nullability with
  | .nonNull => body
  | .nullable => wrap "Q" body
  | .platform => wrap (if preservePlatform then "P" else "Q") body

def nullabilityOfTag : UInt64 → Option Nullability
  | tag =>
    if tag == ParserProofs.GeneratedEnumCodes.nullabilityNonNull.toUInt64 then some .nonNull
    else if tag == ParserProofs.GeneratedEnumCodes.nullabilityNullable.toUInt64 then some .nullable
    else if tag == ParserProofs.GeneratedEnumCodes.nullabilityPlatformType.toUInt64 then some .platform
    else none

def usesUnderlyingType (nullability : Nullability) (unbox preservePlatform : Bool) : Bool :=
  unbox && match nullability with
    | .nonNull => true
    | .nullable => false
    | .platform => preservePlatform

theorem nullable_value_class_stays_boxed (unbox preservePlatform : Bool) :
    usesUnderlyingType .nullable unbox preservePlatform = false := by
  cases unbox <;> rfl

theorem platform_value_class_uses_underlying_only_if_preserved (preservePlatform : Bool) :
    usesUnderlyingType .platform true preservePlatform = preservePlatform := rfl

def primitive (tag : UInt64) : Option String :=
  ParserProofs.GeneratedEnumCodes.typeSignaturePrimitiveCode tag.toNat

def namedClass (components : List String) : String := ".".intercalate components

def missingClass (symbol : Int) : String := "sym" ++ toString symbol

def classType (name : String) (arguments : List String) : String :=
  "L" ++ (if arguments.isEmpty then name else wrap name (",".intercalate arguments)) ++ ";"

def functionType (contexts : List String) (receiver : Option String) (parameters : List String)
    (result : String) (isSuspend isCallableReference : Bool) : String :=
  let functionPrefix := (if isCallableReference then "K" else "") ++ (if isSuspend then "SF" else "F")
  let contextPart := if contexts.isEmpty then [] else [wrap ("C" ++ toString contexts.length)
    (",".intercalate contexts)]
  let receiverPart := (receiver.map ("R" ++ ·)).toList
  wrap (functionPrefix ++ toString parameters.length) (",".intercalate (contextPart ++ receiverPart ++
    parameters ++ [result]))

def typeParameter (symbol : Int) : String := "T" ++ toString symbol

def valueClass (underlying : String) : String := wrap "VC" underlying

def kClass (argument : String) : String := wrap "KC" argument

def intersection (parts : List String) : String := wrap "X" ("&".intercalate parts)

def covariant (argument : String) : String := wrap "O" argument

def contravariant (argument : String) : String := wrap "N" argument

theorem platform_erases_to_nullable (body : String) :
    applyNullability false .platform body = applyNullability true .nullable body := rfl

theorem preserved_platform_wraps_underlying (body : String) :
    applyNullability true .platform (valueClass body) = "P<" ++ valueClass body ++ ">" := rfl

example :
    functionType ["I", "Q<J>"] (some "L例.Box;") ["KC<T-12>", "X<A&N>"] "U" true true =
      "KSF2<C2<I,Q<J>>,RL例.Box;,KC<T-12>,X<A&N>,U>" := by decide

example :
    classType (namedClass ["例", "Box"]) ["I", covariant "Q<J>", contravariant "U", "*"] =
      "L例.Box<I,O<Q<J>>,N<U>,*>;" := by decide

end ParserProofs.TypeSignatureEncoding
