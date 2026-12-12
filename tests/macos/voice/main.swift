import Foundation

func check(_ condition:Bool,_ description:String) {
    if !condition {fputs("FAIL: \(description)\n",stderr);exit(1)}
}
VoiceMergeTests.run(check)
VoiceRepairTests.run(check)
VoiceSessionTests.run(check)
VoiceFeedbackTests.run(check)
InputCommandTests.run(check)
BLEFrameTests.run(check)
// The second authenticated standby path may receive a single-byte ping.
// Match the actual firmware frame including the transport header.
var idleDecoder=BLEFrame()
let idleFrame=Data([0x56,0x2a,3,1,0,0,0,4])
if let packet=idleDecoder.accept(idleFrame), case .ping?=Packet.parse(packet) {} else {
    check(false,"BLE standby acknowledgement must feed the normal link watchdog")
}
if case .ping?=Packet.parse(Data([4])) {} else {check(false,"Wi-Fi standby acknowledgement")}
ComputerSwitchTests.run(check)
print("Production Swift voice: carrier timelines, repair, session lifecycle, explicit input and PCM ring PASS")
