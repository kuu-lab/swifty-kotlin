set_option warningAsError true

namespace ParserProofs.InheritedInterfaceAccessors

structure Accessors where
  getter : Bool
  setter : Bool

structure Candidate where
  isMutable : Bool
  getterMatches : Bool
  setterMatches : Bool

def step (accessors : Accessors) (supportsSetter : Bool) (candidate : Candidate) :
    Accessors × Bool :=
  let getter := accessors.getter || candidate.getterMatches
  let setter := accessors.setter ||
    (supportsSetter && candidate.isMutable && candidate.setterMatches)
  (⟨getter, setter⟩, getter && (!supportsSetter || setter))

theorem read_only_owner_stops_at_first_getter (accessors : Accessors) (candidate : Candidate) :
    (step accessors false candidate).2 = (accessors.getter || candidate.getterMatches) := by
  simp [step]

theorem read_only_candidate_cannot_add_setter (accessors : Accessors) (supportsSetter : Bool)
    (candidate : Candidate) (h : candidate.isMutable = false) :
    (step accessors supportsSetter candidate).1.setter = accessors.setter := by
  simp [step, h]

theorem read_only_owner_cannot_add_setter (accessors : Accessors) (candidate : Candidate) :
    (step accessors false candidate).1.setter = accessors.setter := by
  simp [step]

theorem mutable_owner_stops_when_both_accessors_are_found (accessors : Accessors)
    (candidate : Candidate) :
    (step accessors true candidate).2 = true ↔
      (step accessors true candidate).1.getter = true ∧
      (step accessors true candidate).1.setter = true := by
  simp [step]

end ParserProofs.InheritedInterfaceAccessors
