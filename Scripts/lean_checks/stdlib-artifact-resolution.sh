#!/bin/sh
set -eu
run_lean_check '^CompilerBackendTests\.StdlibArtifactCacheTests/(packagedCandidates|invalidExplicitArtifact|validExplicitArtifact|invalidPackagedArtifact|allRejectedPackagedArtifacts|unavailableCacheIsReported)' "$@"
