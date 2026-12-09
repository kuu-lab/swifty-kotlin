namespace ParserProofs.ListViewCheckTargets

private def owners : List String :=
  ["List", "MutableList", "Collection", "MutableCollection",
   "Iterable", "MutableIterable", "AbstractList", "AbstractMutableList"]

private def selfCheckingMembers : List String :=
  ["get", "set", "add", "removeAt", "subList"]

def memberNeedsCheck (owner member : String) : Bool :=
  owners.contains owner &&
    !((owner == "List" || owner == "MutableList") && selfCheckingMembers.contains member)

def bridgeChecksItself (bridge : String) : Bool :=
  ["__kk_list_check_modification", "__kk_list_get", "kk_list_iterator_at", "kk_list_subList",
   "__kk_list_as_reversed", "__kk_mutable_list_as_reversed",
   "__kk_mutable_list_set", "__kk_mutable_list_add", "__kk_mutable_list_add_at",
   "__kk_mutable_list_addAll_at", "__kk_mutable_list_removeAt"].contains bridge

def argumentNeedsCheck (parameter : String) : Bool :=
  ["listRaw", "collRaw", "collectionRaw", "iterableRaw"].contains parameter

theorem selfCheckingMemberIsSkipped {owner member : String}
    (hOwner : owner = "List" ∨ owner = "MutableList")
    (hMember : selfCheckingMembers.contains member = true) :
    memberNeedsCheck owner member = false := by
  rcases hOwner with rfl | rfl <;> rw [memberNeedsCheck, hMember] <;> simp

theorem otherOwnersKeepTheirMemberChecks {owner member : String}
    (hList : owner ≠ "List") (hMutableList : owner ≠ "MutableList") :
    memberNeedsCheck owner member = owners.contains owner := by
  simp [memberNeedsCheck, hList, hMutableList]

end ParserProofs.ListViewCheckTargets
