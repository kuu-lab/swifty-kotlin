import ParserProofs.JVMLoweredConstructor

namespace ParserProofs.Runtime.JVMLoweredConstructorVisibility

structure VisibilityInput where
  flags : UInt32

structure VisibilityResult where
  isProtected : Option Bool

-- @describe scalar
def run (input : VisibilityInput) : VisibilityResult :=
  ⟨JVMLoweredConstructor.visibility input.flags⟩

end ParserProofs.Runtime.JVMLoweredConstructorVisibility
