import Std.Data.HashSet
import ParserProofs.ComparableCharComponents

set_option warningAsError true

namespace ParserProofs.Runtime.ComparableCharComponents

open ParserProofs.ComparableCharComponents

structure ScanInput where
  bytes : ByteArray
  candidateCount : UInt64
  edgeCount : UInt64
  badCount : UInt64

structure ScanResult where
  words : Array UInt64

private def readU16LE (bytes : ByteArray) (offset : Nat) : Nat :=
  (bytes.get! offset).toNat + (bytes.get! (offset + 1)).toNat * 256

private def findRootCompressed (parents : Array Nat) (x : Nat) : Nat × Array Nat := Id.run do
  let mut curr := x
  let mut steps := 0
  let limit := parents.size + 1
  while steps < limit do
    let p := parents.getD curr curr
    if p == curr then
      break
    curr := p
    steps := steps + 1
  let root := curr
  let mut ps := parents
  curr := x
  steps := 0
  while steps < limit do
    let p := ps.getD curr curr
    if p == curr then
      break
    ps := ps.set! curr root
    curr := p
    steps := steps + 1
  return (root, ps)

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let count := input.candidateCount.toNat
  let edgeCount := input.edgeCount.toNat
  let badCount := input.badCount.toNat
  let bytes := input.bytes
  let totalBytes := bytes.size

  let mut parents : Array Nat := Array.mkEmpty count
  for i in [0:count] do
    parents := parents.push i

  for e in [0:edgeCount] do
    let off := e * 4
    if off + 4 > totalBytes then
      break
    let a := readU16LE bytes off
    let b := readU16LE bytes (off + 2)
    let (rootA, p1) := findRootCompressed parents a
    let (rootB, p2) := findRootCompressed p1 b
    parents := if rootA == rootB then p2 else p2.set! rootB rootA

  let badBase := edgeCount * 4
  let mut badRoots : Std.HashSet Nat := {}
  for bIdx in [0:badCount] do
    let off := badBase + bIdx * 2
    if off + 2 > totalBytes then
      break
    let node := readU16LE bytes off
    if node < count then
      let (root, pNext) := findRootCompressed parents node
      parents := pNext
      badRoots := badRoots.insert root

  let mut selected : Array Nat := #[]
  for i in [0:count] do
    let (root, pNext) := findRootCompressed parents i
    parents := pNext
    if !badRoots.contains root then
      selected := selected.push i

  let mut words : Array UInt64 := Array.mkEmpty (selected.size + 1)
  words := words.push (UInt64.ofNat selected.size)
  for idx in selected do
    words := words.push (UInt64.ofNat idx)
  return ⟨words⟩

end ParserProofs.Runtime.ComparableCharComponents
