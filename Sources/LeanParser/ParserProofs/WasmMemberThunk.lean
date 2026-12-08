namespace ParserProofs.WasmMemberThunk

structure Thunk where
  helper : String
  arity : Nat
  deriving DecidableEq, Repr

private inductive Owner
  | set | list | collection | map | entry | any | other

private def classify (ancestor owner : String) : Owner :=
  match owner, ancestor with
  | "Set", _ | "MutableSet", _ | "AbstractSet", _ | "AbstractMutableSet", _
  | "HashSet", _ | "LinkedHashSet", _ => .set
  | "List", _ | "MutableList", _ | "AbstractList", _ | "AbstractMutableList", _
  | "ArrayList", _ | "LinkedList", _ => .list
  | "Collection", _ | "MutableCollection", _ | "AbstractCollection", _
  | "AbstractMutableCollection", _ | "Iterable", _ | "MutableIterable", _ => .collection
  | "Map", _ | "MutableMap", _ | "AbstractMap", _ | "AbstractMutableMap", _
  | "HashMap", _ | "LinkedHashMap", _ => .map
  | "Entry", "Map" | "MutableEntry", "MutableMap" => .entry
  | "Any", _ => .any
  | _, _ => .other

private def Owner.isIterable : Owner → Bool
  | .set | .list | .collection => true
  | _ => false

private def Owner.isCollection : Owner → Bool
  | .map => true
  | owner => owner.isIterable

private def knownThunk (owner : Owner) (member : String) : Option Thunk :=
  match owner, member with
  | .any, "equals" => some ⟨"__kk_wasm_identity_eq", 2⟩
  | _, "equals" => if owner.isCollection then some ⟨"__kk_wasm_elem_eq", 2⟩ else none
  | .any, "hashCode" => some ⟨"__kk_wasm_identity_hash", 1⟩
  | _, "hashCode" => if owner.isCollection then some ⟨"__kk_wasm_collection_hash", 1⟩ else none
  | .any, "toString" | .entry, "toString" => some ⟨"__kk_wasm_obj_to_string", 1⟩
  | _, "toString" => if owner.isCollection then some ⟨"__kk_wasm_obj_to_string", 1⟩ else none
  | _, "iterator" => if owner.isIterable then some ⟨"kk_iterable_iterator", 1⟩ else none
  | .map, "size" => some ⟨"__kk_map_size", 1⟩
  | _, "size" => if owner.isIterable then some ⟨"__kk_set_size", 1⟩ else none
  | .map, "isEmpty" => some ⟨"__kk_map_is_empty", 1⟩
  | _, "isEmpty" => if owner.isIterable then some ⟨"__kk_set_is_empty", 1⟩ else none
  | _, "contains" => if owner.isIterable then some ⟨"__kk_set_contains", 2⟩ else none
  | _, "containsAll" => if owner.isIterable then some ⟨"__kk_wasm_contains_all", 2⟩ else none
  | .map, "containsKey" => some ⟨"__kk_map_contains_key", 2⟩
  | .map, "containsValue" => some ⟨"__kk_map_contains_value", 2⟩
  | .map, "keys" => some ⟨"__kk_map_keys", 1⟩
  | .map, "values" => some ⟨"__kk_map_values", 1⟩
  | .map, "entries" => some ⟨"__kk_map_entries", 1⟩
  | .map, "get" => some ⟨"__kk_map_get", 2⟩
  | .list, "get" => some ⟨"__kk_list_get", 2⟩
  | .map, "put" => some ⟨"__kk_mutable_map_put", 3⟩
  | .set, "remove" => some ⟨"__kk_mutable_set_remove", 2⟩
  | .map, "remove" => some ⟨"__kk_mutable_map_remove", 2⟩
  | .map, "clear" => some ⟨"__kk_mutable_map_clear", 1⟩
  | _, "clear" => if owner.isIterable then some ⟨"__kk_mutable_set_clear", 1⟩ else none
  | .set, "add" => some ⟨"__kk_mutable_set_add", 2⟩
  | .list, "add" => some ⟨"__kk_mutable_list_add", 2⟩
  | .list, "subList" => some ⟨"kk_list_subList", 3⟩
  | .list, "indexOf" => some ⟨"__kk_list_index_of", 2⟩
  | .list, "lastIndexOf" => some ⟨"__kk_list_last_index_of", 2⟩
  | .entry, "key" | .entry, "component1" => some ⟨"__kk_pair_first", 1⟩
  | .entry, "value" | .entry, "component2" => some ⟨"__kk_pair_second", 1⟩
  | .entry, "setValue" => some ⟨"__kk_mutable_map_entry_setValue", 2⟩
  | _, _ => none

private def candidate (fqName : List String) : Option Thunk :=
  if fqName.head? == some "kotlin" then
    match fqName.reverse with
    | member :: owner :: ancestor :: _ => knownThunk (classify ancestor owner) member
    | _ => none
  else none

def select (fqName : List String) (parameterCount : Option Nat) : Option Thunk :=
  (candidate fqName).filter fun thunk =>
    parameterCount.all fun count => count + 1 == thunk.arity

theorem select_arity {fqName : List String} {parameterCount : Nat} {thunk : Thunk}
    (h : select fqName (some parameterCount) = some thunk) :
    thunk.arity = parameterCount + 1 := by
  cases hCandidate : candidate fqName with
  | none => simp [select, hCandidate, Option.filter] at h
  | some found =>
    by_cases arity : parameterCount + 1 = found.arity
    · simp [select, hCandidate, Option.filter, Option.all, arity] at h
      subst thunk
      exact arity.symm
    · simp [select, hCandidate, Option.filter, Option.all, arity] at h

theorem select_outside_kotlin {fqName : List String} (parameterCount : Option Nat)
    (h : fqName.head? ≠ some "kotlin") : select fqName parameterCount = none := by
  simp [select, candidate, h]

end ParserProofs.WasmMemberThunk
