import ParserProofs.InlineSnapshotScheduling

namespace ParserProofs.InlineSnapshotScheduling

@[extern "kswiftk_lean_inline_snapshot_read_dependencies"]
opaque readDependencies (context : USize) (symbol : Symbol) : IO (Array Dependency)

@[export kswiftk_lean_inline_snapshot_schedule]
def scheduleSnapshots (context : USize) (roots : Array Symbol) : IO (Array Symbol) :=
  schedule roots (readDependencies context)

end ParserProofs.InlineSnapshotScheduling
