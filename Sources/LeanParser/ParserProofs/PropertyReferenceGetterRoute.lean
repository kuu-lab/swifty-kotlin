namespace ParserProofs

inductive PropertyReferenceGetterRoute where
  | virtualThunk
  | sourceGetter
  | externalGetter
  | missing
  deriving DecidableEq, Repr

structure PropertyReferenceGetterInput where
  cachedVirtualThunk : UInt8
  virtualGetterAvailable : UInt8
  sourceGetterAvailable : UInt8
  externalGetterAvailable : UInt8

def selectPropertyReferenceGetter (input : PropertyReferenceGetterInput) : PropertyReferenceGetterRoute :=
  if input.cachedVirtualThunk != 0 then .virtualThunk
  else if input.virtualGetterAvailable != 0 then .virtualThunk
  else if input.sourceGetterAvailable != 0 then .sourceGetter
  else if input.externalGetterAvailable != 0 then .externalGetter
  else .missing

theorem cached_virtual_thunk_has_priority (input : PropertyReferenceGetterInput)
    (h : (input.cachedVirtualThunk != 0) = true) :
    selectPropertyReferenceGetter input = .virtualThunk := by
  simp [selectPropertyReferenceGetter, h]

theorem virtual_getter_has_priority (input : PropertyReferenceGetterInput)
    (hc : (input.cachedVirtualThunk != 0) = false)
    (hv : (input.virtualGetterAvailable != 0) = true) :
    selectPropertyReferenceGetter input = .virtualThunk := by
  simp [selectPropertyReferenceGetter, hc, hv]

theorem source_getter_precedes_external (input : PropertyReferenceGetterInput)
    (hc : (input.cachedVirtualThunk != 0) = false)
    (hv : (input.virtualGetterAvailable != 0) = false)
    (hs : (input.sourceGetterAvailable != 0) = true) :
    selectPropertyReferenceGetter input = .sourceGetter := by
  simp [selectPropertyReferenceGetter, hc, hv, hs]

theorem external_getter_is_selected_when_available (input : PropertyReferenceGetterInput)
    (hc : (input.cachedVirtualThunk != 0) = false)
    (hv : (input.virtualGetterAvailable != 0) = false)
    (hs : (input.sourceGetterAvailable != 0) = false)
    (he : (input.externalGetterAvailable != 0) = true) :
    selectPropertyReferenceGetter input = .externalGetter := by
  simp [selectPropertyReferenceGetter, hc, hv, hs, he]

theorem missing_getter_is_selected_when_no_candidate (input : PropertyReferenceGetterInput)
    (hc : (input.cachedVirtualThunk != 0) = false)
    (hv : (input.virtualGetterAvailable != 0) = false)
    (hs : (input.sourceGetterAvailable != 0) = false)
    (he : (input.externalGetterAvailable != 0) = false) :
    selectPropertyReferenceGetter input = .missing := by
  simp [selectPropertyReferenceGetter, hc, hv, hs, he]

end ParserProofs
