import SwiftUI
import AppKit

private struct MethodIcon:View {
    let url:URL
    let size:CGFloat
    var body:some View {
        Image(nsImage:NSWorkspace.shared.icon(forFile:url.path))
            .resizable().frame(width:size,height:size).accessibilityHidden(true)
    }
}

// Keep the key labels and explanation readable even when selection is blocked.
private struct VoiceChoiceStyle:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct ShortcutSettingsView:View {
    @ObservedObject var model:AppModel
    @State private var editing=false
    var body:some View {
        let options=model.voiceOptions
        let selected=options.first(where:{$0.selected})
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label("本机快捷键",systemImage:"keyboard").font(.system(size:15,weight:.semibold))
                Spacer()
                Button {model.refreshVoiceSettings()} label: {
                    Label(model.scanningVoice ? "检测中…" : "重新检测",systemImage:"arrow.clockwise")
                }.disabled(model.scanningVoice)
            }.buttonStyle(.plain).foregroundStyle(Palette.accent)
            if !options.isEmpty {
                HStack(alignment:.top,spacing:12) {
                    ForEach(options) { option in
                        choice(option)
                    }
                }
            }
            manualRow
            if model.scanningVoice {
                Text("正在读取输入法设置…").foregroundStyle(Palette.muted)
            } else if let selected {
                if let step=selected.nextStep(connected:model.state.connected,audio:model.state.audio) {
                    Label(step,systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                } else if model.state.permission {
                    Label("按住设备上键，通过"+selected.method.name+"输入语音，松开结束。",systemImage:"hand.tap")
                        .foregroundStyle(Palette.muted)
                }
            } else if model.manualVoiceActive {
                if let conflict=model.manualVoiceConflict(model.shortcut) {
                    Label(conflict,systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                }
            } else if options.filter({VoiceSettings.same($0.settings.hold,model.shortcut)}).count>1 {
                Label("两个输入法使用同一组合。请在下方打开其中一个的设置，更换长按快捷键。",systemImage:"exclamationmark.triangle")
                    .foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            } else {
                Text("当前按键 "+Shortcut.displayKeys(model.shortcut).joined(separator:" + ")+" 未匹配，请重新选择输入法或手动录入。")
                    .foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            }
            if !model.state.permission {permissionPrompt}
            if Shortcut.hasElevatedConflictRisk(model.shortcut) {
                Label(Shortcut.guidance(model.shortcut),systemImage:"exclamationmark.triangle")
                    .font(.system(size:11)).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            }
        }.font(.system(size:12))
        .sheet(isPresented:$editing) {
            ShortcutRecorderSheet(original:model.manualVoiceActive ? model.shortcut : "",conflict:model.manualVoiceConflict,save:model.useManualVoice)
                .onAppear{model.onShortcutRecording?(true)}.onDisappear{model.onShortcutRecording?(false)}
        }
    }

    private var permissionPrompt:some View {
        HStack(spacing:12) {
            Image(systemName:"hand.raised.fill").font(.system(size:19)).foregroundStyle(.orange)
                .accessibilityHidden(true)
            VStack(alignment:.leading,spacing:4) {
                Text("开启辅助功能，才能用设备触发语音输入和回车")
                    .font(.system(size:13,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
                Text(model.permissionHelp ?? "在系统设置里打开「Vibe 伴侣」的开关，返回后自动检测。")
                    .font(.system(size:11)).foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            Button {model.requestKeyboardPermission()} label: {
                Label(model.permissionChecking ? "正在检测…" : "前往授权",systemImage:"arrow.up.forward.square")
                    .font(.system(size:13,weight:.semibold)).foregroundStyle(Palette.background)
                    .padding(.horizontal,16).frame(height:34)
                    .background(Palette.accent,in:RoundedRectangle(cornerRadius:8))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).fixedSize().disabled(model.permissionChecking)
        }.padding(14).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.orange.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.orange.opacity(0.32)))
    }

    private var manualRow:some View {
        let active=model.manualVoiceActive
        let saved=model.manualVoiceKey
        return HStack(spacing:10) {
            Label("其他输入法",systemImage:"keyboard").fontWeight(.medium)
            if let saved {
                ViewThatFits(in:.horizontal) {
                    ShortcutKeycaps(spec:saved).fixedSize()
                    Text(Shortcut.displayKeys(saved).joined(separator:" + ")).font(.system(size:11))
                }
            }
            Spacer(minLength:0)
            if active {
                Label("当前使用",systemImage:"checkmark.circle.fill")
                    .font(.system(size:11)).foregroundStyle(Palette.accent)
            } else if let saved {
                Button("使用此输入法") {
                    if !model.useManualVoice(saved) {editing=true}
                }.accessibilityLabel("使用其他输入法")
            }
            Button(saved==nil ? "录入并使用" : "更改快捷键") {editing=true}
                .accessibilityLabel("录入其他输入法快捷键")
        }.buttonStyle(.bordered).controlSize(.small).disabled(model.state.recording || model.scanningVoice)
            .padding(.horizontal,14).frame(minHeight:46)
            .background(active ? Palette.accent.opacity(0.09) : Palette.background.opacity(0.52),in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).stroke(active ? Palette.accent.opacity(0.8) : Palette.line))
    }

    private func choice(_ option:VoiceOption)->some View {
        let selected=option.selected
        return Button {model.useVoiceMethod(option.method)} label: {
            VStack(alignment:.leading,spacing:12) {
                HStack(spacing:7) {
                    MethodIcon(url:option.app,size:26)
                    Text(option.method.name).font(.system(size:13,weight:.semibold))
                    Spacer(minLength:2)
                    if selected {
                        Label("当前使用",systemImage:"checkmark.circle.fill")
                            .font(.system(size:11,weight:.medium)).foregroundStyle(Palette.accent)
                    } else if option.issue == nil {
                        Text("使用此输入法").font(.system(size:11,weight:.medium))
                            .padding(.horizontal,10).padding(.vertical,5)
                            .foregroundStyle(Palette.accent).background(Palette.accent.opacity(0.10),in:Capsule())
                    } else {
                        Text(option.issue?.contains("冲突")==true ? "按键冲突" : "待核对").font(.system(size:11)).foregroundStyle(.orange)
                    }
                }
                if let key=option.settings.hold {
                    ViewThatFits(in:.horizontal) {
                        ShortcutKeycaps(spec:key).fixedSize()
                        Text(Shortcut.displayKeys(key).joined(separator:" + ")).font(.system(size:11))
                    }.frame(minHeight:28)
                } else {
                    Text("未读取到快捷键").foregroundStyle(Palette.muted).frame(minHeight:28)
                }
            }.padding(14).frame(maxWidth:.infinity,alignment:.leading)
                .background(selected ? Palette.accent.opacity(0.09) : Palette.background.opacity(0.52),in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(selected ? Palette.accent.opacity(0.8) : Palette.line,lineWidth:1))
                .contentShape(Rectangle())
        }.buttonStyle(VoiceChoiceStyle())
            .disabled(selected || option.issue != nil || model.scanningVoice || model.state.recording)
            .accessibilityLabel(option.method.name+"，"+(selected ? "当前使用" : option.issue ?? "使用此输入法"))
            .accessibilityValue(option.settings.hold.map {Shortcut.displayKeys($0).joined(separator:" + ")} ?? "未知")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct InputMethodSettingsView:View {
    @ObservedObject var model:AppModel
    @State private var error=""
    var body:some View {
        let options=model.voiceOptions
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label("语音通道",systemImage:"waveform").font(.system(size:15,weight:.semibold)).foregroundStyle(Palette.accent)
                Spacer()
                if !options.isEmpty {
                    Text("已检测到 \(options.count) 款输入法").foregroundStyle(Palette.muted)
                }
            }
            if model.manualVoiceActive || options.isEmpty {
                VStack(alignment:.leading,spacing:5) {
                    Label("其他输入法 · 手动核对",systemImage:"keyboard").fontWeight(.medium)
                    Text("请在输入法的语音设置中选择 BlackHole 2ch，开启按住说话，并将快捷键设为 "+Shortcut.displayKeys(model.shortcut).joined(separator:" + ")+"。若不支持全局唤起，请先切换到该输入法。")
                        .foregroundStyle(Palette.muted).fixedSize(horizontal:false,vertical:true)
                }
            }
            if !options.isEmpty {
                Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:10) {
                    GridRow {
                        Text("输入法")
                        Text("长按语音")
                        Text("麦克风")
                        Text("全局唤起")
                        Color.clear.frame(width:1,height:1)
                    }.font(.system(size:11)).foregroundStyle(Palette.muted)
                    ForEach(options) { option in
                        Divider().overlay(Palette.line).gridCellUnsizedAxes(.horizontal)
                        GridRow {
                            HStack(spacing:6) {
                                MethodIcon(url:option.app,size:22)
                                VStack(alignment:.leading,spacing:3) {
                                    Text(option.method.name).fontWeight(.medium)
                                    Text(option.selected ? "已匹配" : option.configured ? "配置正常" : "待检查")
                                        .font(.system(size:10)).foregroundStyle(option.selected ? Palette.accent : Palette.muted)
                                }
                            }.frame(maxWidth:.infinity,alignment:.leading)
                            VStack(alignment:.leading,spacing:3) {
                                check(option.method.voiceMode,ok:option.issue==nil)
                                Text(option.settings.hold.map {Shortcut.displayKeys($0).joined(separator:" ")} ?? "未读取")
                                    .font(.system(size:11)).foregroundStyle(Palette.muted)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                            check(option.correctMicrophone ? "BlackHole 2ch" : option.settings.microphone==nil ? "待核对" : "其他麦克风",ok:option.correctMicrophone)
                                .frame(maxWidth:.infinity,alignment:.leading)
                            check(option.settings.global==true ? "已开启" : option.settings.global==false ? "已关闭" : "待核对",ok:option.settings.global==true)
                                .frame(minWidth:66,alignment:.leading)
                            Button("打开设置") {open(option.method,option.app)}
                                .buttonStyle(.bordered).controlSize(.small)
                                .accessibilityLabel("打开"+option.method.name+"设置")
                        }
                        if !option.configured {
                            Text(guidance(option)).font(.system(size:11)).foregroundStyle(.orange)
                                .fixedSize(horizontal:false,vertical:true).gridCellUnsizedAxes(.horizontal)
                        }
                    }
                }
            }
            if !error.isEmpty {Text(error).foregroundStyle(.orange)}
        }.font(.system(size:12))
    }

    private func check(_ title:String,ok:Bool)->some View {
        HStack(spacing:5) {
            Image(systemName:ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? Palette.accent : Color.orange).accessibilityLabel(ok ? "正常" : "请检查")
            Text(title)
        }
    }

    private func guidance(_ option:VoiceOption)->String {
        var actions=[String]()
        if let issue=option.issue {
            actions.append(issue)
        }
        if !option.correctMicrophone {actions.append("麦克风选 BlackHole 2ch")}
        if option.settings.global != true {actions.append(option.method == .weType ? "检查“快捷键全局生效”" : "检查“全局唤起语音”")}
        return option.method.name+" → 语音输入 · "+actions.joined(separator:"，")
    }
    private func open(_ method:VoiceInputMethod,_ app:URL) {
        let settings=method.settingsURL(in:app)
        let fallback="请从"+method.name+"菜单打开语音设置。"
        guard FileManager.default.fileExists(atPath:settings.path) else {error=fallback;return}
        error=""
        let configuration=NSWorkspace.OpenConfiguration()
        configuration.arguments=method.arguments
        NSWorkspace.shared.openApplication(at:settings,configuration:configuration) { _,failure in
            if failure != nil { DispatchQueue.main.async { error=fallback } }
        }
    }
}

struct ShortcutKeycaps:View {
    let spec:String
    var sideSpecific=true
    private var labels:[String] {Shortcut.displayKeys(spec).map{sideSpecific ? $0:$0.replacingOccurrences(of:"左 ",with:"").replacingOccurrences(of:"右 ",with:"")}}
    var body:some View {
        HStack(spacing:5) {
            ForEach(Array(labels.enumerated()),id:\.offset) { _,label in
                Text(label).font(.system(size:12,weight:.medium,design:.monospaced))
                    .padding(.horizontal,9).padding(.vertical,7)
                    .background(Palette.background,in:RoundedRectangle(cornerRadius:6))
                    .overlay(RoundedRectangle(cornerRadius:6).stroke(Palette.line,lineWidth:1))
            }
        }.accessibilityElement(children:.ignore).accessibilityLabel(labels.joined(separator:" + "))
    }
}
struct ShortcutRecorderSheet:View {
    let original:String
    var computerSwitch=false
    var conflict:((String)->String?)?=nil
    let save:(String)->Bool
    @Environment(\.dismiss) private var dismiss
    @State private var candidate=""
    @State private var recording=true
    @State private var error=""
    @State private var captureGeneration=0
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            Text(computerSwitch ? "更改切换电脑快捷键":"其他输入法 · 按住说话").font(.system(size:19,weight:.semibold))
            Text(recording ? (computerSwitch ? "按下组合键，Esc 取消。" : "按下输入法已设置的长按快捷键，注意区分左右键。Esc 取消。") : computerSwitch ? "在想使用的电脑上按此快捷键。":"保存后，请在输入法中手动设置相同组合。")
                .font(.system(size:12)).foregroundStyle(Palette.muted)
            ZStack {
                RoundedRectangle(cornerRadius:10).fill(Palette.background)
                RoundedRectangle(cornerRadius:10).stroke(recording ? Palette.accent : Palette.line,lineWidth:2)
                if recording {
                    Label("正在等待按键…",systemImage:"keyboard").foregroundStyle(Palette.accent)
                } else { ShortcutKeycaps(spec:candidate,sideSpecific:!computerSwitch) }
                if recording {
                    ShortcutCaptureView(capture:{ value in
                        if computerSwitch {
                            guard let binding=ComputerSwitchBinding.parse(value) else {error="请使用 Control 或 Command 加字母、数字或空格。";captureGeneration+=1;return}
                            candidate=binding.spec
                        } else {candidate=value}
                        recording=false;error=""
                    },cancel:{ dismiss() },failure:{ error=$0 })
                        .frame(width:1,height:1).id(captureGeneration)
                }
            }.frame(height:80)
            if !error.isEmpty { Text(error).font(.system(size:11)).foregroundStyle(.orange) }
            if !recording && Shortcut.hasElevatedConflictRisk(candidate) {
                Text(Shortcut.guidance(candidate)).font(.system(size:11)).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                Button("恢复默认") { candidate=computerSwitch ? ComputerSwitchBinding.defaultSpec:"ctrl+option+v";recording=false;error="" }
                if !recording { Button("重新录入") { recording=true;error="" } }
                Spacer()
                Button("取消") { dismiss() }
                Button("保存快捷键") { if let message=conflict?(candidate) {error=message;return};if save(candidate) {dismiss()} else {error="快捷键无法使用，请换一个组合。"} }
                    .buttonStyle(.borderedProminent).disabled(recording || candidate==original || (try? Shortcut.resolve(candidate)) == nil)
            }.controlSize(.small)
        }.padding(24).frame(width:510).background(Palette.surface).foregroundStyle(Palette.text).tint(Palette.accent).preferredColorScheme(.dark)
    }
}
private struct ShortcutCaptureView:NSViewRepresentable {
    let capture:(String)->Void
    let cancel:()->Void
    let failure:(String)->Void
    func makeNSView(context:Context)->CaptureView {
        let view=CaptureView();view.capture=capture;view.cancel=cancel;view.failure=failure;return view
    }
    func updateNSView(_ view:CaptureView,context:Context) {}
    final class CaptureView:NSView {
        var capture:((String)->Void)?,cancel:(()->Void)?,failure:((String)->Void)?
        private var held=Set<CGKeyCode>(),peak=[CGKeyCode](),completed=false
        override var acceptsFirstResponder:Bool { true }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in guard let self=self else { return };self.window?.makeFirstResponder(self) }
        }
        override func performKeyEquivalent(with event:NSEvent)->Bool {
            guard window?.firstResponder === self,event.type == .keyDown else { return false }
            keyDown(with:event);return true
        }
        override func flagsChanged(with event:NSEvent) {
            guard !completed,Shortcut.modifiers[event.keyCode] != nil else { return }
            let mask=Shortcut.modifiers[event.keyCode]!
            let side=mask & 0xffff
            let down=event.modifierFlags.rawValue & UInt(side == 0 ? mask : side) != 0
            if down { held.insert(event.keyCode);peak=held.sorted() }
            else {
                held.remove(event.keyCode)
                if held.isEmpty && !peak.isEmpty { finish(peak) }
            }
        }
        override func keyDown(with event:NSEvent) {
            guard !completed,!event.isARepeat else { return }
            if event.keyCode==53 { completed=true;cancel?();return }
            guard Shortcut.codes.values.contains(event.keyCode),Shortcut.modifiers[event.keyCode]==nil else {
                peak=[];failure?("暂不支持这个按键，请使用字母、数字、空格或修饰键组合。");return
            }
            finish(Shortcut.recordingModifiers(UInt64(event.modifierFlags.rawValue))+[event.keyCode])
        }
        override func keyUp(with event:NSEvent) {}
        private func finish(_ keys:[CGKeyCode]) {
            guard let value=Shortcut.recordedSpec(keys) else { failure?("无法录入此组合，请重试。");return }
            completed=true;capture?(value)
        }
    }
}

struct ComputerSwitchSettingsView:View {
    @ObservedObject var model:AppModel
    @State private var editing=false
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                VStack(alignment:.leading,spacing:7) {
                    HStack(spacing:5) {
                        Text("多台电脑 · 切到本机快捷键")
                        Image(systemName:"questionmark.circle")
                            .accessibilityLabel("切到本机快捷键说明")
                            .help("同时使用两台电脑时，在想使用的电脑上按此快捷键，即可把Vibe伴侣切换到这台电脑。\n两台电脑均需先在设备上完成首次确认。")
                    }.font(.system(size:11)).foregroundStyle(Palette.muted)
                    ShortcutKeycaps(spec:model.switchShortcut,sideSpecific:false)
                }
                Spacer()
                Button("更改快捷键") {editing=true}.buttonStyle(.bordered).controlSize(.small)
            }
            Text("在要使用的电脑上按一次，无需打开主窗口。").font(.system(size:11)).foregroundStyle(Palette.muted)
            if !model.switchShortcutError.isEmpty {
                Text(model.switchShortcutError).font(.system(size:11)).foregroundStyle(.orange)
            }
        }
        .sheet(isPresented:$editing) {
            ShortcutRecorderSheet(original:model.switchShortcut,computerSwitch:true,conflict:{ value in
                guard let binding=ComputerSwitchBinding.parse(value) else {return "无效组合"}
                let keys=[model.shortcut,model.manualVoiceKey].compactMap{$0}+model.voiceSettings.values.flatMap { [$0.hold,$0.toggle].compactMap{$0} }
                return keys.contains(where:binding.conflicts) ? "与语音输入快捷键相同，请换一个组合。":nil
            }) {model.saveSwitchShortcut($0)}
                .onAppear{model.onShortcutRecording?(true)}.onDisappear{model.onShortcutRecording?(false)}
        }
    }
}
