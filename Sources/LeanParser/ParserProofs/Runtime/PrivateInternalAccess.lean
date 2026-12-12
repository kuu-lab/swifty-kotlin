namespace ParserProofs.Runtime.PrivateInternalAccess

structure Input where
  privateVisibility : UInt8
  localOrParameter : UInt8
  importedLibrary : UInt8
  hasParent : UInt8
  companionAccess : UInt8
  declaringScopeAccess : UInt8
  hasPrivateDeclarationSite : UInt8
  samePrivateDeclarationFile : UInt8
  declarationIsBundledStdlib : UInt8
  accessIsBundledStdlib : UInt8
  invisibleAccessFile : UInt8
  usageIsSuppressed : UInt8

structure Result where
  accessible : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let allowedBySuppression := input.invisibleAccessFile == 1 || input.usageIsSuppressed == 1
  let accessible :=
    if input.privateVisibility == 1 then
      if input.localOrParameter == 1 then true
      else if input.importedLibrary == 1 then false
      else if input.hasParent == 1 then
        input.companionAccess == 1 || input.declaringScopeAccess == 1
      else
        input.hasPrivateDeclarationSite != 1 || input.samePrivateDeclarationFile == 1
    else if input.importedLibrary == 1 then
      allowedBySuppression
    else if input.declarationIsBundledStdlib == 1 then
      input.accessIsBundledStdlib == 1 || allowedBySuppression
    else
      true
  ⟨if accessible then 1 else 0⟩

theorem localPrivateAlwaysAccessible (input : Input)
    (privateVisibility : input.privateVisibility = 1) (isLocal : input.localOrParameter = 1) :
    (run input).accessible = 1 := by
  simp [run, privateVisibility, isLocal]

theorem importedPrivateIsInaccessible (input : Input)
    (privateVisibility : input.privateVisibility = 1) (notLocal : input.localOrParameter = 0)
    (imported : input.importedLibrary = 1) :
    (run input).accessible = 0 := by
  simp [run, privateVisibility, notLocal, imported]

theorem privateCompanionAccessIsAccessible (input : Input)
    (privateVisibility : input.privateVisibility = 1) (notLocal : input.localOrParameter = 0)
    (notImported : input.importedLibrary = 0) (hasParent : input.hasParent = 1)
    (companion : input.companionAccess = 1) :
    (run input).accessible = 1 := by
  simp [run, privateVisibility, notLocal, notImported, hasParent, companion]

theorem importedInternalNeedsSuppression (input : Input)
    (internalVisibility : input.privateVisibility = 0) (imported : input.importedLibrary = 1)
    (notInvisible : input.invisibleAccessFile = 0) (notSuppressed : input.usageIsSuppressed = 0) :
    (run input).accessible = 0 := by
  simp [run, internalVisibility, imported, notInvisible, notSuppressed]

theorem bundledStdlibInternalNeedsAllowedBoundary (input : Input)
    (internalVisibility : input.privateVisibility = 0) (notImported : input.importedLibrary = 0)
    (bundledStdlib : input.declarationIsBundledStdlib = 1)
    (notStdlibAccess : input.accessIsBundledStdlib = 0)
    (notInvisible : input.invisibleAccessFile = 0) (notSuppressed : input.usageIsSuppressed = 0) :
    (run input).accessible = 0 := by
  simp [run, internalVisibility, notImported, bundledStdlib, notStdlibAccess, notInvisible, notSuppressed]

end ParserProofs.Runtime.PrivateInternalAccess
