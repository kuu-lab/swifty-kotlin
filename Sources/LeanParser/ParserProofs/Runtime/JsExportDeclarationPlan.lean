import ParserProofs.JsExportDeclarationPlan

namespace ParserProofs.Runtime.JsExportDeclarationPlan

open ParserProofs.JsExportDeclarationPlan
open ParserProofs.OverrideVisibility (Visibility)

structure Input where
  kind : UInt8
  isMember : UInt8
  visibility : UInt8
  isTopLevel : UInt8
  fileExported : UInt8
  explicitlyExported : UInt8

structure Result where
  check : UInt8

private def decodeKind : UInt8 → Kind
  | 1 => .function
  | 2 => .property
  | 3 => .classLike
  | 4 => .constructor
  | _ => .other

private def decodeVisibility : UInt8 → Visibility
  | 1 => .internalMember
  | 2 => .protectedMember
  | 3 => .publicMember
  | _ => .privateMember

private def encodeCheck : Option Check → UInt8
  | none => 0
  | some .function => 1
  | some .property => 2
  | some .members => 3
  | some .constructorParameters => 4

-- @describe scalar
def run (input : Input) : Result :=
  let site := if input.isMember != 0 then Site.member (decodeVisibility input.visibility)
              else Site.declaration (input.isTopLevel != 0) (input.fileExported != 0)
                (input.explicitlyExported != 0)
  ⟨encodeCheck (declarationCheck (decodeKind input.kind) site)⟩

end ParserProofs.Runtime.JsExportDeclarationPlan
