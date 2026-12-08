import ParserProofs.JVMLoweredConstructor

namespace ParserProofs.Runtime.JVMLoweredConstructorVisibility

structure VisibilityInput where
  flags : UInt32

structure VisibilityResult where
  tag : UInt8

-- @describe scalar
def run (input : VisibilityInput) : VisibilityResult :=
  match JVMLoweredConstructor.visibility input.flags with
  | none => ⟨0⟩
  | some false => ⟨1⟩
  | some true => ⟨2⟩

end ParserProofs.Runtime.JVMLoweredConstructorVisibility
