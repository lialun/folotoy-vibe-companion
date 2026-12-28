#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
output="$(mktemp -d /tmp/vibe-voice-tests.XXXXXX)"
trap 'rm -rf -- "${output}"' EXIT
xcrun swiftc -swift-version 5 -Onone \
    "${root}/macos/app/VoicePolicy.swift" \
    "${root}/macos/app/Protocol.swift" \
    "${root}/macos/app/DeviceDiscovery.swift" \
    "${root}/macos/app/TransportPolicy.swift" \
    "${root}/macos/app/Shortcut.swift" \
    "${root}/macos/app/ComputerSwitch.swift" \
    "${root}/macos/app/ComputerSwitchHotKey.swift" \
    "${root}/macos/app/ConnectionPresentation.swift" \
    "${root}/macos/app/ComputerSwitchTests.swift" \
    "${root}/macos/app/VoiceProtocol.swift" \
    "${root}/macos/app/VoiceFeedback.swift" \
    "${root}/macos/app/VoiceFeedbackTests.swift" \
    "${root}/macos/app/VoiceMerge.swift" \
    "${root}/macos/app/VoiceRepair.swift" \
    "${root}/macos/app/BLEWriteBuffer.swift" \
    "${root}/macos/app/BLEWriteFlight.swift" \
    "${root}/macos/app/BLEWritePacing.swift" \
    "${root}/macos/app/VoiceRepairTests.swift" \
    "${root}/macos/app/VoiceSession.swift" \
    "${root}/macos/app/InputCommands.swift" \
    "${root}/macos/app/PCMRing.swift" \
    "${root}/macos/app/PCMContinuity.swift" \
    "${root}/macos/app/VoiceMergeTests.swift" \
    "${root}/macos/app/VoiceSessionTests.swift" \
    "${root}/macos/app/InputCommandTests.swift" \
    "${root}/macos/app/BLEFrame.swift" \
    "${root}/macos/app/BLEFrameTests.swift" \
    "${root}/tests/macos/voice/main.swift" \
    -o "${output}/voice-tests"
"${output}/voice-tests"
xcrun swiftc -swift-version 5 -Onone \
    "${root}/macos/voice-bench/VoiceBenchPlan.swift" \
    "${root}/tests/macos/voice-bench/main.swift" -o "${output}/bench-plan-tests"
"${output}/bench-plan-tests"
xcrun swiftc -swift-version 5 -Onone \
    "${root}/macos/app/PairingStore.swift" \
    "${root}/macos/app/PowerDiagnostics.swift" \
    "${root}/macos/app/PowerDiagnosticsTests.swift" \
    "${root}/macos/app/PowerHistory.swift" \
    "${root}/macos/app/PowerHistoryTests.swift" \
    "${root}/tests/macos/power/main.swift" -o "${output}/power-tests"
"${output}/power-tests"
xcrun swiftc -swift-version 5 -Onone -parse-as-library \
    "${root}/macos/app/AppMetadata.swift" "${root}/macos/app/FirmwareUpdate.swift" \
    "${root}/tests/macos/firmware/Checks.swift" -o "${output}/firmware-tests"
"${output}/firmware-tests"

xcrun swiftc -swift-version 5 -Onone -parse-as-library -D FIRMWARE_RELAY_TESTS \
    "${root}/macos/app/AppMetadata.swift" "${root}/macos/app/FirmwareUpdate.swift" \
    "${root}"/macos/app/FirmwareRelay*.swift -o "${output}/relay-tests"
"${output}/relay-tests"

xcrun swiftc -swift-version 5 -Onone \
    "${root}/macos/app/DesktopUpdatePolicy.swift" \
    "${root}/tests/macos/desktop/main.swift" -o "${output}/desktop-tests"
"${output}/desktop-tests"
