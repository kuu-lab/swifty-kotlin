namespace ParserProofs.WasmReceiverShim

/-- Arity includes the receiver. Lazy delegation supplies the property
    owner and metadata as well, unlike a direct property read. -/
def select (owner member : String) (arity : Nat) : Option String :=
  match owner with
  | "kotlin.Lazy" | "kotlin.LazyImpl" | "kotlin.SynchronizedLazyImpl" | "kotlin.UnsafeLazyImpl" =>
    match member, arity with
    | "getValue", 3 | "get", 1 | "value", 1 => some "kk_lazy_get_value"
    | "isInitialized", 1 => some "kk_lazy_is_initialized"
    | _, _ => none
  | "kotlin.Result" =>
    match member, arity with
    | "isSuccess", 1 => some "kk_runtime_result_is_success"
    | "isFailure", 1 => some "kk_runtime_result_is_failure"
    | "getOrNull", 1 => some "kk_runtime_result_value_or_null"
    | "exceptionOrNull", 1 => some "kk_runtime_result_exception_or_null"
    | "getOrThrow", 1 => some "kk_runtime_result_get_or_throw"
    | "getOrDefault", 2 => some "kk_runtime_result_get_or_default"
    | "equals", 2 => some "kk_runtime_result_equals"
    | _, _ => none
  | _ => none

#guard select "kotlin.Lazy" "getValue" 3 == some "kk_lazy_get_value"
#guard select "kotlin.Lazy" "getValue" 1 == none
#guard select "kotlin.Result" "equals" 2 == some "kk_runtime_result_equals"
#guard select "kotlin.collections.Map" "get" 1 == none
#guard select "example.Result" "getOrNull" 1 == none

end ParserProofs.WasmReceiverShim
