set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.RangeMemberFallback

inductive Receiver where
  | other
  | intRange | longRange | charRange | uintRange | ulongRange
  | intProgression | longProgression | charProgression | uintProgression | ulongProgression

private def isWindowedArity (arity : Nat) : Bool :=
  1 ≤ arity && arity ≤ 3

private def intRangeSourceMember (member : String) (arity : Nat) : Bool :=
  match member with
  | "contains" => arity == 1
  | "first" | "last" => arity ≤ 1
  | "toList" | "average" | "sorted" | "forEach"
  | "map" | "mapIndexed" | "mapNotNull" | "filter" | "filterIndexed" | "filterNot"
  | "reduce" | "reduceIndexed" | "fold" | "foldIndexed" | "find" | "findLast"
  | "firstOrNull" | "lastOrNull" | "any" | "all" | "none"
  | "chunked" | "windowed" | "take" | "drop" | "random" | "randomOrNull" => true
  | _ => false

private def unsignedSourceMember (isProgression : Bool) (member : String) (arity : Nat) : Bool :=
  match member with
  | "first" | "last" => if isProgression then arity == 0 else arity > 0
  | "firstOrNull" | "lastOrNull" => arity ≤ 1
  | "iterator" | "isEmpty" | "toList" | "count" | "sum" | "reversed" => arity == 0
  | "map" | "mapIndexed" | "mapNotNull" | "filter" | "filterIndexed" | "filterNot"
  | "chunked" | "take" | "drop" | "step" | "contains" => arity == 1
  | "windowed" => isWindowedArity arity
  | "sorted" => !isProgression && arity == 0
  | "fold" | "foldIndexed" => !isProgression && arity == 2
  | "forEach" | "reduce" | "reduceIndexed" | "find" | "findLast" | "any" | "all" | "none" =>
    !isProgression && arity == 1
  | _ => false

private def isSourceMember (receiver : Receiver) (member : String) (arity : Nat) : Bool :=
  match receiver with
  | .intRange | .intProgression => intRangeSourceMember member arity
  | .uintRange | .ulongRange => unsignedSourceMember false member arity
  | .uintProgression | .ulongProgression => unsignedSourceMember true member arity
  | .longRange =>
    match member with
    | "contains" | "forEach" | "map" => arity == 1
    | _ => false
  | .charRange => member == "map" && arity == 1
  | .charProgression | .longProgression =>
    match member with
    | "map" => arity == 1
    | "first" | "firstOrNull" | "last" | "lastOrNull" => arity == 0
    | _ => false
  | _ => false

private def isMigrationMember : String → Bool
  | "iterator" | "step" | "take" | "drop" | "chunked" | "windowed" => true
  | _ => false

private def allowsTypedFallback (receiver : Receiver) (member : String) (sourceMember : Bool) : Bool :=
  match receiver with
  | .uintRange | .uintProgression => isMigrationMember member
  | .ulongRange | .ulongProgression => isMigrationMember member || sourceMember
  | .intRange | .longRange => sourceMember
  | _ => false

private def allowsRandomSourceLookup (receiver : Receiver) (member : String) : Bool :=
  match receiver with
  | .longRange | .charRange | .uintRange | .ulongRange =>
    member == "random" || member == "randomOrNull"
  | _ => false

end ParserProofs.RangeMemberFallback
end

section
namespace ParserProofs.RangeRuntimeDispatch

inductive Receiver where
  | intRange | longRange | charRange | uintRange | ulongRange
  | intProgression | longProgression | charProgression | uintProgression | ulongProgression
  | other
  deriving DecidableEq

private def Receiver.isULong : Receiver → Bool
  | .ulongRange | .ulongProgression => true
  | _ => false

private def unsignedRangeSourceMembers : List String :=
  [ "iterator", "chunked", "windowed", "take", "drop", "map", "mapIndexed", "mapNotNull",
    "filter", "filterIndexed", "filterNot", "forEach", "reduce", "reduceIndexed", "fold",
    "foldIndexed", "find", "findLast", "first_predicate", "firstOrNull_predicate",
    "last_predicate", "lastOrNull_predicate", "any", "all", "none", "contains", "isEmpty",
    "firstOrNull", "lastOrNull", "count", "sum", "reversed", "sorted", "toList" ]

private def unsignedProgressionSourceMembers : List String :=
  [ "first", "firstOrNull", "last", "lastOrNull", "iterator", "chunked", "windowed", "take",
    "drop", "map", "mapIndexed", "mapNotNull", "filter", "filterIndexed", "filterNot",
    "contains", "isEmpty", "count", "sum", "reversed", "toList" ]

private def intSourceMembers : List String :=
  [ "forEach", "map", "mapIndexed", "mapNotNull", "filter", "filterIndexed",
    "filterNot", "reduce", "reduceIndexed", "fold", "foldIndexed", "find", "findLast",
    "first_predicate", "firstOrNull", "firstOrNull_predicate", "last_predicate", "lastOrNull",
    "lastOrNull_predicate", "any", "all", "none", "chunked", "windowed", "take", "drop",
    "average", "sorted" ]

private inductive Specialization where
  | shared | long | longAndChar | longAndCharProgression
  deriving DecidableEq

private def runtimeName (kind : Receiver) (member : String)
    (specialization : Specialization := .shared) : Option String :=
  let shared := some ("__kk_range_" ++ member)
  match kind with
  | .charRange =>
    if specialization = .longAndChar ∨ specialization = .longAndCharProgression then some ("__kk_char_range_" ++ member)
    else shared
  | .charProgression =>
    if specialization = .longAndCharProgression then some ("__kk_char_range_" ++ member)
    else shared
  | .ulongRange | .ulongProgression =>
    let sourceMembers := if kind = .ulongRange then unsignedRangeSourceMembers
      else unsignedProgressionSourceMembers
    if sourceMembers.contains member || member == "average" then none
    else if member == "first" || member == "last" then shared
    else some ("__kk_ulong_range_" ++ member)
  | .uintRange =>
    if unsignedRangeSourceMembers.contains member || ["first", "last", "average"].contains member
    then none
    else some ("__kk_uint_range_" ++ member)
  | .uintProgression =>
    if unsignedProgressionSourceMembers.contains member then none
    else some ("__kk_uint_range_" ++ member)
  | .intRange | .intProgression =>
    if intSourceMembers.contains member then none else shared
  | .longRange | .longProgression =>
    if kind = .longProgression ∧ ["first", "firstOrNull", "last", "lastOrNull"].contains member then
      none
    else if specialization ≠ .shared then
      if ["first", "last", "count", "isEmpty", "reversed"].contains member then shared
      else some ("__kk_long_range_" ++ member)
    else shared
  | .other => shared

def linkName (kind : Receiver) (member : String) (arity : Int) : Option String :=
  match member with
  | "contains" | "sum" =>
    if kind.isULong then none else some ("__kk_range_" ++ member)
  | "isEmpty" | "count" | "mapIndexed" | "mapNotNull" | "filter" | "filterIndexed" | "filterNot"
  | "reduce" | "reduceIndexed" | "fold" | "foldIndexed" | "find" | "findLast" | "any" | "all"
  | "none" | "chunked" | "windowed" | "reversed" => runtimeName kind member
  | "endExclusive" => some "__kk_range_endExclusive"
  | "toList" => runtimeName kind member .longAndCharProgression
  | "iterator" | "forEach" | "map" | "average" => runtimeName kind member .long
  | "first" | "last" =>
    if arity > 0 then
      if kind.isULong then none else runtimeName kind (member ++ "_predicate")
    else runtimeName kind member .long
  | "start" => runtimeName kind "first" .long
  | "end" => runtimeName kind "last" .long
  | "firstOrNull" | "lastOrNull" =>
    if arity = 0 then runtimeName kind member .long
    else if kind.isULong then none else runtimeName kind (member ++ "_predicate")
  | "take" | "drop" | "sorted" => runtimeName kind member .longAndChar
  | "step" =>
    if arity = 0 then runtimeName kind member .longAndCharProgression
    else match kind with
      | .uintRange | .uintProgression | .ulongRange | .ulongProgression => none
      | .charRange | .charProgression => some "__kk_char_range_step"
      | _ => some "__kk_op_step"
  | _ => none

end ParserProofs.RangeRuntimeDispatch
end

section
namespace ParserProofs.RangeMemberFallback

private def runtimeReceiver : Receiver → Option RangeRuntimeDispatch.Receiver
  | .other => none
  | .intRange => some .intRange
  | .longRange => some .longRange
  | .charRange => some .charRange
  | .uintRange => some .uintRange
  | .ulongRange => some .ulongRange
  | .intProgression => some .intProgression
  | .longProgression => some .longProgression
  | .charProgression => some .charProgression
  | .uintProgression => some .uintProgression
  | .ulongProgression => some .ulongProgression

private def hasRuntimeRoute (receiver : Receiver) (member : String) (arity : Nat) : Bool :=
  (runtimeReceiver receiver).any (fun kind => (RangeRuntimeDispatch.linkName kind member (Int.ofNat arity)).isSome)

private def allowsResultFallback (receiver : Receiver) (member : String) (arity : Nat) : Bool :=
  match member with
  | "start" | "end" | "endInclusive" | "endExclusive" => arity == 0
  | "count" | "reversed" | "sum" | "sorted" | "toList" =>
    arity == 0 && hasRuntimeRoute receiver member arity
  | "firstOrNull" | "lastOrNull" =>
    arity ≤ 1 && hasRuntimeRoute receiver member arity
  | "first" | "last" =>
    arity == 0 || (arity == 1 && hasRuntimeRoute receiver member arity)
  | "random" | "randomOrNull" | "step" => arity ≤ 1
  | "mapIndexed" | "mapNotNull" | "filter" | "filterIndexed" | "filterNot"
  | "find" | "findLast" | "any" | "all" | "none"
  | "reduce" | "reduceIndexed" | "take" | "drop" | "chunked" =>
    -- The direct bootstrap call must have an ABI route. A suppressed
    -- source-owned link is not enough to synthesize a result type.
    arity == 1 && hasRuntimeRoute receiver member arity
  | "foldIndexed" => arity == 2 && hasRuntimeRoute receiver member arity
  | "forEach" | "map" => arity == 1
  | "fold" => arity == 2
  | "windowed" => isWindowedArity arity && hasRuntimeRoute receiver member arity
  | _ => false

structure Eligibility where
  typedFallback : Bool
  sourceLookup : Bool
  resultFallback : Bool

def eligibility (receiver : Receiver) (member : String) (arity : Nat) : Eligibility :=
  let sourceMember := isSourceMember receiver member arity
  ⟨allowsTypedFallback receiver member sourceMember,
   sourceMember || allowsRandomSourceLookup receiver member,
   allowsResultFallback receiver member arity⟩

theorem windowedResultFallback (receiver : Receiver) (arity : Nat) :
    (eligibility receiver "windowed" arity).resultFallback =
      ((decide (1 ≤ arity) && decide (arity ≤ 3)) && hasRuntimeRoute receiver "windowed" arity) := rfl

end ParserProofs.RangeMemberFallback
end
