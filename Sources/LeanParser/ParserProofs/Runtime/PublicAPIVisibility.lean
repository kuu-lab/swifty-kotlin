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
  visibility : DeclVisibility
  allowProtected : Bool
  packageRestricted : Bool
  inheritsOwner : Bool
  publishedAPI : PublishedAPIStatus

structure Result where
  action : Action

-- @describe scalar
def run (input : Input) : Result :=
  ⟨next input.visibility input.allowProtected input.packageRestricted input.inheritsOwner input.publishedAPI⟩

end ParserProofs.Runtime.PublicAPIVisibility
