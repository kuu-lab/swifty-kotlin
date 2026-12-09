set_option warningAsError true

namespace ParserProofs.LibraryManifestSchema

inductive Profile where
  | full
  | minimal
  deriving DecidableEq

inductive TextPresence where
  | missing
  | empty
  | nonempty
  deriving DecidableEq

structure Manifest where
  formatVersion : Option UInt64 := none
  moduleName : TextPresence := .missing
  languageVersion : Option String := none
  target : Option String := none
  libraryKind : Option String := none
  stdlibProfile : Option String := none
  stdlibHash : Option String := none
  compilerVersion : TextPresence := .missing

inductive Diagnostic where
  | missingFormatVersion
  | unsupportedFormatVersion
  | missingModuleName
  | emptyModuleName
  | missingLanguageVersion
  | unsupportedLanguageVersion
  | missingLibraryTarget
  | missingStdlibTarget
  | targetMismatch
  | wrongStdlibKind
  | unknownStdlibProfile
  | missingStdlibHash
  | stdlibHashMismatch
  | emptyCompilerVersion
  deriving DecidableEq

def Diagnostic.isError : Diagnostic → Bool
  | .missingLanguageVersion | .missingLibraryTarget | .emptyCompilerVersion => false
  | _ => true

inductive Plan where
  | needsHash (profile : Profile)
  | complete (profile : Profile) (diagnostics : List Diagnostic)
  deriving DecidableEq

def accepted (diagnostics : List Diagnostic) : Bool :=
  diagnostics.all (fun diagnostic => !diagnostic.isError)

def declaredProfile : Option String → Option Profile
  | none | some "" | some "full" => some .full
  | some "minimal" => some .minimal
  | _ => none

def nonempty (value : Option String) : Option String :=
  value.filter (fun text => !text.isEmpty)

def plan (manifest : Manifest) (currentTarget : String) (isStdlib : Bool)
    (bundledHash : Option String) : Plan := Id.run do
  let declared := declaredProfile manifest.stdlibProfile
  let profile := declared.getD .full
  let mut hashIssue := none
  if isStdlib then
    match nonempty manifest.stdlibHash with
    | none => hashIssue := some .missingStdlibHash
    | some hash =>
      match bundledHash with
      | none => return .needsHash profile
      | some expected =>
        if hash != expected then hashIssue := some .stdlibHashMismatch
  let formatIssue := match manifest.formatVersion with
    | none => some .missingFormatVersion
    | some v => if v == 1 || v == 2 then none else some .unsupportedFormatVersion
  let moduleIssue := match manifest.moduleName with
    | .missing => some .missingModuleName
    | .empty => some .emptyModuleName
    | .nonempty => none
  let languageIssue := match manifest.languageVersion with
    | none => some .missingLanguageVersion
    | some v => if v == "2.3.10" || v == "2.4.20" then none else some .unsupportedLanguageVersion
  let targetIssue := match nonempty manifest.target with
    | none => some (if isStdlib then .missingStdlibTarget else .missingLibraryTarget)
    | some target => if target == currentTarget then none else some .targetMismatch
  let kindIssue := if isStdlib && manifest.libraryKind != some "stdlib"
    then some .wrongStdlibKind else none
  let profileIssue := if isStdlib && declared.isNone then some .unknownStdlibProfile else none
  let compilerIssue := if manifest.compilerVersion == .empty then some .emptyCompilerVersion else none
  return .complete profile
    ([formatIssue, moduleIssue, languageIssue, targetIssue, kindIssue, profileIssue, hashIssue,
      compilerIssue].filterMap id)

theorem suppliedHashCompletes (manifest : Manifest) (target hash : String)
    (isStdlib : Bool) (profile : Profile) :
    plan manifest target isStdlib (some hash) ≠ .needsHash profile := by
  cases isStdlib <;> cases h : nonempty manifest.stdlibHash <;> simp [plan, h, Id.run]
  split <;> simp [Id.run]

theorem warningOnlyAccepted :
    accepted [.missingLanguageVersion, .missingLibraryTarget, .emptyCompilerVersion] = true := by
  decide

theorem multipleDiagnosticsInSchemaOrder :
    plan { formatVersion := some 3, moduleName := .empty, languageVersion := some "3",
           target := some "other", libraryKind := some "", stdlibProfile := some "custom",
           stdlibHash := some "old", compilerVersion := .empty } "host" true (some "new") =
      .complete .full [.unsupportedFormatVersion, .emptyModuleName, .unsupportedLanguageVersion,
                       .targetMismatch, .wrongStdlibKind, .unknownStdlibProfile, .stdlibHashMismatch,
                       .emptyCompilerVersion] := by
  decide

end ParserProofs.LibraryManifestSchema
