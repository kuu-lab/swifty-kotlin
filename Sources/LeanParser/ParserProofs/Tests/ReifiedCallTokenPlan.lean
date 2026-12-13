import ParserProofs.TypeAliasNullReified

namespace ParserProofs.Tests.ReifiedCallTokenPlan

open ParserProofs.ReifiedCallTokenPlan

private def argument (shape : SourceShape) (reified nullable : Bool) : ArgumentFacts :=
  ⟨shape, reified, nullable⟩

example :
    plan false false #[argument .typeParameter true false, argument .anyIntersection false false] =
      #[⟨.forwardParameter, .typeParameter⟩, ⟨.encodeAny, .any⟩] := by
  decide +kernel

example :
    plan true false #[argument .typeParameter true true, argument .concrete false false] =
      #[⟨.forwardNullableParameter, .omit⟩, ⟨.encodeArgument, .omit⟩] := by
  decide +kernel

example :
    plan false true #[argument .anyIntersection true false, argument .concrete false false] =
      #[⟨.forwardParameter, .omit⟩, ⟨.encodeArgument, .omit⟩] := by
  decide +kernel

end ParserProofs.Tests.ReifiedCallTokenPlan
