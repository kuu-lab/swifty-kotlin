namespace ParserProofs.MethodTypeParameterBounds

def merge (defaultBound : UInt64) (declared stored : List UInt64) : List UInt64 :=
  match declared ++ stored.filter (fun bound => !declared.contains bound) with
  | [] => [defaultBound]
  | bound :: rest => bound :: rest

theorem merge_no_declared_bounds (defaultBound : UInt64) (stored : List UInt64) :
    merge defaultBound [] stored = if stored.isEmpty then [defaultBound] else stored := by
  cases stored <;> simp [merge]

theorem merge_preserves_declared_prefix_and_stored_order
    (defaultBound first : UInt64) (rest stored : List UInt64) :
    merge defaultBound (first :: rest) stored =
      (first :: rest) ++ stored.filter (fun bound => !(first :: rest).contains bound) := by
  rfl

end ParserProofs.MethodTypeParameterBounds
