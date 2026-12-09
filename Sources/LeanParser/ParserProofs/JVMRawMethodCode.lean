namespace ParserProofs.JVMRawMethodCode

structure Bytes where
  limit : Nat
  read : Nat → UInt8

structure ByteRange where
  start : Nat
  stop : Nat
  deriving DecidableEq

structure Attribute where
  name : Nat
  payload : ByteRange
  deriving DecidableEq

def be16 (bytes : Bytes) (pos : Nat) : Nat :=
  (bytes.read pos).toNat * 256 + (bytes.read (pos + 1)).toNat

def be32 (bytes : Bytes) (pos : Nat) : Nat :=
  be16 bytes pos * 65536 + be16 bytes (pos + 2)

def attributeAt (bytes : Bytes) (pos : Nat) : Option Attribute := do
  if pos + 6 > bytes.limit then none else
    let stop := pos + 6 + be32 bytes (pos + 2)
    if stop > bytes.limit then none else
      some ⟨be16 bytes pos, ⟨pos + 6, stop⟩⟩

def scanAttributes (bytes : Bytes) : Nat → Nat → List Attribute → Option (List Attribute × Nat)
  | 0, pos, seen => some (seen, pos)
  | count + 1, pos, seen => do
    let attr ← attributeAt bytes pos
    scanAttributes bytes count attr.payload.stop (attr :: seen)

def selectedRange (matchesName : Nat → Bool) (latestFirst : List Attribute) : Option ByteRange :=
  (latestFirst.find? (matchesName ·.name)).map (·.payload)

structure MethodLayout where
  access : Nat
  name : Nat
  descriptor : Nat
  latestFirst : List Attribute
  code : Option ByteRange
  stop : Nat

def scanMethod (bytes : Bytes) (start : Nat) (isCode : Nat → Bool) : Option MethodLayout := do
  if start + 8 > bytes.limit then none else
    let (attrs, stop) ← scanAttributes bytes (be16 bytes (start + 6)) (start + 8) []
    return ⟨be16 bytes start, be16 bytes (start + 2), be16 bytes (start + 4), attrs,
      selectedRange isCode attrs, stop⟩

structure CodePrefix where
  maxStack : Nat
  maxLocals : Nat
  code : ByteRange
  exceptionCount : Nat
  attributesStart : Nat

def scanCodePrefix (bytes : Bytes) (start : Nat) : Option CodePrefix := do
  if start + 8 > bytes.limit then none else
    let length := be32 bytes (start + 4)
    let codeEnd := start + 8 + length
    if length = 0 ∨ codeEnd + 2 > bytes.limit then none else
      let exceptionCount := be16 bytes codeEnd
      let attributesStart := codeEnd + 2 + exceptionCount * 8
      if attributesStart + 2 > bytes.limit then none else
        some ⟨be16 bytes start, be16 bytes (start + 2), ⟨start + 8, codeEnd⟩,
          exceptionCount, attributesStart⟩

structure ExceptionRow where
  startPC : Nat
  endPC : Nat
  handlerPC : Nat
  catchType : Nat

def exceptionAt (bytes : Bytes) (header : CodePrefix) (index : Nat) : ExceptionRow :=
  let pos := header.code.stop + 2 + index * 8
  ⟨be16 bytes pos, be16 bytes (pos + 2), be16 bytes (pos + 4), be16 bytes (pos + 6)⟩

structure CodeLayout where
  header : CodePrefix
  stackMap : Option ByteRange
  stop : Nat

def scanCode (bytes : Bytes) (start : Nat) (isStackMap : Nat → Bool) : Option CodeLayout := do
  let header ← scanCodePrefix bytes start
  let (attrs, stop) ← scanAttributes bytes (be16 bytes header.attributesStart)
    (header.attributesStart + 2) []
  return ⟨header, selectedRange isStackMap attrs, stop⟩

theorem be16_lt (bytes : Bytes) (pos : Nat) : be16 bytes pos < 65536 := by
  have hi := (bytes.read pos).toNat_lt
  have lo := (bytes.read (pos + 1)).toNat_lt
  unfold be16
  omega

theorem be32_lt (bytes : Bytes) (pos : Nat) : be32 bytes pos < 4294967296 := by
  have hi := be16_lt bytes pos
  have lo := be16_lt bytes (pos + 2)
  unfold be32
  omega

theorem attributeAt_iff {bytes : Bytes} {pos : Nat} {attr : Attribute} :
    attributeAt bytes pos = some attr ↔
      pos + 6 + be32 bytes (pos + 2) ≤ bytes.limit ∧
      attr = ⟨be16 bytes pos, ⟨pos + 6, pos + 6 + be32 bytes (pos + 2)⟩⟩ := by
  unfold attributeAt
  split
  next h => simp; omega
  next h =>
    dsimp only
    split
    next h => simp; omega
    next h => simp [Nat.le_of_not_gt h, eq_comm]

inductive AttributeChain (bytes : Bytes) : Nat → Nat → List Attribute → Nat → Prop where
  | empty : AttributeChain bytes 0 pos [] pos
  | next : attributeAt bytes pos = some attr →
      AttributeChain bytes count attr.payload.stop rest stop →
      AttributeChain bytes (count + 1) pos (attr :: rest) stop

theorem scanAttributes_chain {bytes : Bytes} {count pos seen attrs stop} :
    scanAttributes bytes count pos seen = some (attrs, stop) →
      ∃ forward, AttributeChain bytes count pos forward stop ∧ attrs = forward.reverse ++ seen := by
  induction count generalizing pos seen with
  | zero =>
    intro result
    simp [scanAttributes] at result
    rcases result with ⟨rfl, rfl⟩
    exact ⟨[], .empty, rfl⟩
  | succ count ih =>
    intro result
    cases step : attributeAt bytes pos with
    | none => simp [scanAttributes, step] at result
    | some attr =>
      simp [scanAttributes, step] at result
      obtain ⟨forward, chain, rfl⟩ := ih result
      exact ⟨attr :: forward, .next step chain, by simp [List.append_assoc]⟩

theorem AttributeChain.bounds {bytes : Bytes} {count pos attrs stop}
    (chain : AttributeChain bytes count pos attrs stop) (bounded : pos ≤ bytes.limit) :
    pos ≤ stop ∧ stop ≤ bytes.limit ∧
      ∀ attr ∈ attrs, pos ≤ attr.payload.start ∧ attr.payload.start ≤ attr.payload.stop ∧
        attr.payload.stop ≤ stop := by
  induction chain with
  | empty => simp [bounded]
  | @next pos attr count rest stop header tail ih =>
    obtain ⟨fits, rfl⟩ := attributeAt_iff.mp header
    obtain ⟨lower, upper, ranges⟩ := ih fits
    dsimp only at lower ranges ⊢
    refine ⟨by omega, upper, ?_⟩
    intro item member
    rcases List.mem_cons.mp member with rfl | member
    · dsimp only
      exact ⟨by omega, by omega, lower⟩
    · obtain ⟨lo, ordered, hi⟩ := ranges item member
      exact ⟨by omega, ordered, hi⟩

theorem scanMethod_layout {bytes : Bytes} {start isCode layout}
    (result : scanMethod bytes start isCode = some layout) :
    start + 8 ≤ bytes.limit ∧
      layout.access = be16 bytes start ∧ layout.name = be16 bytes (start + 2) ∧
      layout.descriptor = be16 bytes (start + 4) ∧
      AttributeChain bytes (be16 bytes (start + 6)) (start + 8) layout.latestFirst.reverse layout.stop ∧
      layout.code = selectedRange isCode layout.latestFirst := by
  unfold scanMethod at result
  split at result
  next => simp at result
  next header =>
    cases scan : scanAttributes bytes (be16 bytes (start + 6)) (start + 8) [] with
    | none => simp [scan] at result
    | some fields =>
      obtain ⟨attrs, stop⟩ := fields
      simp [scan] at result
      subst layout
      obtain ⟨forward, chain, rfl⟩ := scanAttributes_chain scan
      simpa using And.intro (Nat.le_of_not_gt header) chain

theorem scanCodePrefix_layout {bytes : Bytes} {start header}
    (result : scanCodePrefix bytes start = some header) :
    start + 8 ≤ bytes.limit ∧
      header.maxStack = be16 bytes start ∧ header.maxLocals = be16 bytes (start + 2) ∧
      header.code.start = start + 8 ∧ header.code.stop = start + 8 + be32 bytes (start + 4) ∧
      header.code.start < header.code.stop ∧ header.code.stop + 2 ≤ bytes.limit ∧
      header.exceptionCount = be16 bytes header.code.stop ∧
      header.attributesStart = header.code.stop + 2 + header.exceptionCount * 8 ∧
      header.attributesStart + 2 ≤ bytes.limit := by
  unfold scanCodePrefix at result
  split at result
  next => simp at result
  next headerFits =>
    dsimp only at result
    split at result
    next => simp at result
    next code =>
      split at result
      next => simp at result
      next tail =>
        simp at result
        subst header
        refine ⟨Nat.le_of_not_gt headerFits, rfl, rfl, rfl, rfl, ?_, ?_, rfl, rfl,
          Nat.le_of_not_gt tail⟩ <;> (dsimp only; omega)

theorem exceptionAt_in_bounds {bytes : Bytes} {start header index}
    (result : scanCodePrefix bytes start = some header) (row : index < header.exceptionCount) :
    header.code.stop + 2 + index * 8 + 8 ≤ header.attributesStart ∧
      header.attributesStart + 2 ≤ bytes.limit := by
  obtain ⟨_, _, _, _, _, _, _, _, attrs, fits⟩ := scanCodePrefix_layout result
  exact ⟨by omega, fits⟩

theorem scanCode_layout {bytes : Bytes} {start isStackMap layout}
    (result : scanCode bytes start isStackMap = some layout) :
    scanCodePrefix bytes start = some layout.header ∧
      ∃ attrs, AttributeChain bytes (be16 bytes layout.header.attributesStart)
        (layout.header.attributesStart + 2) attrs layout.stop ∧
      layout.stackMap = selectedRange isStackMap attrs.reverse := by
  cases prefixScan : scanCodePrefix bytes start with
  | none => simp [scanCode, prefixScan] at result
  | some header =>
    cases scan : scanAttributes bytes (be16 bytes header.attributesStart) (header.attributesStart + 2) [] with
    | none => simp [scanCode, prefixScan, scan] at result
    | some fields =>
      obtain ⟨attrs, stop⟩ := fields
      simp [scanCode, prefixScan, scan] at result
      subst layout
      obtain ⟨forward, chain, rfl⟩ := scanAttributes_chain scan
      exact ⟨rfl, forward, chain, by simp⟩

theorem selectedRange_latest (matchesName : Nat → Bool) (latest rest : List Attribute)
    (attr : Attribute) (skipped : ∀ entry ∈ latest, matchesName entry.name = false)
    (hit : matchesName attr.name = true) :
    selectedRange matchesName (latest ++ attr :: rest) = some attr.payload := by
  induction latest with
  | nil => simp [selectedRange, hit]
  | cons entry tail ih =>
    have miss := skipped entry (by simp)
    have next := ih (fun other member => skipped other (List.mem_cons_of_mem _ member))
    simpa [selectedRange, miss] using next

end ParserProofs.JVMRawMethodCode
