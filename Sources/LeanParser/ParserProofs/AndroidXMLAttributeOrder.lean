import Std

namespace ParserProofs.AndroidXMLAttributeOrder

inductive Rank where
  | namespaceDeclaration
  | manifestIdentity
  | other
  deriving DecidableEq

def rank (name : List UInt8) : Rank :=
  if "xmlns".toUTF8.data.toList.isPrefixOf name then .namespaceDeclaration
  else if name == "package".toUTF8.data.toList || name == "android:name".toUTF8.data.toList then
    .manifestIdentity
  else .other

def groupByRank (entries : List (Rank × α)) : List (Rank × α) :=
  entries.filter (fun e => decide (e.1 = .namespaceDeclaration)) ++
    entries.filter (fun e => decide (e.1 = .manifestIdentity)) ++
    entries.filter (fun e => decide (e.1 = .other))

def orderedIndices (names : List (List UInt8)) : List Nat :=
  (groupByRank (names.zipIdx.map fun (name, index) => (rank name, index))).map Prod.snd

theorem groupByRank_preservesTies (entries : List (Rank × α)) (r : Rank) :
    (groupByRank entries).filter (fun e => decide (e.1 = r)) =
      entries.filter (fun e => decide (e.1 = r)) := by
  have intersect (a b : Rank) :
      (fun e : Rank × α => decide (e.1 = a) && decide (e.1 = b)) =
        if a = b then (fun e => decide (e.1 = a)) else (fun _ => false) := by
    funext e
    rcases e with ⟨rank, value⟩
    cases a <;> cases b <;> cases rank <;> rfl
  have empty : entries.filter (fun _ => false) = [] := by simp
  simp only [groupByRank, List.filter_append, List.filter_filter, intersect]
  cases r <;> simp [empty]

theorem groupByRank_perm (entries : List (Rank × α)) : List.Perm (groupByRank entries) entries := by
  induction entries with
  | nil => simp [groupByRank]
  | cons entry entries ih =>
    rcases entry with ⟨r, value⟩
    cases r <;> simp [groupByRank] at ih ⊢
    · exact ih
    · exact List.perm_middle.trans (ih.cons _)
    · rw [← List.append_assoc]
      apply List.perm_middle.trans
      simpa only [List.append_assoc, List.perm_cons] using ih

theorem orderedIndices_perm (names : List (List UInt8)) :
    List.Perm (orderedIndices names) (names.zipIdx.map Prod.snd) := by
  simpa [orderedIndices, List.map_map, Function.comp_def] using
    (groupByRank_perm (names.zipIdx.map fun (name, index) => (rank name, index))).map Prod.snd

end ParserProofs.AndroidXMLAttributeOrder
