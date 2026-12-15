namespace ParserProofs.JVMAtomicMethod

inductive Carrier where
  | unit | boolean | int | long | object
  deriving DecidableEq

structure Method where
  name : String
  parameters : List Carrier
  result : Carrier
  deriving DecidableEq

private def referenceOwner : String := "java/util/concurrent/atomic/AtomicReference"
private def intArrayOwner : String := "java/util/concurrent/atomic/AtomicIntegerArray"
private def longArrayOwner : String := "java/util/concurrent/atomic/AtomicLongArray"

private def referenceMethod (member : String) : Option Method :=
  match member with
  | "load" | "get" => some ⟨"get", [], .object⟩
  | "store" | "set" => some ⟨"set", [.object], .unit⟩
  | "exchange" | "getAndSet" => some ⟨"getAndSet", [.object], .object⟩
  | "compareAndSet" => some ⟨"compareAndSet", [.object, .object], .boolean⟩
  | "compareAndExchange" => some ⟨"compareAndExchange", [.object, .object], .object⟩
  | _ => none

private def arrayMethod (element : Carrier) (member : String) (java8 : Bool) : Option Method :=
  match member with
  | "loadAt" => some ⟨"get", [.int], element⟩
  | "storeAt" => some ⟨"set", [.int, element], .unit⟩
  | "exchangeAt" => some ⟨"getAndSet", [.int, element], element⟩
  | "compareAndSetAt" => some ⟨"compareAndSet", [.int, element, element], .boolean⟩
  | "compareAndExchangeAt" =>
      if java8 then none else some ⟨"compareAndExchange", [.int, element, element], element⟩
  | "fetchAndAddAt" => some ⟨"getAndAdd", [.int, element], element⟩
  | "addAndFetchAt" => some ⟨"addAndGet", [.int, element], element⟩
  | "fetchAndIncrementAt" => some ⟨"getAndIncrement", [.int], element⟩
  | "incrementAndFetchAt" => some ⟨"incrementAndGet", [.int], element⟩
  | "fetchAndDecrementAt" => some ⟨"getAndDecrement", [.int], element⟩
  | "decrementAndFetchAt" => some ⟨"decrementAndGet", [.int], element⟩
  | _ => none

private def candidate (owner member : String) (ownerIsCalleeParent isUserDeclaration java8 : Bool) :
    Option Method :=
  if ownerIsCalleeParent then
    if owner = referenceOwner then referenceMethod member else none
  else if isUserDeclaration then none
  else if owner = intArrayOwner then arrayMethod .int member java8
  else if owner = longArrayOwner then arrayMethod .long member java8
  else none

def plan (owner member : String)
    (ownerIsCalleeParent isUserDeclaration java8 hasLabels hasSpread : Bool)
    (arity : Nat) : Option Method :=
  if hasLabels || hasSpread then none
  else match candidate owner member ownerIsCalleeParent isUserDeclaration java8 with
    | none => none
    | some method => if method.parameters.length = arity then some method else none

theorem plan_accepts_only_matching_arity
    {owner member : String} {parent user java8 labels spread : Bool} {arity : Nat} {method : Method}
    (accepted : plan owner member parent user java8 labels spread arity = some method) :
    method.parameters.length = arity := by
  unfold plan at accepted
  split at accepted
  · contradiction
  · split at accepted
    · contradiction
    ·
      split at accepted
      · rename_i h
        cases accepted
        exact h
      · contradiction

theorem plan_rejects_labels (owner member : String) (parent user java8 spread : Bool) (arity : Nat) :
    plan owner member parent user java8 true spread arity = none := by
  simp [plan]

theorem plan_rejects_spread (owner member : String) (parent user java8 labels : Bool) (arity : Nat) :
    plan owner member parent user java8 labels true arity = none := by
  simp [plan]

theorem plan_rejects_user_array_member (owner member : String) (java8 labels spread : Bool) (arity : Nat) :
    plan owner member false true java8 labels spread arity = none := by
  cases labels <;> cases spread <;> rfl

theorem plan_excludes_java8_array_compare_and_exchange
    (owner : String) (user labels spread : Bool) (arity : Nat) :
    plan owner "compareAndExchangeAt" false user true labels spread arity = none := by
  have blocked : candidate owner "compareAndExchangeAt" false user true = none := by
    cases user
    · by_cases ints : owner = intArrayOwner
      · simp [candidate, ints, arrayMethod]
      · by_cases longs : owner = longArrayOwner <;> simp [candidate, ints, longs, arrayMethod]
    · rfl
  simp [plan, blocked]

end ParserProofs.JVMAtomicMethod
