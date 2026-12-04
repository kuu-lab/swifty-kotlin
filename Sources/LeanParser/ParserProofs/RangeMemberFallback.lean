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

private def allowsResultFallback (member : String) (arity : Nat) : Bool :=
  match member with
  | "count" | "start" | "end" | "endInclusive" | "endExclusive"
  | "toList" | "reversed" | "sum" | "sorted" => arity == 0
  | "random" | "randomOrNull" | "step" | "first" | "last" | "firstOrNull" | "lastOrNull" => arity ≤ 1
  | "forEach" | "map" | "mapIndexed" | "mapNotNull" | "filter" | "filterIndexed" | "filterNot"
  | "reduce" | "reduceIndexed" | "find" | "findLast" | "any" | "all" | "none"
  | "take" | "drop" | "chunked" => arity == 1
  | "fold" | "foldIndexed" => arity == 2
  | "windowed" => isWindowedArity arity
  | _ => false

structure Eligibility where
  typedFallback : Bool
  sourceLookup : Bool
  resultFallback : Bool

def eligibility (receiver : Receiver) (member : String) (arity : Nat) : Eligibility :=
  let sourceMember := isSourceMember receiver member arity
  ⟨allowsTypedFallback receiver member sourceMember,
   sourceMember || allowsRandomSourceLookup receiver member,
   allowsResultFallback member arity⟩

theorem windowedResultFallback (receiver : Receiver) (arity : Nat) :
    (eligibility receiver "windowed" arity).resultFallback =
      (decide (1 ≤ arity) && decide (arity ≤ 3)) := rfl

end ParserProofs.RangeMemberFallback
