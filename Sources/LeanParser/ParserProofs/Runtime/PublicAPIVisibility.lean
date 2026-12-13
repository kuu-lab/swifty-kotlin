namespace ParserProofs.Runtime.PublicAPIVisibility

inductive DeclVisibility where
  | publicDecl
  | privateDecl
  | internalDecl
  | protectedDecl

inductive PublishedAPIStatus where
  | unchecked
  | absent
  | present

inductive Action where
  | reject
  | readPublishedAPI
  | inheritOwner
  | checkOwnerAllowingProtected

@[inline] def next (visibility : DeclVisibility) (allowProtected packageRestricted inheritsOwner : Bool)
    (publishedAPI : PublishedAPIStatus) : Action :=
  if packageRestricted then .reject
  else if inheritsOwner then .inheritOwner
  else match visibility with
    | .publicDecl => .checkOwnerAllowingProtected
    | .privateDecl => .reject
    | .internalDecl => match publishedAPI with
      | .unchecked => .readPublishedAPI
      | .absent => .reject
      | .present => .checkOwnerAllowingProtected
    | .protectedDecl => if allowProtected then .checkOwnerAllowingProtected else .reject

theorem packageRestrictionRejects (visibility : DeclVisibility) (allowProtected inheritsOwner : Bool)
    (publishedAPI : PublishedAPIStatus) :
    next visibility allowProtected true inheritsOwner publishedAPI = .reject := rfl

theorem inheritedVisibilityChecksOwner (visibility : DeclVisibility) (allowProtected : Bool)
    (publishedAPI : PublishedAPIStatus) :
    next visibility allowProtected false true publishedAPI = .inheritOwner := rfl

theorem internalVisibilityRequiresPublishedAPI (allowProtected : Bool) :
    next .internalDecl allowProtected false false .unchecked = .readPublishedAPI ∧
    next .internalDecl allowProtected false false .absent = .reject ∧
    next .internalDecl allowProtected false false .present = .checkOwnerAllowingProtected :=
  ⟨rfl, rfl, rfl⟩

theorem protectedVisibilityRespectsPolicy :
    next .protectedDecl false false false .unchecked = .reject ∧
    next .protectedDecl true false false .unchecked = .checkOwnerAllowingProtected :=
  ⟨rfl, rfl⟩

structure Input where
  visibility : UInt8
  allowProtected : UInt8
  packageRestricted : UInt8
  inheritsOwner : UInt8
  publishedAPI : UInt8

structure Result where
  action : UInt8

@[inline] private def decodeVisibility : UInt8 → DeclVisibility
  | 0 => .publicDecl
  | 2 => .internalDecl
  | 3 => .protectedDecl
  | _ => .privateDecl

@[inline] private def decodePublishedAPI : UInt8 → PublishedAPIStatus
  | 0 => .unchecked
  | 2 => .present
  | _ => .absent

@[inline] private def encodeAction : Action → UInt8
  | .reject => 0
  | .readPublishedAPI => 1
  | .inheritOwner => 2
  | .checkOwnerAllowingProtected => 3

-- @describe scalar
def run (input : Input) : Result :=
  ⟨encodeAction (next (decodeVisibility input.visibility) (input.allowProtected != 0)
    (input.packageRestricted != 0) (input.inheritsOwner != 0) (decodePublishedAPI input.publishedAPI))⟩

end ParserProofs.Runtime.PublicAPIVisibility
