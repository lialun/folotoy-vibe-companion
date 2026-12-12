import SwiftUI
import AppKit
struct AgentSettingsView:View {
    @ObservedObject var center:AgentCenter
    let preview:Bool
    @State private var customSheet=false
    @State private var customCopied=false
    @State private var scope=AgentBridge.Scope.both
    @State private var preparingCustom=false
    @State private var receiverReady=false
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Toggle("设备提醒",isOn:$center.enabled).toggleStyle(.switch)
                Spacer()
                Button("测试提醒") { if !preview { center.test() } }.disabled(!center.enabled)
                Button { center.refresh() } label: { Image(systemName:"arrow.clockwise") }.disabled(center.busy).help("重新检测 Agent")
            }
            ForEach(center.integrations) { row in
                let update=row.installed && !row.quotaReady
                VStack(alignment:.leading,spacing:10) {
                    HStack {
                        VStack(alignment:.leading,spacing:5) {
                            Text(row.agent.title).font(.system(size:15,weight:.semibold))
                            Text(row.agent.coverage).font(.system(size:11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if row.agent == .dsh || row.agent == .kimi {
                            Button("准备插件") { center.dshPathCopied=false;center.change(row,install:true) }.disabled(center.busy || !row.detected || preview)
                        } else {
                            Button(update ? "更新集成" : row.installed ? "移除集成" : "安装集成") { center.change(row,install:update || !row.installed) }.disabled(center.busy || !row.detected || preview)
                        }
                    }
                    if row.installed && row.agent != .antigravity {
                        Text(row.agent == .cursor ? "额度自动刷新 · 每 5 分钟 · 复用 Cursor 已有登录" : row.agent == .kimi ? "额度自动刷新 · 每 5 分钟 · 需有效 Kimi Code 登录" : row.agent == .codex ? "额度自动刷新 · 每 5 分钟 · 需 Codex CLI 已登录 ChatGPT" : row.agent == .opencode ? "Go 额度自动刷新 · 每 5 分钟 · 需插件服务运行" : row.agent == .dsh ? "DeepSeek 余额自动刷新 · 每 5 分钟 · 需重载插件" : row.agent == .claude ? "额度随使用更新 · 暂不支持独立查询" : "额度需接入支持查询的适配器")
                            .font(.system(size:11)).foregroundStyle(.secondary)
                    }
                    if AgentAccountQuota.agents.contains(row.agent),row.installed {
                        HStack {
                            if let issue=center.nativeQuotaIssues[row.agent] {Text(issue).font(.system(size:11)).foregroundStyle(.secondary)}
                            Spacer()
                            Button(center.nativeQuotaBusy.contains(row.agent) ? "查询中…":"刷新额度") {center.refreshNativeQuota(row.agent)}
                                .buttonStyle(.borderless).font(.system(size:11)).disabled(preview || center.busy || center.nativeQuotaBusy.contains(row.agent))
                                .help(row.agent == .cursor ? "手动刷新可能需要你确认系统钥匙串访问":"读取 Agent 已有登录，不创建对话或续期登录")
                        }
                    }
                    if row.agent == .kimi,row.detected {
                        HStack {
                            Text("在 Kimi Code 的 /plugins 中安装、更新或移除此本地插件").font(.system(size:11)).foregroundStyle(.secondary)
                            Spacer()
                            Button("复制安装命令") {NSPasteboard.general.clearContents();NSPasteboard.general.setString(AgentNativeIntegration.kimiInstallCommand,forType:.string)}
                                .font(.system(size:11)).buttonStyle(.borderless).disabled(preview || !FileManager.default.fileExists(atPath:AgentNativeIntegration.kimiBundle.appendingPathComponent("kimi.plugin.json").path))
                        }
                    }
                    if let quota=center.quotaSamples.first(where:{$0.agent==row.agent}) {
                        ForEach(Array(quota.live(at:Date()).enumerated()),id:\.offset) { _,metric in
                            HStack {Text(metric.title);Spacer();Text(metric.value).monospacedDigit()}
                                .font(.system(size:12)).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing:6) {
                        Circle().fill(!row.issue.isEmpty ? Color.orange : row.installed ? Color.green : Color.gray).frame(width:5,height:5)
                        Text(row.status).font(.system(size:11))
                        Spacer()
                        if update { Button("移除集成") {center.change(row,install:false)}.buttonStyle(.borderless).font(.system(size:11)).disabled(center.busy || preview) }
                        if row.installed {
                            Button("配置说明") { center.installationNotice=AgentInstallNotice(agent:row.agent) }
                                .buttonStyle(.borderless).font(.system(size:11))
                        }
                    }
                    if !row.issue.isEmpty {Text(row.issue).font(.system(size:11)).foregroundStyle(.orange)}
                    if row.agent == .antigravity,row.detected {
                        Divider();AntigravityQuotaView(center:center,integration:row,preview:preview)
                    }
                    if row.agent == .dsh,row.detected {
                        let directory=PairingStore.directory.appendingPathComponent("agents/vibe-companion-dsh")
                        let prepared=FileManager.default.fileExists(atPath:directory.appendingPathComponent("package.json").path)
                        HStack {
                            Spacer()
                            Button(center.dshPathCopied ? "已复制路径" : "复制插件路径") {
                                let pasteboard=NSPasteboard.general
                                pasteboard.clearContents()
                                center.dshPathCopied=pasteboard.setString(directory.path,forType:.string)
                                if !center.dshPathCopied { center.message="复制失败，请重试" }
                            }.font(.system(size:11)).buttonStyle(.borderless)
                                .disabled(center.busy || !prepared || preview)
                                .help(prepared ? "复制完整目录路径，粘贴到 DSH 的本地插件安装入口" : "请先准备插件")
                            Button("显示插件") { NSWorkspace.shared.activateFileViewerSelecting([directory]) }.font(.system(size:11)).buttonStyle(.borderless)
                                .disabled(center.busy || !prepared || preview)
                            if let app=row.application { Button("打开 DSH") { NSWorkspace.shared.openApplication(at:app,configuration:NSWorkspace.OpenConfiguration()) }.font(.system(size:11)).buttonStyle(.borderless) }
                        }
                    }
                }.padding(16).background(Color.white.opacity(0.045),in:RoundedRectangle(cornerRadius:12))
            }
            Button {
                guard !preparingCustom else{return};preparingCustom=true
                DispatchQueue.global(qos:.utility).async {
                    let result=Result { () -> Bool in
                        try AgentInstaller.prepareCustomHelper()
                        return AgentReceiver.request() == .ready
                    }
                    DispatchQueue.main.async {
                        preparingCustom=false
                        switch result {
                        case .success(let ready):receiverReady=ready;customCopied=false;customSheet=true
                        case .failure(let error):center.message=error.localizedDescription
                        }
                    }
                }
            } label: {
                HStack {Image(systemName:"plus.circle");Text("接入自己的 Agent");Spacer();Image(systemName:"chevron.right").font(.system(size:11))}.padding(14).contentShape(Rectangle())
            }.buttonStyle(.plain).background(Color.white.opacity(0.045),in:RoundedRectangle(cornerRadius:12)).disabled(preparingCustom || preview)
            ForEach(center.quotaSamples.filter{$0.agent.isCustom}) { quota in
                VStack(alignment:.leading,spacing:6) {
                    Text(quota.deviceName).font(.system(size:15,weight:.semibold))
                    ForEach(Array(quota.live(at:Date()).enumerated()),id:\.offset) { _,metric in
                        HStack {Text(metric.title);Spacer();Text(metric.value).monospacedDigit()}.font(.system(size:12)).foregroundStyle(.secondary)
                    }
                }.padding(16).background(Color.white.opacity(0.045),in:RoundedRectangle(cornerRadius:12))
            }
            if center.busy { ProgressView().controlSize(.small) }
            if !center.message.isEmpty { Text(center.message).font(.system(size:12)).foregroundStyle(.secondary).textSelection(.enabled) }
            if !center.recent.isEmpty {
                Divider()
                Text("最近事件").font(.system(size:12,weight:.semibold))
                ForEach(center.recent.prefix(6)) { event in
                    HStack { Text(event.displayTitle);Text(event.kind.title).foregroundStyle(.secondary);Spacer();Text(Date(timeIntervalSince1970:event.created),style:.time).monospacedDigit() }.font(.system(size:11))
                }
            }
        }.sheet(isPresented:$customSheet) {
            VStack(alignment:.leading,spacing:16) {
                HStack {
                    Text("接入自己的 Agent").font(.system(size:20,weight:.semibold))
                    Spacer()
                    if receiverReady {
                        Label("本机接收器已响应",systemImage:"checkmark.circle").foregroundStyle(.secondary)
                    } else {
                        Label("本机接收器未就绪，请重启伴侣并重新打开",systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                    }
                }
                Picker("接入内容",selection:$scope) {
                    ForEach(AgentBridge.Scope.allCases,id:\.self) { option in Text(option.rawValue).tag(option) }
                }.pickerStyle(.segmented).onChange(of:scope) { _ in customCopied=false }
                Text("将提示词交给能在这台 Mac 上执行命令的编程 Agent，并说明要接入的产品和版本。")
                    .font(.system(size:13)).foregroundStyle(.secondary)
                ScrollView {Text(AgentBridge.prompt(for:scope)).font(.system(size:12)).lineSpacing(5).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).padding(16)}
                    .id(scope).frame(height:390).background(Color.black.opacity(0.15),in:RoundedRectangle(cornerRadius:10))
                HStack {
                    Button("查看接入文件") {
                        NSWorkspace.shared.activateFileViewerSelecting([AgentInstaller.helper.deletingLastPathComponent().appendingPathComponent(AgentInstaller.clientDirectory)])
                    }
                    Spacer()
                    Button("关闭") {customSheet=false}
                    Button(customCopied ? "已复制" : "复制提示词") {
                        NSPasteboard.general.clearContents()
                        customCopied=NSPasteboard.general.setString(AgentBridge.prompt(for:scope),forType:.string)
                    }.buttonStyle(.borderedProminent)
                }
            }.padding(28).frame(width:760).background(Palette.surface).foregroundStyle(Palette.text).tint(Palette.accent).preferredColorScheme(.dark)
        }.sheet(item:$center.installationNotice) { notice in
            VStack(alignment:.leading,spacing:20) {
                Text(notice.title).font(.system(size:19,weight:.semibold))
                Text(notice.instructions).font(.system(size:13)).lineSpacing(6)
                    .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                HStack {
                    Spacer()
                    Button("知道了") { center.installationNotice=nil }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }.padding(28).frame(width:620,alignment:.leading)
                .background(Palette.surface).foregroundStyle(Palette.text).tint(Palette.accent).preferredColorScheme(.dark)
        }
    }
}

private struct AntigravityQuotaView: View {
    @ObservedObject var center: AgentCenter
    let integration: AgentIntegration
    let preview: Bool

    var body: some View {
        let ide = integration.application
        let sections = AntigravityQuota.display(center.antigravityQuotas)
        VStack(alignment: .leading, spacing: 10) {
                if !sections.isEmpty { Text("账号额度").fontWeight(.semibold) }

                ForEach(sections) { section in
                    let snapshot = section.snapshot
                    HStack {
                        if sections.count > 1 { Text(section.title).fontWeight(.semibold) }
                        if let account = snapshot.account {
                            Text(account).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        }
                    }
                    if section.id != sections.last?.id { Divider() }
                    HStack {
                        Text(section.sources.map(\.shortName).joined(separator: " / "))
                        Spacer()
                        Text("查询于 \(Text(snapshot.updated, style: .time))")
                    }.foregroundStyle(.secondary)
                    ForEach(snapshot.rows) { row in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(row.title).fontWeight(.semibold)
                            if let model = row.model {
                                reading("模型额度", model)
                            } else {
                                reading("5 小时", row.short)
                                reading("每周", row.weekly)
                            }
                        }
                    }
                }
                if let ide {
                    Button("打开 Antigravity IDE") { NSWorkspace.shared.openApplication(at: ide, configuration: .init()) }
                        .buttonStyle(.borderless).disabled(preview)
                }
        }.font(.system(size: 12))
    }

    private func reading(_ title: String, _ reading: AntigravityQuota.Reading?) -> some View {
        HStack {
            Text(title)
            Spacer()
            if let fraction = reading?.fraction {
                Text(fraction, format: .percent.precision(.fractionLength(0...1))).monospacedDigit()
            } else {
                Text("额度不可用")
            }
            if let reset = reading?.reset {
                Text("重置于 \(reset.formatted(date: .abbreviated, time: .shortened))")
            }
        }.foregroundStyle(.secondary)
    }

}
