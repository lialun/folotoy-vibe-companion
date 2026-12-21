import SwiftUI
import AppKit

struct DeviceConnectionView:View {
    @ObservedObject var model:AppModel
    @State private var switching:String?
    @State private var confirmSwitch=false
    @State private var confirmUnpair=false
    private func actionTitle(for device:DiscoveredDevice)->String {
        guard device.hasWiFi || device.hasBLE else{return "离线"}
        guard device.id==model.state.device else{return "连接"}
        if model.state.connected {return "已连接"}
        if model.state.phase == .switching {return "切换中"}
        if model.state.connectionRequestActive {return model.state.waitingForConfirmation ? "待确认":"连接中"}
        return model.state.canSwitch ? "切到本机":"连接"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:10) {
                BrandMark(size:34)
                VStack(alignment:.leading,spacing:3) {
                    Text(model.state.connected && !model.state.device.isEmpty ? "FoloToy · "+model.state.device.suffix(4).uppercased() : model.state.message)
                        .font(.system(size:14,weight:.semibold))
                    if model.state.connected {
                        Text([model.state.wifiConnected ? "Wi-Fi 已连接" : "",model.state.bleConnected ? "蓝牙已连接" : ""].filter{!$0.isEmpty}.joined(separator:" · "))
                            .font(.system(size:11)).foregroundStyle(Palette.muted)
                    }
                }
                Spacer()
                Button { model.retryConnection() } label: { Label("刷新",systemImage:"arrow.clockwise") }
                    .buttonStyle(.borderless).font(.system(size:11))
                if model.state.connected {
                    Button("断开连接") { model.engine.disconnectDevice() }
                    Button("解除配对",role:.destructive) { confirmUnpair=true }
                }
            }.controlSize(.small).buttonStyle(.bordered)
            ForEach(model.state.devices.filter { !model.state.connected || $0.id != model.state.device }) { device in
                    Button {
                        if device.id != model.state.device && model.hasUnsavedDeviceEdits { switching=device.id;confirmSwitch=true }
                        else { model.selectDevice(device.id) }
                    } label: {
                        HStack(spacing:10) {
                            Image(systemName:device.id==model.state.device ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(device.id==model.state.device ? Palette.accent : Palette.muted)
                            VStack(alignment:.leading,spacing:4) {
                                Text(device.title).font(.system(size:12,weight:.medium))
                                Text(!(device.hasWiFi || device.hasBLE) ? "离线" : [device.hasWiFi ? "Wi-Fi" : "",device.hasBLE ? "蓝牙" : ""].filter{!$0.isEmpty}.joined(separator:" · ")).font(.system(size:10,design:.monospaced)).foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            Text(actionTitle(for:device))
                                .font(.system(size:11,weight:.medium)).foregroundStyle(Palette.accent)
                        }.padding(10).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                            .background(device.id==model.state.device ? Palette.accent.opacity(0.07) : Palette.background.opacity(0.4),in:RoundedRectangle(cornerRadius:8))
                    }.buttonStyle(.plain).disabled(!(device.hasWiFi || device.hasBLE) || (device.id==model.state.device && (model.state.connected || model.state.connectionRequestActive || model.state.phase == .switching)))
            }
            if !model.state.detail.isEmpty {
                Text(model.state.detail).font(.system(size:11)).foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
            }
            if !model.state.connectionNotice.isEmpty {
                Text(model.state.connectionNotice).font(.system(size:11)).foregroundStyle(Palette.accent).fixedSize(horizontal:false,vertical:true)
            }
            if !model.state.bluetoothStatus.isEmpty {
                Text(model.state.bluetoothStatus).font(.system(size:11)).foregroundStyle(Palette.muted)
            }
            if model.state.bluetoothPairingRepairRequired && model.state.devices.contains(where:{$0.id==model.state.device && $0.hasBLE}) {
                Text("在系统蓝牙中忽略 Vibe-\(model.state.device)，然后重试。")
                    .font(.system(size:11)).foregroundStyle(Palette.muted)
                HStack {
                    Button("打开蓝牙设置") { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Bluetooth")!) }
                    Button("重试蓝牙") { model.retryBluetooth() }
                }.controlSize(.small).buttonStyle(.bordered)
            }
            if model.state.connectionRequestActive {
                Button("取消连接") { model.engine.cancelConnection() }.controlSize(.small).buttonStyle(.bordered)
            }
            if model.state.paused {
                Button("重新连接") { model.selectDevice(model.state.device) }.controlSize(.small).buttonStyle(.bordered)
            }
        }.alert("切换设备？",isPresented:$confirmSwitch) {
            Button("取消",role:.cancel) { switching=nil }
            Button("切换",role:.destructive) { if let id=switching { model.selectDevice(id) };switching=nil }
        } message: { Text("当前设备未保存的修改将被丢弃。") }
            .alert("解除与这台设备的配对？",isPresented:$confirmUnpair) {
                Button("取消",role:.cancel) {}
                Button("解除配对",role:.destructive) { model.engine.unpairDevice() }
            } message: { Text("下次连接需在设备上确认。Wi-Fi 设置保留。") }
    }
}
