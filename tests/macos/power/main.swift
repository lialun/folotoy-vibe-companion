import Foundation
func check(_ value:Bool,_ message:String) {if !value {fputs("FAIL: \(message)\n",stderr);exit(1)}}
PowerDiagnosticsTests.run(check)
PowerHistoryTests.run(check)
print("Power history: deferred cadence, voice priority, reboot identity, private bounded rotation and usage counters PASS")
