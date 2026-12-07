/-!
# CRC-32 (KUU-4950)

Bit-level reference specification of the reflected-polynomial `0xEDB88320`
CRC-32 used by the ZIP reader and the JAR writer. The continuation API
carries the finalized checksum, with zero as the checksum of an empty prefix.
-/

namespace ParserProofs

/-- One bit step of the reflected update. -/
def crc32BitStep (crc : UInt32) : UInt32 :=
  if crc &&& 1 == 0 then crc >>> 1 else (crc >>> 1) ^^^ 0xEDB88320

/-- One byte step: xor the byte into the low bits, then 8 bit steps. -/
def crc32ByteStep (crc : UInt32) (byte : UInt8) : UInt32 :=
  let start := crc ^^^ (UInt32.ofNat byte.toNat)
  let step1 := crc32BitStep start
  let step2 := crc32BitStep step1
  let step3 := crc32BitStep step2
  let step4 := crc32BitStep step3
  let step5 := crc32BitStep step4
  let step6 := crc32BitStep step5
  let step7 := crc32BitStep step6
  crc32BitStep step7

/-- Running update over a byte list, continuing from a prior state. -/
def crc32Update (state : UInt32) : List UInt8 → UInt32
  | [] => state
  | b :: rest => crc32Update (crc32ByteStep state b) rest

def crc32Resume (checksum : UInt32) (bytes : List UInt8) : UInt32 :=
  ~~~(crc32Update (~~~checksum) bytes)

/-- Full checksum: seed `0xFFFFFFFF`, complement at the end. -/
def crc32 (bytes : List UInt8) : UInt32 :=
  crc32Resume 0 bytes

@[specialize]
def crc32UpdateFrom (read : Nat → UInt8) (offset : Nat) (state : UInt32) : Nat → UInt32
  | 0 => state
  | count + 1 => crc32UpdateFrom read (offset + 1) (crc32ByteStep state (read offset)) count

@[inline]
def crc32ResumeFrom (read : Nat → UInt8) (count : Nat) (checksum : UInt32) : UInt32 :=
  ~~~(crc32UpdateFrom read 0 (~~~checksum) count)

theorem crc32UpdateFrom_eq (read : Nat → UInt8) (offset : Nat) (state : UInt32) (count : Nat) :
    crc32UpdateFrom read offset state count =
      crc32Update state ((List.range' offset count).map read) := by
  induction count generalizing offset state with
  | zero => rfl
  | succ count ih =>
    rw [crc32UpdateFrom, List.range'_succ, List.map_cons, crc32Update, ih]

theorem crc32ResumeFrom_eq (read : Nat → UInt8) (count : Nat) (checksum : UInt32) :
    crc32ResumeFrom read count checksum = crc32Resume checksum ((List.range' 0 count).map read) := by
  simp [crc32ResumeFrom, crc32Resume, crc32UpdateFrom_eq]

theorem crc32Update_append (state : UInt32) (first second : List UInt8) :
    crc32Update state (first ++ second) = crc32Update (crc32Update state first) second := by
  induction first generalizing state with
  | nil => rfl
  | cons byte rest ih => simp [crc32Update, ih]

theorem crc32Resume_append (checksum : UInt32) (first second : List UInt8) :
    crc32Resume checksum (first ++ second) = crc32Resume (crc32Resume checksum first) second := by
  simp [crc32Resume, crc32Update_append]

theorem crc32Resume_chunks (checksum : UInt32) (chunks : List (List UInt8)) :
    chunks.foldl crc32Resume checksum = crc32Resume checksum chunks.flatten := by
  induction chunks generalizing checksum with
  | nil => simp [crc32Resume, crc32Update]
  | cons chunk rest ih => simp [ih, crc32Resume_append]

theorem crc32_spec (bytes : List UInt8) : crc32 bytes = ~~~(crc32Update 0xFFFFFFFF bytes) := rfl

/-- Chunked continuation composes: streaming `a ++ b` from `state` equals
    updating with `a` and continuing with `b`. This is the algebraic basis of
    the chunked scan used for large archives. -/
theorem crc32Update_append (state : UInt32) (a b : List UInt8) :
    crc32Update state (a ++ b) = crc32Update (crc32Update state a) b := by
  induction a generalizing state with
  | nil => rfl
  | cons head tail ih => simp only [List.cons_append, crc32Update, ih]

/-- Splitting input at any point and continuing the state yields the same
    final checksum as a single pass. -/
theorem crc32_split (bytes : List UInt8) (n : Nat) :
    crc32 bytes = ~~~(crc32Update (crc32Update 0xFFFFFFFF (bytes.take n)) (bytes.drop n)) := by
  unfold crc32
  rw [← crc32Update_append 0xFFFFFFFF (bytes.take n) (bytes.drop n), List.take_append_drop]

end ParserProofs
