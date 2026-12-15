run_lean_check '^CompilerCoreSemaTests\.ObjectLiteralOuterReceiversLeanTests/(followsInnerClassesAndInheritedOwnersWithinStaticBoundary)' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.ObjectLiteralOuterReceiversLeanTests/(objectCapturesOuterValAndLiveReceiverForInheritedVar)' "$@"
