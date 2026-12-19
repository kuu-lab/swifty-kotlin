/-!
# JAR manifest Main-Class wrapping (KUU-4951)

Models the manifest assembly in `JVMJarArchive.emit`: the constant
`Manifest-Version: 1.0` header, then the `Main-Class: <dotted name>` line
wrapped so no physical line exceeds 72 bytes including CRLF — first line
carries up to 70 content bytes, continuation lines a leading space plus up
to 69 content bytes — then a final empty line.

Bytes are modelled as `Nat`. Input: the `Main-Class: ...` content bytes and
whether a main class exists. Output: the full manifest byte sequence.
-/

namespace ParserProofs

/-- `Manifest-Version: 1.0\r\n` as bytes. -/
def mwVersionHeader : List Nat :=
  ("Manifest-Version: 1.0".toList.map Char.toNat) ++ [13, 10]

/-- Emit the wrapped Main-Class lines (no trailing empty line). Fuel is the
    input length; every iteration consumes at least one byte. -/
def mwWrapAux : Nat → List Nat → Nat → List Nat
  | _, [], _ => []
  | 0, _, _ => []
  | fuel + 1, bytes, offset =>
    if bytes.length ≤ offset then []
    else
      let isFirst := offset == 0
      let take := if isFirst then 70 else 69
      let chunk := (bytes.drop offset).take take
      let lineBytes := (if isFirst then [] else [32]) ++ chunk ++ [13, 10]
      lineBytes ++ mwWrapAux fuel bytes (offset + chunk.length)

/-- Full manifest bytes for the given Main-Class content and main flag. -/
def mwManifest (mainLine : List Nat) (hasMain : Bool) : List Nat :=
  let body := if hasMain then mwWrapAux mainLine.length mainLine 0 else []
  mwVersionHeader ++ body ++ [13, 10]

private def mwWrapFastGo : Nat → Bool → List Nat → Array Nat → Array Nat
  | 0, _, _, out => out
  | _ + 1, _, [], out => out
  | fuel + 1, isFirst, b :: bs, out =>
    let rem := b :: bs
    let take := if isFirst then 70 else 69
    let chunk := rem.take take
    let out := if isFirst then out else out.push 32
    let out := chunk.foldl Array.push out
    let out := (out.push 13).push 10
    mwWrapFastGo fuel false (rem.drop take) out

private def mwManifestFast (mainLine : List Nat) (hasMain : Bool) : List Nat :=
  let body := if hasMain then (mwWrapFastGo mainLine.length true mainLine #[]).toList else []
  mwVersionHeader ++ body ++ [13, 10]

private theorem foldl_push_toList {α : Type} (xs : List α) (out : Array α) :
    (xs.foldl Array.push out).toList = out.toList ++ xs := by
  simp

private theorem mwWrapFastGo_eq (fuel : Nat) (bytes : List Nat) (offset : Nat)
    (out : Array Nat) :
    (mwWrapFastGo fuel (offset == 0) (bytes.drop offset) out).toList =
      out.toList ++ mwWrapAux fuel bytes offset := by
  induction fuel generalizing offset out with
  | zero =>
    cases bytes <;> simp [mwWrapFastGo, mwWrapAux]
  | succ fuel ih =>
    by_cases hlt : offset < bytes.length
    · cases hdrop : bytes.drop offset with
      | nil =>
        have hlen := congrArg List.length hdrop
        simp at hlen
        omega
      | cons b bs =>
        have hnonempty : bytes ≠ [] := by
          intro hnil
          subst hnil
          simp at hlt
        have hstep : mwWrapAux (fuel + 1) bytes offset =
            ((if (offset == 0) then [] else [32]) ++ (bytes.drop offset).take (if (offset == 0) then 70 else 69) ++ [13, 10]) ++
              mwWrapAux fuel bytes (offset + ((bytes.drop offset).take (if (offset == 0) then 70 else 69)).length) := by
          cases bytes with
          | nil => exact absurd rfl hnonempty
          | cons x xs =>
            simp only [mwWrapAux, Nat.not_le.mpr hlt, ↓reduceIte]
        rw [hstep]
        simp only [mwWrapFastGo]
        have hnext_drop : bytes.drop (offset + ((b :: bs).take (if (offset == 0) then 70 else 69)).length) =
            (b :: bs).drop (if (offset == 0) then 70 else 69) := by
          rw [← List.drop_drop, hdrop]
          by_cases hle : (if (offset == 0) then 70 else 69) ≤ (b :: bs).length
          · rw [List.length_take_of_le hle]
          · have hge : (b :: bs).length ≤ (if (offset == 0) then 70 else 69) := by omega
            rw [List.take_of_length_le hge, List.drop_eq_nil_of_le (Nat.le_refl _), List.drop_eq_nil_of_le hge]
        have hih := ih (offset + ((b :: bs).take (if (offset == 0) then 70 else 69)).length)
          ((((if (offset == 0) then out else out.push 32)
            |> (b :: bs |>.take (if (offset == 0) then 70 else 69)).foldl Array.push).push 13).push 10)
        have hflag : (offset + ((b :: bs).take (if (offset == 0) then 70 else 69)).length == 0) = false := by
          by_cases ho : offset = 0 <;> simp [ho]
        rw [hflag, hnext_drop] at hih
        rw [hdrop]
        simpa [foldl_push_toList, List.append_assoc,
          show (if offset = 0 then out else out.push 32).toList =
            out.toList ++ (if offset = 0 then [] else [32]) by
            by_cases ho : offset = 0 <;> simp [ho]] using hih
    · have hle : bytes.length ≤ offset := Nat.le_of_not_lt hlt
      have hdrop : bytes.drop offset = [] := List.drop_eq_nil_of_le hle
      rw [hdrop]
      cases bytes with
      | nil => simp [mwWrapFastGo, mwWrapAux]
      | cons b bs =>
        simp only [List.length_cons] at hle
        simp [mwWrapFastGo, mwWrapAux, hle]

@[csimp] private theorem mwManifest_eq_fast : @mwManifest = @mwManifestFast := by
  funext mainLine hasMain
  simp only [mwManifest, mwManifestFast]
  cases hasMain with
  | false => rfl
  | true =>
    have h := mwWrapFastGo_eq mainLine.length mainLine 0 #[]
    simp only [beq_self_eq_true, List.drop_zero, List.nil_append] at h
    rw [h]

/-- Strip continuation spaces and line breaks: inverse used by the tests.
    Collects content bytes of the Main-Class section (everything between the
    version header and the final empty line, dropping CR/LF and the space at
    each continuation start). -/
def mwUnwrap : List Nat → Bool → List Nat
  | [], _ => []
  | 13 :: 10 :: rest, _ =>
    -- end of a physical line: the next byte (if any) starts a continuation
    mwUnwrap rest true
  | 32 :: rest, true =>
    -- continuation leading space: dropped
    mwUnwrap rest false
  | b :: rest, _ => b :: mwUnwrap rest false

end ParserProofs
