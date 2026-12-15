import Std

namespace ParserProofs.Runtime.IncrementalBuildKey

structure ScanInput where
  bytes : ByteArray
  fieldCount : UInt64
  targetFieldCount : UInt64
  hasStdlibArtifact : Bool
  includeStdlib : Bool
  stdlibOnly : Bool

structure ScanResult where
  words : Array UInt64

inductive ManifestSource where
  | none | artifact | bundled
  deriving DecidableEq

def manifestSource (hasArtifact includeStdlib stdlibOnly : Bool) : ManifestSource :=
  if hasArtifact then .artifact
  else if includeStdlib || stdlibOnly then .bundled
  else .none

private def manifestCode : ManifestSource → UInt64
  | .none => 0
  | .artifact => 1
  | .bundled => 2

private def ascii (s : String) : List UInt8 :=
  s.toUTF8.data.toList

def affectsOutput (flag : List UInt8) : Bool :=
  !([ascii "incremental", ascii "no-incremental", ascii "incremental-stats",
     ascii "time-phases"].contains flag || (flag.take 5 == ascii "jobs="))

def selectedFlags (flags : List (List UInt8)) : List (List UInt8 × Nat) :=
  flags.zipIdx.filter (fun (flag, _) => affectsOutput flag)

private def orderedFields (fields : List (List UInt8)) : List UInt64 :=
  let present := fields.zipIdx.filter (fun (field, _) => field.head? == some 1)
  let ordered := present.mergeSort (fun (left, _) (right, _) => !((right.drop 1).lex (left.drop 1)))
  ordered.map (fun (_, index) => index.toUInt64)

private def decodeRecords (bytes : List UInt8) : List (List UInt8) :=
  let (records, _) := bytes.foldl (fun (records, record) byte =>
    if byte == 0 then (record.reverse :: records, []) else (records, byte :: record)) ([], [])
  records.reverse

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let records := decodeRecords input.bytes.data.toList
  let fields := orderedFields (records.take input.fieldCount.toNat)
  let remaining := records.drop input.fieldCount.toNat
  let targetFields := orderedFields (remaining.take input.targetFieldCount.toNat)
  let flags := selectedFlags (remaining.drop input.targetFieldCount.toNat)
  let manifest := manifestSource input.hasStdlibArtifact input.includeStdlib input.stdlibOnly
  ⟨#[manifestCode manifest, fields.length.toUInt64, targetFields.length.toUInt64] ++
    fields.toArray ++ targetFields.toArray ++ (flags.map (fun (_, index) => index.toUInt64)).toArray⟩

theorem selectsArtifact (includeStdlib stdlibOnly : Bool) :
    manifestSource true includeStdlib stdlibOnly = .artifact := rfl

theorem selectsBundledForStdlibOnly (includeStdlib : Bool) :
    manifestSource false includeStdlib true = .bundled := by
  cases includeStdlib <;> rfl

theorem flagsAreStable (flags : List (List UInt8)) :
    (selectedFlags flags).Sublist flags.zipIdx :=
  List.filter_sublist

#guard orderedFields [[1, 122], [2, 97], [1, 98], [1, 97]] == [3, 2, 0]

example :
    (selectedFlags [ascii "time-phases", ascii "opt-in=A", ascii "jobs=4",
      ascii "jobs", [], ascii "opt-in=A"]).map Prod.snd = [1, 3, 4, 5] := by decide

end ParserProofs.Runtime.IncrementalBuildKey
