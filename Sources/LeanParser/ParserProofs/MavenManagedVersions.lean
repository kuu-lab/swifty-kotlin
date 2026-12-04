set_option warningAsError true

namespace ParserProofs.MavenManagedVersions

/-- A managed-version association entry. Keys are interned Maven module IDs and
values are interned version strings; the model depends only on equality. -/
abbrev MVEntry := Nat × Nat

/-- Priority-ordered association list for Maven dependency management.

The current POM's explicit entries precede inherited parent entries, so first-hit
lookup makes an explicit declaration override the inherited value. Both precede
the ordered, already-resolved BOM entries, so BOMs can only supply keys that are
not already determined. Concatenating BOMs in import order likewise makes the
first BOM definition win. -/
def mvMerge (inherited explicit : List MVEntry) (boms : List (List MVEntry)) : List MVEntry :=
  explicit ++ inherited ++ boms.flatten

/-- The explicit declaration is the value returned whenever one exists, even if
the parent or any BOM manages the same module. -/
theorem mvExplicit_overrides_inherited_and_boms
    (inherited explicit : List MVEntry) (boms : List (List MVEntry)) (key value : Nat)
    (hit : explicit.lookup key = some value) :
    (mvMerge inherited explicit boms).lookup key = some value := by
  simp [mvMerge, List.lookup_append, hit]

/-- Every key already determined by the current POM or by inheritance is immune
to imported BOM entries. -/
theorem mvNonBOM_key_unchanged_by_boms
    (inherited explicit : List MVEntry) (boms : List (List MVEntry)) (key value : Nat)
    (hit : (explicit ++ inherited).lookup key = some value) :
    (mvMerge inherited explicit boms).lookup key = some value := by
  rw [mvMerge, List.lookup_append, hit]
  rfl

/-- When neither the current POM nor the parent determines a key, the merged
result is exactly the first-hit lookup in the import-ordered BOM sequence. -/
theorem mvMissing_key_uses_import_ordered_boms
    (inherited explicit : List MVEntry) (boms : List (List MVEntry)) (key : Nat)
    (missing : (explicit ++ inherited).lookup key = none) :
    (mvMerge inherited explicit boms).lookup key = boms.flatten.lookup key := by
  rw [mvMerge, List.lookup_append, missing]
  rfl

/-- First-hit lookup over the flattened BOM sequence is the first definition:
all entries before the hit are for different modules. -/
theorem mvBOM_lookup_is_first_definition
    (boms : List (List MVEntry)) (key value : Nat)
    (hit : boms.flatten.lookup key = some value) :
    ∃ before after, boms.flatten = before ++ (key, value) :: after ∧
      ∀ entry ∈ before, key != entry.1 := by
  exact List.lookup_eq_some_iff.mp hit

end ParserProofs.MavenManagedVersions
