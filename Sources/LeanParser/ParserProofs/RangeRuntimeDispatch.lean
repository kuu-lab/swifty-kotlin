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
  [ "toList", "forEach", "map", "mapIndexed", "mapNotNull", "filter", "filterIndexed",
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
    if arity > 0 then runtimeName kind (member ++ "_predicate")
    else runtimeName kind member .long
  | "start" => runtimeName kind "first" .long
  | "end" => runtimeName kind "last" .long
  | "firstOrNull" | "lastOrNull" =>
    if arity = 0 then runtimeName kind member .long
    else runtimeName kind (member ++ "_predicate")
  | "take" | "drop" | "sorted" => runtimeName kind member .longAndChar
  | "step" =>
    if arity = 0 then runtimeName kind member .longAndCharProgression
    else match kind with
      | .uintRange | .uintProgression | .ulongRange | .ulongProgression => none
      | .charRange | .charProgression => some "__kk_char_range_step"
      | _ => some "__kk_op_step"
  | _ => none

end ParserProofs.RangeRuntimeDispatch
