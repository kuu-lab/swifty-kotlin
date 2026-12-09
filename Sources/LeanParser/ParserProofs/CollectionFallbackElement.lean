namespace ParserProofs.CollectionFallbackElement

structure Nominal where
  isMap : Bool
  argumentCount : Nat
  firstArgument : Option UInt64
  secondArgument : Option UInt64
  primitiveElement : Option UInt64

inductive Node where
  | ignored
  | intersection (parts : List Nat)
  | parameter (bounds : List Nat)
  | nominal (candidate : Nominal)

inductive Selection where
  | element (type : UInt64)
  | entry (key value : UInt64)
  deriving DecidableEq

private def firstNominal (nodes : Array Node) :
    Nat → List Nat → Array (Option Nat) → Nat → Option Nominal
  | 0, _, _, _ => none
  | _ + 1, [], _, _ => none
  | fuel + 1, index :: pending, visited, generation =>
    match nodes[index]? with
    | some (.nominal candidate) => some candidate
    | some (.intersection parts) =>
      if visited[index]?.join == some generation then
        firstNominal nodes fuel pending visited generation
      else
        firstNominal nodes fuel (parts ++ pending) (visited.set! index (some generation)) generation
    | some (.parameter bounds) =>
      if visited[index]?.join.isSome then
        firstNominal nodes fuel pending visited generation
      else
        firstNominal nodes fuel (bounds ++ pending) (visited.set! index (some generation)) (generation + 1)
    | _ => firstNominal nodes fuel pending visited generation

private def selectNominal (candidate : Nominal) (any : UInt64) (hasEntry : Bool) : Selection :=
  if candidate.isMap && candidate.argumentCount == 2 then
    if hasEntry then
      .entry (candidate.firstArgument.getD any) (candidate.secondArgument.getD any)
    else
      .element any
  else if candidate.argumentCount == 0 then
    .element (candidate.primitiveElement.getD any)
  else
    .element (candidate.firstArgument.getD any)

def select (nodes : Array Node) (any : UInt64) (rangeElement : Option UInt64)
    (hasEntry : Bool) : Selection :=
  match rangeElement with
  | some type => .element type
  | none =>
    let (edges, parameters) := nodes.foldl (fun (edges, parameters) node =>
      match node with
      | .intersection parts => (edges + parts.length, parameters)
      | .parameter bounds => (edges + bounds.length, parameters + 1)
      | _ => (edges, parameters)) (0, 0)
    -- Intersections can be re-entered after visiting another parameter.
    -- Each edge enters the worklist at most once per set of seen parameters.
    let visits := 1 + edges * (parameters + 1)
    match firstNominal nodes visits [0] (Array.replicate nodes.size none) 0 with
    | some candidate => selectNominal candidate any hasEntry
    | none => .element any

theorem range_precedes_nominal (nodes : Array Node) (any type : UInt64) (hasEntry : Bool) :
    select nodes any (some type) hasEntry = .element type := rfl

example : select #[.parameter [1, 3], .parameter [0, 2],
    .nominal ⟨false, 1, some 5, none, none⟩, .nominal ⟨false, 1, some 9, none, none⟩]
    0 none false = .element 5 := by decide

example : select #[.intersection [1, 2], .nominal ⟨false, 1, none, none, none⟩,
    .nominal ⟨false, 1, some 9, none, none⟩] 0 none false = .element 0 := by decide

example : select #[.nominal ⟨true, 2, none, some 9, none⟩] 0 none true = .entry 0 9 := by decide

example : select #[.nominal ⟨true, 2, some 5, some 9, none⟩] 0 none false = .element 0 := by decide

example : select #[.intersection [1, 2], .parameter [0, 3],
    .nominal ⟨false, 1, some 5, none, none⟩, .nominal ⟨false, 1, some 9, none, none⟩]
    0 none false = .element 5 := by decide

end ParserProofs.CollectionFallbackElement
