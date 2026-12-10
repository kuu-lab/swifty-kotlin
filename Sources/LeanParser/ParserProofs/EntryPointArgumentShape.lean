set_option warningAsError true

namespace ParserProofs.EntryPointArgumentShape

structure Input where
  parameterCount : UInt64
  hasSignature : Bool
  hasReceiver : Bool
  hasContextReceivers : Bool
  hasTypeParameters : Bool
  isSuspend : Bool
  parameterIsKotlinArray : Bool
  arrayIsNonNull : Bool
  arrayArgumentCount : UInt64
  arrayProjection : UInt64
  arrayElementIsString : Bool
  deriving Repr, DecidableEq

def invariantProjection : UInt64 := 0
def outProjection : UInt64 := 1
def inProjection : UInt64 := 2
def starProjection : UInt64 := 3
def unavailableProjection : UInt64 := 4

inductive Mode where
  | noArguments
  | stringArray
  deriving Repr, DecidableEq

def resolve (input : Input) : Option Mode :=
  if input.parameterCount == 0 then some .noArguments
  else if input.parameterCount == 1
    && input.hasSignature
    && !input.hasReceiver
    && !input.hasContextReceivers
    && !input.hasTypeParameters
    && !input.isSuspend
    && input.parameterIsKotlinArray
    && input.arrayIsNonNull
    && input.arrayArgumentCount == 1
    && (input.arrayProjection == invariantProjection || input.arrayProjection == outProjection)
    && input.arrayElementIsString then some .stringArray
  else none

def validArrayInput : Input := {
  parameterCount := 1
  hasSignature := true
  hasReceiver := false
  hasContextReceivers := false
  hasTypeParameters := false
  isSuspend := false
  parameterIsKotlinArray := true
  arrayIsNonNull := true
  arrayArgumentCount := 1
  arrayProjection := invariantProjection
  arrayElementIsString := true
}

theorem no_arguments_do_not_require_signature :
    resolve { validArrayInput with parameterCount := 0, hasSignature := false } = some .noArguments := by
  native_decide

theorem invariant_string_array_is_accepted :
    resolve validArrayInput = some .stringArray := by
  native_decide

theorem out_projected_string_array_is_accepted :
    resolve { validArrayInput with arrayProjection := outProjection } = some .stringArray := by
  native_decide

theorem in_projected_string_array_is_rejected :
    resolve { validArrayInput with arrayProjection := inProjection } = none := by
  native_decide

theorem star_projected_string_array_is_rejected :
    resolve { validArrayInput with arrayProjection := starProjection } = none := by
  native_decide

theorem unavailable_projection_is_rejected :
    resolve { validArrayInput with arrayProjection := unavailableProjection } = none := by
  native_decide

theorem nullable_array_is_rejected :
    resolve { validArrayInput with arrayIsNonNull := false } = none := by
  native_decide

theorem nullable_string_element_is_rejected :
    resolve { validArrayInput with arrayElementIsString := false } = none := by
  native_decide

theorem non_array_parameter_is_rejected :
    resolve { validArrayInput with parameterIsKotlinArray := false } = none := by
  native_decide

theorem non_single_array_argument_is_rejected :
    resolve { validArrayInput with arrayArgumentCount := 2 } = none := by
  native_decide

theorem receiver_context_type_parameters_and_suspend_are_rejected :
    resolve { validArrayInput with hasReceiver := true } = none
    ∧ resolve { validArrayInput with hasContextReceivers := true } = none
    ∧ resolve { validArrayInput with hasTypeParameters := true } = none
    ∧ resolve { validArrayInput with isSuspend := true } = none := by
  native_decide

theorem missing_signature_and_wrong_parameter_count_are_rejected :
    resolve { validArrayInput with hasSignature := false } = none
    ∧ resolve { validArrayInput with parameterCount := 2 } = none := by
  native_decide

end ParserProofs.EntryPointArgumentShape
