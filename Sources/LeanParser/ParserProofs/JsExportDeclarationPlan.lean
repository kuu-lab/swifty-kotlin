import ParserProofs.OverrideVisibility

namespace ParserProofs.JsExportDeclarationPlan

open ParserProofs.OverrideVisibility (Visibility)

inductive Kind where
  | function
  | property
  | classLike
  | constructor
  | other
  deriving DecidableEq

inductive Site where
  | declaration (isTopLevel fileExported explicitlyExported : Bool)
  | member (visibility : Visibility)

inductive Check where
  | function
  | property
  | members
  | constructorParameters
  deriving DecidableEq

def declarationCheck (kind : Kind) (site : Site) : Option Check :=
  match site with
  | .declaration isTopLevel fileExported explicitlyExported =>
    if explicitlyExported || (isTopLevel && fileExported) then
      match kind with
      | .function => some .function
      | .property => some .property
      | .classLike => some .members
      | .constructor | .other => none
    else none
  | .member .publicMember =>
    match kind with
    | .function => some .function
    | .property => some .property
    | .constructor => some .constructorParameters
    | .classLike | .other => none
  | .member _ => none

inductive FunctionCheck where
  | suspendDiagnostic
  | parameters
  | returnType
  deriving DecidableEq

def functionChecks (isSuspend : Bool) : List FunctionCheck :=
  if isSuspend then [.suspendDiagnostic, .parameters, .returnType]
  else [.parameters, .returnType]

theorem fileExportDoesNotSelectNestedDeclaration (kind : Kind) :
    declarationCheck kind (.declaration false true false) = none := rfl

theorem explicitExportDoesNotDependOnFile (kind : Kind) (topLevel fileExported : Bool) :
    declarationCheck kind (.declaration topLevel fileExported true) =
      declarationCheck kind (.declaration false false true) := rfl

theorem nonPublicMemberHasNoChecks (kind : Kind) (visibility : Visibility)
    (notPublic : visibility ≠ .publicMember) :
    declarationCheck kind (.member visibility) = none := by
  cases visibility <;> simp_all [declarationCheck]

theorem functionChecksEndWithParametersThenReturn (isSuspend : Bool) :
    functionChecks isSuspend = (if isSuspend then [.suspendDiagnostic] else []) ++
      [.parameters, .returnType] := by
  cases isSuspend <;> rfl

end ParserProofs.JsExportDeclarationPlan
