namespace ParserProofs.Runtime.PrivateInternalAccess

structure Input where
  privateVisibility : Bool
  localOrParameter : Bool
  importedLibrary : Bool
  hasParent : Bool
  companionAccess : Bool
  declaringScopeAccess : Bool
  hasPrivateDeclarationSite : Bool
  samePrivateDeclarationFile : Bool
  declarationIsBundledStdlib : Bool
  accessIsBundledStdlib : Bool
  invisibleAccessFile : Bool
  usageIsSuppressed : Bool

structure Result where
  accessible : Bool

-- @describe scalar
def run (input : Input) : Result :=
  let allowedBySuppression := input.invisibleAccessFile || input.usageIsSuppressed
  let accessible :=
    if input.privateVisibility then
      if input.localOrParameter then true
      else if input.importedLibrary then false
      else if input.hasParent then
        input.companionAccess || input.declaringScopeAccess
      else
        !input.hasPrivateDeclarationSite || input.samePrivateDeclarationFile
    else if input.importedLibrary then
      allowedBySuppression
    else if input.declarationIsBundledStdlib then
      input.accessIsBundledStdlib || allowedBySuppression
    else
      true
  ⟨accessible⟩

theorem localPrivateAlwaysAccessible (input : Input)
    (privateVisibility : input.privateVisibility = true) (isLocal : input.localOrParameter = true) :
    (run input).accessible = true := by
  simp [run, privateVisibility, isLocal]

theorem importedPrivateIsInaccessible (input : Input)
    (privateVisibility : input.privateVisibility = true) (notLocal : input.localOrParameter = false)
    (imported : input.importedLibrary = true) :
    (run input).accessible = false := by
  simp [run, privateVisibility, notLocal, imported]

theorem privateCompanionAccessIsAccessible (input : Input)
    (privateVisibility : input.privateVisibility = true) (notLocal : input.localOrParameter = false)
    (notImported : input.importedLibrary = false) (hasParent : input.hasParent = true)
    (companion : input.companionAccess = true) :
    (run input).accessible = true := by
  simp [run, privateVisibility, notLocal, notImported, hasParent, companion]

theorem importedInternalNeedsSuppression (input : Input)
    (internalVisibility : input.privateVisibility = false) (imported : input.importedLibrary = true)
    (notInvisible : input.invisibleAccessFile = false) (notSuppressed : input.usageIsSuppressed = false) :
    (run input).accessible = false := by
  simp [run, internalVisibility, imported, notInvisible, notSuppressed]

theorem bundledStdlibInternalNeedsAllowedBoundary (input : Input)
    (internalVisibility : input.privateVisibility = false) (notImported : input.importedLibrary = false)
    (bundledStdlib : input.declarationIsBundledStdlib = true)
    (notStdlibAccess : input.accessIsBundledStdlib = false)
    (notInvisible : input.invisibleAccessFile = false) (notSuppressed : input.usageIsSuppressed = false) :
    (run input).accessible = false := by
  simp [run, internalVisibility, notImported, bundledStdlib, notStdlibAccess, notInvisible, notSuppressed]

end ParserProofs.Runtime.PrivateInternalAccess
