namespace ParserProofs.FlowOwnershipPlan

structure Family where
  root : Nat
  aliases : Array Nat

structure LiveOut where
  familyIndex : Nat
  values : Array Nat

def eligibleRootPositions (families : Array Family) (escaped : Array Nat) (sites : Array LiveOut) : Array Nat :=
  ((List.range families.size).filterMap fun index =>
    match families[index]? with
    | none => none
    | some family =>
      let escapes := family.aliases.any escaped.contains
      let outstanding := sites.any fun site =>
        site.familyIndex == index && site.values.any fun value =>
          value != family.root && family.aliases.contains value
      if !escapes && !outstanding then some index else none).toArray

end ParserProofs.FlowOwnershipPlan
