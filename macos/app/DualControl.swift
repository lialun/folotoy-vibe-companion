import Foundation
import Darwin

/// One snapshot per send, built on Engine.work. Discovery and owner traffic
/// use different snapshots: an advertisement alone never acquires a session.
struct ControlLinks {
    let wifi: sockaddr_in?
    let bluetooth: Bool

    enum Delivery {
        case mirror
        case first(ConnectionTransport)
    }

    /// A successful UDP send or BLE enqueue is only local acceptance. A missing
    /// application acknowledgement selects the other leg on the next attempt.
    @discardableResult
    func submit(_ delivery: Delivery, lan: (sockaddr_in) -> Bool, ble: () -> Bool) -> Bool {
        switch delivery {
        case .mirror:
            let sent = wifi.map(lan) ?? false
            return (bluetooth && ble()) || sent
        case .first(.wifi):
            return (wifi.map(lan) ?? false) || (bluetooth && ble())
        case .first(.bluetooth):
            return (bluetooth && ble()) || (wifi.map(lan) ?? false)
        }
    }

    static func delivery(_ body: [String:Any], primary: ConnectionTransport, attempt: Int) -> Delivery {
        let type = body["type"] as? String ?? ""
        if type == "pc.disconnect" || type == "radio.abort" { return .mirror }
        let alternate: ConnectionTransport = primary == .wifi ? .bluetooth : .wifi
        // Legacy writes lack device-side replay protection. Retain their
        // single-path retry policy until a new owner hello negotiates it.
        let replayable = body["dualControl"] as? Int == 1 ||
            ["pair","config.get","power.get","computers.get","radio.get","firmware.result","agent.notify"].contains(type)
        return .first(replayable && attempt % 2 == 1 ? alternate : primary)
    }
}

/// Bound to a single, authenticated device owner. A quota's string 'owner'
/// remains the quota provider; control identity uses separate numeric fields.
struct DualControl: Equatable {
    let boot: UInt32
    let owner: UInt32

    init?(_ hello: [String:Any]) {
        guard hello["authorized"] as? Bool == true, hello["authChecked"] as? Bool == true,
              VoiceControl.unsigned(hello["dualControl"]) == 1,
              let boot = VoiceControl.unsigned(hello["boot"]), boot != 0,
              let owner = VoiceControl.unsigned(hello["owner"]), owner != 0 else {return nil}
        self.boot = boot
        self.owner = owner
    }

    func bind(_ body: inout [String:Any]) {
        body["dualControl"] = 1
        body["ctrlBoot"] = boot
        body["ctrlOwner"] = owner
    }

    func matches(_ body: [String:Any]) -> Bool {
        VoiceControl.unsigned(body["ctrlBoot"]) == boot && VoiceControl.unsigned(body["ctrlOwner"]) == owner
    }
}
