import Std.Data.HashSet.Lemmas

section

/-!
# Android manifest merge (KUU-4947)

Models `mergeChild` in `CompilerCore/Driver/AndroidManifestMerger.swift`
over normalized trees: element keys are host-computed and interned (the
key rule — singleton, `android:name`, serialized nameless elements — is a
pure function of the element), removal paths are interned strings, and
attribute names/values are interned. The merge semantics are entirely in
the model:

- a child whose path is in the removal set leaves the parent unchanged
- a key matching an existing child recurses: existing attributes win,
  missing attributes are added, children merge in order
- a new key appends the child, preserving existing child order

Trees are encoded pre-order: each node carries its key id, attribute list
(as interned key/value id pairs), and ordered children.
-/

namespace ParserProofs

structure MMNode where
  keyId : Nat
  /-- Opaque payload: interned tag name, carried through the merge. -/
  nameId : Nat
  attrs : List (Nat × Nat)
  children : List MMNode
  deriving Repr

/-- Attribute merge: existing values win, missing keys are appended in the
    child's original attribute order. -/
def mmMergeAttrs (existing : List (Nat × Nat)) (additions : List (Nat × Nat)) : List (Nat × Nat) :=
  existing ++ additions.filter (fun (k, _) => existing.all (fun (k2, _) => k2 != k))

private def mmMergeAttrsFast (existing : List (Nat × Nat)) (additions : List (Nat × Nat)) :
    List (Nat × Nat) :=
  let keys := Std.HashSet.ofList (existing.map Prod.fst)
  existing ++ additions.filter (fun entry => !keys.contains entry.1)

@[csimp] private theorem mmMergeAttrs_eq_fast : @mmMergeAttrs = @mmMergeAttrsFast := by
  funext existing additions
  simp only [mmMergeAttrs, mmMergeAttrsFast]
  congr 1
  apply List.filter_congr
  intro entry _
  apply Bool.eq_iff_iff.mpr
  simp only [Bool.not_eq_true', List.all_eq_true, bne_iff_ne, Prod.forall,
    Std.HashSet.contains_ofList, List.contains_eq_mem, decide_eq_false_iff_not,
    List.mem_map, Prod.exists]
  constructor
  · rintro hall ⟨k2, v2, hin, heq⟩
    exact hall k2 v2 hin heq
  · intro hfalse k2 v2 hin heq
    exact hfalse ⟨k2, v2, hin, heq⟩

/-- Path membership test. Paths are encoded as lists of key ids. -/
def mmPathIn (path : List Nat) (removals : List (List Nat)) : Bool :=
  removals.contains path

/-- Boolean equality over trees, bounded by fuel (structural mutual
    recursion is not accepted directly; fuel always suffices in practice). -/
def mmBeqF : Nat → MMNode → MMNode → Bool
  | 0, _, _ => false
  | fuel + 1, a, b =>
    a.keyId == b.keyId && a.nameId == b.nameId && a.attrs == b.attrs && mmListBeqF fuel a.children b.children
where
  mmListBeqF : Nat → List MMNode → List MMNode → Bool
    | _, [], [] => true
    | 0, _, _ => false
    | fuel + 1, x :: xs, y :: ys => mmBeqF (fuel + 1) x y && mmListBeqF fuel xs ys
    | _, _, _ => false

def mmBeq (a b : MMNode) : Bool := mmBeqF 100000 a b

instance : BEq MMNode where beq := mmBeq

/-- First index whose key matches, if any. -/
def mmFirstMatch : List MMNode → Nat → Nat → Option Nat
  | [], _, _ => none
  | c :: rest, k, idx =>
    if c.keyId == k then some idx else mmFirstMatch rest k (idx + 1)

mutual
/-- Merge one child into the parent node. `fuel` bounds recursion; the entry
    point passes the combined tree size, which always suffices because each
    recursive step strictly descends into subnodes. -/
def mmMergeChildF (fuel : Nat) (child : MMNode) (parent : MMNode) (path : List Nat) (removals : List (List Nat)) : MMNode :=
  match fuel with
  | 0 => parent
  | fuel' + 1 =>
    let childPath := path ++ [child.keyId]
    if mmPathIn childPath removals then parent
    else
      match mmFirstMatch parent.children child.keyId 0 with
      | none => { parent with children := parent.children ++ [child] }
      | some idx =>
        match parent.children[idx]? with
        | none => parent
        | some existing =>
          let mergedAttrs := mmMergeAttrs existing.attrs child.attrs
          let withAttrs : MMNode := { existing with attrs := mergedAttrs }
          let merged := mmMergeChildrenF fuel' child.children withAttrs childPath removals
          { parent with children := parent.children.set idx merged }

/-- Merge a list of children into the parent, in order. -/
def mmMergeChildrenF (fuel : Nat) (children : List MMNode) (parent : MMNode) (path : List Nat) (removals : List (List Nat)) : MMNode :=
  match fuel with
  | 0 => parent
  | fuel' + 1 =>
    match children with
    | [] => parent
    | c :: rest => mmMergeChildrenF fuel' rest (mmMergeChildF fuel' c parent path removals) path removals
end

/-- Merge one child into the parent node. `fuel` must bound the total node
    visits; the host passes the combined node count (each recursion level
    consumes strictly more than one unit). -/
def mmMergeChild (fuel : Nat) (child : MMNode) (parent : MMNode) (path : List Nat) (removals : List (List Nat)) : MMNode :=
  mmMergeChildF fuel child parent path removals

/-- Merge a list of children into the parent, in order. -/
def mmMergeChildren (fuel : Nat) (children : List MMNode) (parent : MMNode) (path : List Nat) (removals : List (List Nat)) : MMNode :=
  mmMergeChildrenF fuel children parent path removals

end ParserProofs

end

section

namespace ParserProofs.ManifestResolution

def substituteApplicationID (applicationID : String) (pieces : List String) : String :=
  String.intercalate applicationID pieces

def isClassAttribute (element attributeName : String) : Bool :=
  ["activity", "activity-alias", "service", "receiver", "provider", "application",
    "instrumentation"].contains element &&
  ["android:name", "android:targetActivity", "android:backupAgent"].contains attributeName

def qualify (packageName element attributeName value : String) (leadingDot anyDot : Bool) : String :=
  if !isClassAttribute element attributeName then value
  else if leadingDot then packageName ++ value
  else if anyDot || value.isEmpty then value
  else packageName ++ "." ++ value

theorem substitution_without_match (applicationID value : String) :
    substituteApplicationID applicationID [value] = value := rfl

theorem qualify_nonclass (packageName element attributeName value : String) (leadingDot anyDot : Bool)
    (h : isClassAttribute element attributeName = false) :
    qualify packageName element attributeName value leadingDot anyDot = value := by
  simp [qualify, h]

theorem qualify_empty (packageName element attributeName : String) (anyDot : Bool) :
    qualify packageName element attributeName "" false anyDot = "" := by
  have empty : "".isEmpty = true := rfl
  simp [qualify, empty]

theorem qualify_leading_dot (packageName element attributeName value : String) (anyDot : Bool)
    (h : isClassAttribute element attributeName = true) :
    qualify packageName element attributeName value true anyDot = packageName ++ value := by
  simp [qualify, h]

theorem qualify_internal_dot (packageName element attributeName value : String) :
    qualify packageName element attributeName value false true = value := by
  simp [qualify]

end ParserProofs.ManifestResolution

end
