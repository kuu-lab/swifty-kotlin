/-
KType reflection ordering of enclosing type arguments.

In the compiler's type system a nested class type stores its enclosing type
arguments flattened in outermost-first order: for `Outer<A>.Middle<B>.Inner`
the storage is `[A, B]`. Reflection, however, exposes `KType.arguments`
innermost-first — on the JVM `typeOf<Outer<String>.Middle<Double>.Inner<Int>>()`
is `[Int, Double, String]` once the inner class's own leading argument is
counted, so the enclosing part must be emitted `[B, A]`.

The reordering walks the enclosing owners from the innermost outward and
consumes one contiguous tile per owner from the back of the storage list:

* a non-generic owner (arity zero) is skipped and consumes nothing;
* an owner whose arity exceeds the remaining element count is skipped as
  well — this happens for generic ancestors beyond the end of the inner-class
  chain, which never contributed to the flattened storage;
* elements never attributed to any owner form the leading remainder and are
  emitted last, preserving their storage order.

Because every consumed tile shrinks the remaining prefix by exactly its own
width, the tiles plus the remainder partition the input: the output is always
a permutation of the storage list of the same length. That property is what
makes the index-plan transport sound — the FFI boundary ships positions into
the storage list and the caller gathers elements at those positions.
-/

namespace ParserProofs.KTypeEnclosingArgumentOrder

/-- Inner-to-outer consumption loop. `args` is the flattened enclosing type
    argument list in storage order, `remaining` the number of not yet
    attributed leading elements, and the arity list walks the enclosing owners
    from the innermost outward. A positive arity that still fits consumes the
    trailing `arity` elements of the remaining prefix as one contiguous tile;
    any other owner is skipped. Unattributed leading elements are emitted
    last. -/
def loop (args : List α) : List Nat → Nat → List α
  | [], remaining => args.take remaining
  | arity :: rest, remaining =>
    if 0 < arity ∧ arity ≤ remaining then
      let start := remaining - arity
      (args.drop start).take arity ++ loop args rest start
    else
      loop args rest remaining

/-- The reordering applied to a flattened enclosing type argument list in
    storage order: owner tiles innermost-first, unattributed remainder last. -/
def reflectionOrder (arities : List Nat) (args : List α) : List α :=
  loop args arities args.length

/-- Linear-time consumption loop over the reversed remaining prefix. Taking
    and dropping the next tile advances the carried list tail, so each storage
    element is inspected only in the one tile (or remainder) that contains it.
    The proof-oriented `loop` instead repeatedly drops into the original list,
    which is quadratic for long arity-one owner chains. -/
private def loopRev (reversedPrefix : List α) (remaining : Nat) : List Nat → List α
  | [] => reversedPrefix.reverse
  | arity :: rest =>
    if 0 < arity ∧ arity ≤ remaining then
      (reversedPrefix.take arity).reverse ++
        loopRev (reversedPrefix.drop arity) (remaining - arity) rest
    else
      loopRev reversedPrefix remaining rest

private theorem loopRev_eq (args : List α) (arities : List Nat) (remaining : Nat)
    (fits : remaining ≤ args.length) :
    loopRev (args.take remaining).reverse remaining arities = loop args arities remaining := by
  induction arities generalizing remaining with
  | nil => simp [loopRev, loop]
  | cons arity rest ih =>
    rw [loopRev, loop]
    split
    · rename_i accepted
      obtain ⟨hpos, hfit⟩ := accepted
      have length_take : (args.take remaining).length = remaining := by
        rw [List.length_take, Nat.min_eq_left fits]
      have tile_eq :
          ((args.take remaining).reverse.take arity).reverse =
            (args.drop (remaining - arity)).take arity := by
        rw [List.take_reverse, List.reverse_reverse, length_take, List.drop_take]
        congr 2
        omega
      have tail_eq :
          (args.take remaining).reverse.drop arity =
            (args.take (remaining - arity)).reverse := by
        rw [List.drop_reverse, length_take, List.take_take, Nat.min_eq_left]
        omega
      rw [tile_eq, tail_eq]
      exact (List.append_right_inj ((args.drop (remaining - arity)).take arity)).mpr
        (ih (remaining - arity) (by omega))
    · exact ih remaining fits

/-- Linear-time implementation of `reflectionOrder`. -/
private def reflectionOrderTR (arities : List Nat) (args : List α) : List α :=
  loopRev args.reverse args.length arities

private theorem reflectionOrderTR_eq (arities : List Nat) (args : List α) :
    reflectionOrderTR arities args = reflectionOrder arities args := by
  rw [reflectionOrderTR, reflectionOrder]
  have equality := loopRev_eq args arities args.length (Nat.le_refl _)
  rwa [List.take_length] at equality

@[csimp] private theorem reflectionOrder_eq_reflectionOrderTR : @reflectionOrder = @reflectionOrderTR := by
  funext α arities args
  exact (reflectionOrderTR_eq arities args).symm

/-- The transport plan for the FFI boundary: positions into the storage-order
    list, in reflection order. -/
def indexPlan (arities : List Nat) (total : Nat) : List Nat :=
  reflectionOrder arities (List.range total)

/-- Tiling identity: a tile of width `arity` dropped at `start` reattaches to
    the leading prefix of length `start` as the prefix of length
    `start + arity`. Holds unconditionally because `take`/`drop` saturate. -/
theorem take_tile_append (args : List α) (start arity : Nat) :
    args.take start ++ (args.drop start).take arity = args.take (start + arity) := by
  rw [List.take_add]

/-- Core invariant: the loop rearranges exactly the leading `remaining`
    elements of the input — nothing is dropped, duplicated, or invented. -/
theorem loop_perm (args : List α) (arities : List Nat) (remaining : Nat) :
    List.Perm (loop args arities remaining) (args.take remaining) := by
  induction arities generalizing remaining with
  | nil => exact List.Perm.refl _
  | cons arity rest ih =>
    rw [loop]
    split
    · rename_i h
      obtain ⟨hpos, hfit⟩ := h
      have tile_perm :
          List.Perm
            ((args.drop (remaining - arity)).take arity ++ loop args rest (remaining - arity))
            ((args.drop (remaining - arity)).take arity ++ args.take (remaining - arity)) :=
        List.Perm.append_left _ (ih (remaining - arity))
      have comm :
          List.Perm
            ((args.drop (remaining - arity)).take arity ++ args.take (remaining - arity))
            (args.take (remaining - arity) ++ (args.drop (remaining - arity)).take arity) :=
        List.perm_append_comm
      have tiling :
          args.take (remaining - arity) ++ (args.drop (remaining - arity)).take arity =
            args.take remaining := by
        rw [take_tile_append]
        congr 1
        omega
      rw [tiling] at comm
      exact tile_perm.trans comm
    · exact ih remaining

/-- The reordered reflection arguments are a permutation of the storage
    list. -/
theorem reflectionOrder_perm (arities : List Nat) (args : List α) :
    List.Perm (reflectionOrder arities args) args := by
  have h := loop_perm args arities args.length
  rwa [List.take_length] at h

/-- Length preservation: the reflection order emits exactly one element per
    storage element. -/
theorem reflectionOrder_length (arities : List Nat) (args : List α) :
    (reflectionOrder arities args).length = args.length :=
  (reflectionOrder_perm arities args).length_eq

/-- The reordering is purely positional: it commutes with any element-wise
    mapping. -/
theorem loop_map (f : α → β) (args : List α) (arities : List Nat) (remaining : Nat) :
    loop (args.map f) arities remaining = (loop args arities remaining).map f := by
  induction arities generalizing remaining with
  | nil => rw [loop, loop, ← List.map_take]
  | cons arity rest ih =>
    rw [loop, loop]
    split
    · simp only [List.map_append, ← List.map_take, ← List.map_drop]
      rw [ih]
    · exact ih remaining

/-- The full reordering commutes with element-wise mapping. -/
theorem reflectionOrder_map (f : α → β) (arities : List Nat) (args : List α) :
    reflectionOrder arities (args.map f) = (reflectionOrder arities args).map f := by
  rw [reflectionOrder, reflectionOrder, List.length_map, loop_map]

/-- The index plan is a permutation of every valid storage position. -/
theorem indexPlan_perm (arities : List Nat) (total : Nat) :
    List.Perm (indexPlan arities total) (List.range total) :=
  reflectionOrder_perm arities (List.range total)

/-- The plan length matches the storage element count exactly. -/
theorem indexPlan_length (arities : List Nat) (total : Nat) :
    (indexPlan arities total).length = total := by
  have h := (indexPlan_perm arities total).length_eq
  rwa [List.length_range] at h

/-- Every planned position is a valid storage index, so the caller's gather
    can never read out of bounds. -/
theorem indexPlan_mem_lt (arities : List Nat) (total i : Nat)
    (h : i ∈ indexPlan arities total) : i < total := by
  have hp := indexPlan_perm arities total
  have mem : i ∈ List.range total := hp.mem_iff.mp h
  exact List.mem_range.mp mem

/-- Positions never repeat: each storage element is emitted exactly once. -/
theorem indexPlan_nodup (arities : List Nat) (total : Nat) :
    (indexPlan arities total).Nodup :=
  (indexPlan_perm arities total).nodup_iff.mpr List.nodup_range

-- Edge-case pinning, mirroring the product behavior case by case.

-- Multiple generic owners reverse the storage order tile by tile:
-- `[A, B]` for `Outer<A>.Middle<B>.Inner` becomes `[B, A]`.
example : reflectionOrder [1, 1] ['a', 'b'] = ['b', 'a'] := by native_decide

-- Three owners reverse fully; tiles keep their internal order.
example : reflectionOrder [1, 1, 1] [1, 2, 3] = [3, 2, 1] := by native_decide
example : reflectionOrder [2, 1] ['a', 'b', 'c'] = ['b', 'c', 'a'] := by native_decide

-- A non-generic owner consumes nothing, so for
-- `Outer<A>.NonGenericMiddle.Inner` the storage `[A]` is unchanged; in a
-- longer chain the skipped owner simply drops out of the tile sequence.
example : reflectionOrder [0, 1] ['a'] = ['a'] := by native_decide
example : reflectionOrder [1, 0, 2] ['a', 'b', 'c'] = ['c', 'a', 'b'] := by native_decide

-- An owner whose arity exceeds the remaining count is skipped exactly like a
-- non-generic owner — the case of generic ancestors beyond the inner chain.
example : reflectionOrder [5, 1] [0, 1] = [1, 0] := by native_decide
example : reflectionOrder [0, 1] ['a', 'b'] = reflectionOrder [5, 1] ['a', 'b'] := by native_decide

-- Elements never attributed to any owner keep their storage order and go
-- last, after every consumed tile.
example : reflectionOrder [1] ['a', 'b', 'c'] = ['c', 'a', 'b'] := by native_decide

-- With no owners at all, or only skipped ones, the whole input is remainder
-- and the order is unchanged.
example : reflectionOrder [] ['a', 'b'] = ['a', 'b'] := by native_decide
example : reflectionOrder [0, 0] ['x', 'y'] = ['x', 'y'] := by native_decide

-- The index plan agrees with the reordering element by element.
example : indexPlan [2, 1] 3 = [1, 2, 0] := by native_decide
example : indexPlan [1] 3 = [2, 0, 1] := by native_decide

end ParserProofs.KTypeEnclosingArgumentOrder
