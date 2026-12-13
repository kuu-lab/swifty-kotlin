run_lean_check '^CompilerCoreSemaTests\.CallsInPlacePromotionLeanTests/(selectsAndDeduplicatesCapturesByParameterSymbol)' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.CallsInPlacePromotionLeanTests/(mapsNamedLambdasAndRequiresAnUnconditionalCall)' "$@"
