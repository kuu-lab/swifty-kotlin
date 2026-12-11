set_option warningAsError true

namespace ParserProofs.ReifiedCallTokenPlan

inductive SourceShape where
  | concrete
  | typeParameter
  | anyIntersection
  deriving DecidableEq, Repr

inductive TokenAction where
  | encodeArgument
  | forwardParameter
  | forwardNullableParameter
  | encodeAny
  deriving DecidableEq, Repr

inductive ComponentAction where
  | omit
  | argument
  | typeParameter
  | any
  deriving DecidableEq, Repr

structure ArgumentFacts where
  shape : SourceShape
  parameterReified : Bool
  parameterNullable : Bool
  deriving DecidableEq, Repr

structure ArgumentPlan where
  token : TokenAction
  component : ComponentAction
  deriving DecidableEq, Repr

def planArgument (facts : ArgumentFacts) (carriesComponent : Bool) : ArgumentPlan :=
  let hasParameter := facts.shape != .concrete
  let erasesIntersection := facts.shape == .anyIntersection && !facts.parameterReified
  let token :=
    if erasesIntersection then .encodeAny
    else if hasParameter && facts.parameterReified then
      if facts.parameterNullable then .forwardNullableParameter else .forwardParameter
    else .encodeArgument
  let component :=
    if !carriesComponent then .omit
    else if erasesIntersection then .any
    else if hasParameter then .typeParameter
    else .argument
  ⟨token, component⟩

def plan (runtimeBridge legacyABI : Bool) (arguments : Array ArgumentFacts) : Array ArgumentPlan :=
  arguments.map fun facts => planArgument facts (!runtimeBridge && !legacyABI)

theorem nullable_reified_parameter_forwards_nullable_token :
    planArgument ⟨.typeParameter, true, true⟩ true =
      ⟨.forwardNullableParameter, .typeParameter⟩ := by
  native_decide

theorem reified_definitely_non_null_parameter_forwards_parameter :
    planArgument ⟨.anyIntersection, true, false⟩ true =
      ⟨.forwardParameter, .typeParameter⟩ := by
  native_decide

theorem unreified_definitely_non_null_parameter_erases_to_any :
    planArgument ⟨.anyIntersection, false, false⟩ true =
      ⟨.encodeAny, .any⟩ := by
  native_decide

theorem concrete_argument_keeps_its_component :
    planArgument ⟨.concrete, false, false⟩ true =
      ⟨.encodeArgument, .argument⟩ := by
  native_decide

theorem legacy_abi_omits_component :
    plan false true #[⟨.typeParameter, true, false⟩] =
      #[⟨.forwardParameter, .omit⟩] := by
  native_decide

theorem runtime_bridge_omits_component :
    plan true false #[⟨.typeParameter, true, false⟩] =
      #[⟨.forwardParameter, .omit⟩] := by
  native_decide

end ParserProofs.ReifiedCallTokenPlan
