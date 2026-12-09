import ParserProofs.TestSuiteHooks

namespace ParserProofs.Runtime.TestSuiteHooksFFI

open ParserProofs.TestSuiteHooks

/- Input flags by method index: bit 0 = declared, bit 1 = private, bit 2 = BeforeClass,
   bit 3 = AfterClass. Output words are [beforeCount, beforeIndices..., afterIndices...]. -/
@[extern "kswiftk_lean_test_suite_hook_flags"]
opaque readFlags (context index : USize) : UInt8

@[extern "kswiftk_lean_test_suite_hook_name_lt"]
opaque nameLT (context lhs rhs : USize) : Bool

@[extern "kswiftk_lean_test_suite_hook_write"]
opaque write (context : USize) (value : UInt64) : IO Unit

@[export kswiftk_lean_test_suite_hooks_compute]
def compute (context count : USize) (hasSuite : Bool) : IO UInt64 := do
  let hooks := (List.range count.toNat).map fun index =>
    let flags := readFlags context index.toUSize
    ⟨index, flags &&& 1 != 0, flags &&& 2 != 0, flags &&& 4 != 0, flags &&& 8 != 0⟩
  let (before, after) := plan hasSuite (fun lhs rhs => nameLT context lhs.toUSize rhs.toUSize) hooks
  write context before.length.toUInt64
  for index in before do
    write context index.toUInt64
  for index in after do
    write context index.toUInt64
  return (1 + before.length + after.length).toUInt64

end ParserProofs.Runtime.TestSuiteHooksFFI
