set_option warningAsError true

namespace ParserProofs.MavenManagedVersions

abbrev MVBytes := List UInt8
abbrev MVModule := MVBytes × MVBytes
abbrev MVEntry := MVModule × MVBytes
abbrev MVEntries := List MVEntry
abbrev MVBoms := List MVEntries

def mvLookup (module : MVModule) : MVEntries → Option MVBytes
  | [] => none
  | (key, value) :: rest =>
    if key == module then some value else mvLookup module rest

/-- Insert one entry, replacing an earlier entry for the same module.  Later
    explicit declarations therefore win inside one POM as well as over the parent. -/
def mvUpsert (entries : MVEntries) (entry : MVEntry) : MVEntries :=
  entry :: entries.filter fun existing => existing.1 != entry.1

def mvExplicitBase (inherited explicit : MVEntries) : MVEntries :=
  explicit.foldl mvUpsert inherited

def mvAddImported (base entries : MVEntries) : MVEntries → MVEntries
  | [] => entries
  | entry :: rest =>
    if (mvLookup entry.1 base).isSome || (mvLookup entry.1 entries).isSome then
      mvAddImported base entries rest
    else
      mvAddImported base (entry :: entries) rest

def mvImportBoms (base : MVEntries) (imported : MVEntries) : MVBoms → MVEntries
  | [] => imported
  | bom :: rest => mvImportBoms base (mvAddImported base imported bom) rest

/-- The first list is inherited parent management, the second is this POM's
    explicit declarations in document order, and the BOM lists are in import order. -/
def mvMerge (inherited explicit : MVEntries) (boms : MVBoms) : MVEntries :=
  let base := mvExplicitBase inherited explicit
  base ++ mvImportBoms base [] boms

theorem mvExplicit_overrides_inherited_and_blocks_bom
    (module : MVModule) (inheritedVersion explicitVersion bomVersion : MVBytes) :
    mvLookup module (mvMerge [(module, inheritedVersion)] [(module, explicitVersion)] [[(module, bomVersion)]]) =
      some explicitVersion := by
  simp [mvMerge, mvImportBoms, mvAddImported, mvExplicitBase, mvUpsert, mvLookup]

theorem mvInherited_without_explicit_blocks_bom
    (module : MVModule) (inheritedVersion bomVersion : MVBytes) :
    mvLookup module (mvMerge [(module, inheritedVersion)] [] [[(module, bomVersion)]]) =
      some inheritedVersion := by
  simp [mvMerge, mvImportBoms, mvAddImported, mvExplicitBase, mvUpsert, mvLookup]

theorem mvFirst_imported_bom_wins
    (module : MVModule) (firstVersion secondVersion : MVBytes) :
    mvLookup module (mvMerge [] [] [[(module, firstVersion)], [(module, secondVersion)]]) =
      some firstVersion := by
  simp [mvMerge, mvImportBoms, mvAddImported, mvExplicitBase, mvUpsert, mvLookup]

private def mvBytes (text : String) : MVBytes := text.toUTF8.toList
private def mvModule (group artifact : String) : MVModule := (mvBytes group, mvBytes artifact)
private def mvEntry (group artifact version : String) : MVEntry := (mvModule group artifact, mvBytes version)

theorem mvMerge_representative_precedence_order :
    mvLookup (mvModule "g" "m")
      (mvMerge [mvEntry "g" "m" "parent"] [mvEntry "g" "m" "child"]
        [[mvEntry "g" "m" "bom1", mvEntry "g" "bom" "first"], [mvEntry "g" "bom" "second"]]) =
        some (mvBytes "child") ∧
    mvLookup (mvModule "g" "parent-only")
      (mvMerge [mvEntry "g" "parent-only" "parent"] [] [[mvEntry "g" "parent-only" "bom"]]) =
        some (mvBytes "parent") ∧
    mvLookup (mvModule "g" "bom")
      (mvMerge [mvEntry "g" "m" "parent"] [mvEntry "g" "m" "child"]
        [[mvEntry "g" "m" "bom1", mvEntry "g" "bom" "first"], [mvEntry "g" "bom" "second"]]) =
        some (mvBytes "first") := by
  native_decide

end ParserProofs.MavenManagedVersions
