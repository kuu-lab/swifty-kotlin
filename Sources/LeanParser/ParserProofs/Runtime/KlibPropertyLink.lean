namespace ParserProofs.Runtime.KlibPropertyLink

structure Input where
  ownerKind : UInt8
  hasOwner : UInt8
  hasBackingField : UInt8
  hasGetter : UInt8
  hasSetter : UInt8
  isExtension : UInt8

structure Result where
  linkBackingField : UInt8
  setBackingFieldOwner : UInt8
  registerGetter : UInt8
  registerSetter : UInt8
  mapGetter : UInt8
  mapSetter : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let needsAccessorMap := input.ownerKind == 0 || input.ownerKind == 1 || input.isExtension != 0
  { linkBackingField := input.hasBackingField
    setBackingFieldOwner := if input.hasOwner != 0 then input.hasBackingField else 0
    registerGetter := input.hasGetter
    registerSetter := input.hasSetter
    mapGetter := if needsAccessorMap then input.hasGetter else 0
    mapSetter := if needsAccessorMap then input.hasSetter else 0 }

theorem missingOwnerLeavesFieldUnparented (input : Input) (h : input.hasOwner = 0) :
    (run input).setBackingFieldOwner = 0 := by
  simp [run, h]

theorem accessorSignatureRegistration (input : Input) :
    ((run input).registerGetter, (run input).registerSetter) = (input.hasGetter, input.hasSetter) := rfl

theorem ordinaryMembersSkipAccessorMaps (input : Input)
    (owner : input.ownerKind = 2) (receiver : input.isExtension = 0) :
    ((run input).mapGetter, (run input).mapSetter) = (0, 0) := by
  simp [run, owner, receiver]

theorem extensionsMapPresentAccessors (input : Input) (receiver : input.isExtension ≠ 0) :
    ((run input).mapGetter, (run input).mapSetter) = (input.hasGetter, input.hasSetter) := by
  simp [run, receiver]

end ParserProofs.Runtime.KlibPropertyLink
