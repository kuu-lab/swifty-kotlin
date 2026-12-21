namespace ParserProofs.WasmStringShim

/-- The receiver and any trailing default-argument mask count towards arity.
    The first explicit argument selects Char vs String overloads. -/
def select (name : String) (arity : Nat) (isChar : Bool) : Option String := do
  let overload := fun (stem : String) => if isChar then stem ++ "_char" else stem
  match name with
  | "joinToString" | "joinToString$default" =>
    return if arity >= 7 then "__kk_wasm_join_to_string_full" else "__kk_string_joinToString"
  | _ =>
    let suffix ← match name with
      | "indexOf$default" => some (overload "index_of")
      | "lastIndexOf$default" =>
        some (overload "last_index_of" ++ if arity >= 5 then "" else "_nostart")
      | "contains$default" => some (overload "contains" ++ "_ic")
      | "startsWith$default" =>
        some (if arity >= 5 then "starts_with_at" else overload "starts_with")
      | "endsWith$default" => some (overload "ends_with")
      | "replace$default" => some (overload "replace")
      | "replaceFirst$default" => some (overload "replace_first")
      | "split$default" => some "split"
      | "repeat$default" => some "repeat"
      | "substring$default" => some "substring_to"
      | "substringAfter$default" => some (overload "substring_after")
      | "substringBefore$default" => some (overload "substring_before")
      | "substringAfterLast$default" => some (overload "substring_after_last")
      | "substringBeforeLast$default" => some (overload "substring_before_last")
      | "capitalize$default" => some "capitalize"
      | "decapitalize$default" => some "decapitalize"
      | _ => none
    return "__kk_wasm_string_" ++ suffix

end ParserProofs.WasmStringShim
