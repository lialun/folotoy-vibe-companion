import Foundation

/// Product status is derived from device/session facts. Transport retry text is
/// diagnostic information, not evidence that the device is online or broken.
enum ConnectionPhase { case searching,offline,available,connecting,confirmation,switching,occupied,paused,connected,recording }
struct ConnectionPresentation {
    var phase:ConnectionPhase
    var title:String
    var detail:String
    var badge:String {
        switch phase {
        case .connected:return "设备在线"
        case .recording:return "正在输入"
        case .offline:return "等待上线"
        case .occupied:return "其他电脑使用中"
        case .confirmation:return "等待确认"
        case .switching:return "正在切换"
        case .paused:return "已断开"
        default:return "等待连接"
        }
    }
    static func resolve(selected:Bool,available:Bool,hasDevices:Bool,connected:Bool,recording:Bool,
                        paused:Bool,occupied:Bool,requesting:Bool,confirmation:Bool,switching:Bool,
                        trusted:Bool,searchAge:TimeInterval,notice:String)->Self {
        if recording {return Self(phase:.recording,title:"正在语音输入",detail:"")}
        if connected {return Self(phase:.connected,title:"已连接",detail:"")}
        if paused {
            let manual=notice.isEmpty || notice=="已断开" || notice=="已取消连接"
            return Self(phase:.paused,title:"已断开",detail:manual ? "点击重新连接，恢复自动连接。":notice)
        }
        if switching {return Self(phase:.switching,title:"正在切换电脑…",detail:"完成后即可使用设备输入。")}
        if requesting {return Self(phase:confirmation ? .confirmation:.connecting,title:confirmation ? "等待设备确认":"正在连接设备…",detail:confirmation ? "请在设备上确认这台电脑。":"正在联系设备，请稍候。")}
        if !available && (selected || !hasDevices) {
            if searchAge<8 {return Self(phase:.searching,title:"正在查找设备…",detail:"通过蓝牙和局域网查找。")}
            return Self(phase:.offline,title:selected ? "等待设备上线":"未发现设备",detail:"请开启设备，通过蓝牙或同一 Wi-Fi 连接。发现后会自动连接。")
        }
        if occupied {return Self(phase:.occupied,title:"设备正在其他电脑上使用",detail:"可切到本机，或等待设备空闲后自动连接。")}
        if !selected {return Self(phase:.available,title:"请选择设备",detail:"")}
        if !trusted {return Self(phase:.available,title:"设备已发现",detail:"点击连接，并在设备上确认。")}
        return Self(phase:.connecting,title:"等待连接",detail:notice.isEmpty ? "会自动重连，也可以点击重新连接。":notice)
    }
}
