#!/usr/bin/env bash
# Compile and run the PatPressureModel oracle standalone (needs a Swift toolchain; mirrors
# Tools/EcgPpgReference/build_hr_control.sh). This is research instrumentation, NOT part of any
# shipped app or package target.
set -euo pipefail
cd "$(dirname "$0")"
swiftc -O PatPressureModel.swift main.swift -o patbp_oracle
./patbp_oracle
