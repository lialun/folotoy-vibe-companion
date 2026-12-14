import Foundation
import Combine

import CryptoKit

struct AgentID:RawRepresentable,Hashable,CaseIterable,Codable,Identifiable {
    let rawValue:String
    static let cursor=AgentID("cursor"),kimi=AgentID("kimi")
    static let antigravity=AgentID("antigravity"),codex=AgentID("codex"),claude=AgentID("claude"),opencode=AgentID("opencode"),dsh=AgentID("dsh"),zcode=AgentID("zcode"),gemini=AgentID("gemini"),qwen=AgentID("qwen")
    static let allCases:[AgentID]=[antigravity,codex,claude,opencode,dsh,cursor,kimi,zcode,gemini,qwen]
    private init(_ value:String) {rawValue=value}
    init?(rawValue:String) {
        guard Self.allCases.contains(where:{$0.rawValue==rawValue}) || rawValue.range(of:#"^x-[0-9a-f]{14}$"#,options:.regularExpression) != nil else{return nil}
        self.rawValue=rawValue
    }
    static func custom(_ source:String)->AgentID {AgentID("x-"+AgentEvent.digest(source).prefix(14))}
    var isCustom:Bool {rawValue.hasPrefix("x-")}
    init(from decoder:Decoder)throws {
        let container=try decoder.singleValueContainer(),value=try container.decode(String.self)
        guard let id=Self(rawValue:value) else {throw DecodingError.dataCorruptedError(in:container,debugDescription:"Invalid Agent identity")};self=id
    }
    func encode(to encoder:Encoder)throws {var container=encoder.singleValueContainer();try container.encode(rawValue)}
    var id:String {rawValue}
    var title:String {switch self {case .cursor:return "Cursor";case .kimi:return "Kimi Code";case .antigravity:return "Antigravity";case .codex:return "Codex";case .claude:return "Claude Code";case .opencode:return "OpenCode";case .dsh:return "DeepSeek Harness";case .zcode:return "ZCode";case .gemini:return "Gemini CLI";case .qwen:return "Qwen Code";default:return "Agent"}}
    var coverage:String {switch self {case .cursor:return "IDE · 完成 · 出错";case .kimi:return "完成 · 审批 · 出错";case .antigravity:return "IDE 和 CLI · 完成 · 出错";case .codex:return "完成 · 审批 · 支持工具 Hook 的提问";case .gemini,.zcode:return "完成 · 审批";default:return "完成 · 审批 · 提问"}}
}
enum AgentKind:String,Codable { case completed,approval,input,failed
    var title:String { switch self {case .completed:return "任务已完成";case .approval:return "等待审批";case .input:return "等待回答";case .failed:return "任务出错"} }
}
struct AgentEvent:Codable,Identifiable {
    var id=UUID().uuidString.lowercased()
    let agent:AgentID,kind:AgentKind,session:String,key:String,project:String
    var created=Date().timeIntervalSince1970
    var name:String?
    var displayTitle:String {name ?? agent.title}
    static func digest(_ text:String)->String { SHA256.hash(data:Data(text.utf8)).map{String(format:"%02x",$0)}.joined() }
    // Never forward prompts, responses, tool input or transcripts. Keep only identities.
    static func parse(agent:AgentID,event:String="",payload:[String:Any])->AgentEvent? {
        let p=payload
        if ["parent_session_id","parentSessionID","parent_agent_id"].contains(where:{(p[$0] as? String)?.isEmpty==false}) || p["is_subagent"] as? Bool==true { return nil }
        // Codex attaches these fields to child hooks, including PermissionRequest.
        if agent == .codex, ["agent_id","agent_type","parent_thread_id"].contains(where:{(p[$0] as? String)?.isEmpty == false}) { return nil }
        let name=event.isEmpty ? (p["hook_event_name"] as? String ?? p["hookEventName"] as? String ?? "") : event
        let kind:AgentKind
        if agent == .cursor {
            guard name=="stop",p["subagent_type"]==nil,let status=p["status"] as? String else{return nil}
            if status=="completed" {kind = .completed} else if status=="error" {kind = .failed} else {return nil}
        } else if agent == .kimi {
            switch name {
            case "PermissionRequest":kind = .approval
            case "StopFailure":kind = .failed
            case "Stop":
                guard p["stop_hook_active"] as? Bool != true else{return nil}
                let reason=(p["finish_reason"] as? String ?? "stop").lowercased()
                if ["aborted","abort","cancelled","canceled","interrupted"].contains(reason) {return nil}
                kind = ["error","length","max_tokens","max_steps","budget_exceeded"].contains(reason) ? .failed:.completed
            default:return nil
            }
        } else if agent == .antigravity {
            guard name == "Stop", let result = antigravityStop(p) else { return nil }
            kind = result
        } else {
            switch name {
            case "Stop","AfterAgent","completed":
                guard agent != .codex || (name == "Stop" && CodexRollout.isUserCompletion(p)) else { return nil }
                kind = .completed
            case "PermissionRequest","approval":
                guard agent != .codex || CodexApproval.needsUser(p) else { return nil }
                kind = .approval
            case "input":kind = .input
            case "failed","StopFailure":kind = .failed
            case "PreToolUse":
                let tool=p["tool_name"] as? String ?? ""
                let questions=["AskUserQuestion","ExitPlanMode","request_user_input","request_user_input_async","ask_user_question","exit_plan_mode"]
                guard questions.contains(tool) else { return nil };kind = .input
            case "Notification":
                let notification=p["notification_type"] as? String ?? ""
                if agent == .gemini,notification=="ToolPermission" { kind = .approval }
                else if agent == .claude,["elicitation_dialog","elicitation_url_dialog"].contains(notification) { kind = .input }
                else { return nil }
            default:return nil
            }
        }
        let conversation = agent == .cursor ? p["conversation_id"] as? String : agent == .antigravity ? (p["conversationId"] as? String ?? p["conversation_id"] as? String) : nil
        let reportedSession = p["session_id"] as? String ?? p["sessionId"] as? String ?? p["session"] as? String
        let session = String((conversation ?? reportedSession ?? "unknown").prefix(200))
        let turn=p["turn_id"] as? String ?? p["turnId"] as? String ?? p["generation_id"] as? String ?? ""
        let request=p["request_id"] as? String ?? p["tool_use_id"] as? String ?? ""
        let cwd=p["cwd"] as? String ?? ""
        let project=String(URL(fileURLWithPath:cwd).lastPathComponent.filter{!$0.isNewline}.prefix(48))
        // The short dedupe window also works for Agents which do not expose turn IDs.
        let identity = agent == .codex && kind == .completed ? "" : request
        let key=digest([agent.rawValue,session,kind.rawValue,turn,identity].joined(separator:"|"))
        return AgentEvent(agent:agent,kind:kind,session:session,key:key,project:project)
    }
    private static func antigravityStop(_ payload: [String: Any]) -> AgentKind? {
        let conversation=payload["conversationId"] as? String ?? payload["conversation_id"] as? String
        if payload["isSubagent"] as? Bool == true {return nil}
        for key in ["parentConversationId","parent_conversation_id"] {
            if let parent=payload[key] as? String,!parent.isEmpty {return nil}
        }
        for key in ["rootConversationId","root_conversation_id"] {
            if let root=payload[key] as? String,!root.isEmpty,root != conversation {return nil}
        }
        guard (payload["fullyIdle"] as? Bool ?? payload["fully_idle"] as? Bool)==true else{return nil}
        let reason = payload["terminationReason"] as? String ?? payload["termination_reason"] as? String
        switch reason?.uppercased() {
        case "ERROR", "MAX_INVOCATIONS", "MAX_FORCED_INVOCATIONS", "MAX_TOKEN_BUDGET_EXCEEDED", "MAX_STEPS_EXCEEDED":
            return .failed
        case "NO_TOOL_CALL", "MODEL_STOP":
            let idle = payload["fullyIdle"] as? Bool ?? payload["fully_idle"] as? Bool
            return idle == true ? .completed : nil
        default:
            return nil
        }
    }
    var valid:Bool { UUID(uuidString:id) != nil && session.utf8.count<=800 && key.count==64 && project.count<=48 && created.isFinite && (name.map{AgentQuotaSample.ascii($0,32)} ?? !agent.isCustom) }
    var deviceBody:[String:Any] {
        let source = [.antigravity,.cursor,.kimi].contains(agent) ? AgentID.custom(agent.rawValue) : agent
        return ["agent":source.rawValue,"kind":kind.rawValue,"name":displayTitle]
    }
}

struct AgentInstallNotice:Identifiable {
    let id=UUID()
    let agent:AgentID
    var title:String { [.dsh,.kimi].contains(agent) ? "插件已准备，请完成 Agent 内安装" : agent.title+" 集成已安装" }
    var instructions:String {
        switch agent {
        case .codex:
            return "在 Codex 内审核并信任新 Hook 后，开始一轮新对话。\n\n终端版：输入 /hooks，查看并信任 Vibe 伴侣 Hook。\n桌面版：进入“设置 → Hooks”，查看并信任 Vibe 伴侣 Hook。"
        case .kimi:
            return "插件已准备，还需在 Kimi Code 对话中执行：\n\n\(AgentNativeIntegration.kimiInstallCommand)\n\n确认本地插件来源后，执行 /reload 或开启新会话。安装路径直接粘贴，不要额外加引号。更新插件后重新安装同一目录；仅准备文件不代表已经安装。\n\n卸载时在 /plugins 中禁用或移除 Vibe 伴侣；伴侣检测到卸载后停止查询并清除额度。请使用支持原生 Hooks 的新版 Kimi Code。"

        case .cursor:
            return "已配置 Cursor 的原生 stop Hook。请重新打开会话；完成与出错会提醒，取消和普通编辑不会提醒。\n\n额度复用 Cursor 桌面端已有登录。新版加密凭据可能需要你手动点击“刷新额度”，并在 macOS 钥匙串提示中确认。后台不会弹出授权窗口。"
        case .dsh:
            return "桌面版还需要手动添加插件：\n\n1. 点击“复制插件路径”。\n2. 在 DSH 中进入“插件 → 添加插件”。\n3. 粘贴路径并安装，按 DSH 提示确认或启用插件。\n\n终端版安装结果请查看下方提示。"
        default:
            return "请重新打开或重新加载 \(agent.title) 会话，使新集成生效。\n\n如果 Agent 显示 Hook 或插件的启用、信任或权限确认，请先查看内容，再在 Agent 内确认。"
        }
    }
}

// Main-queue owner. Bounded, ephemeral; no transcript polling or extra keepalive.
final class AgentCenter:ObservableObject {
    @Published var integrations:[AgentIntegration]=[]
    @Published var recent:[AgentEvent]=[]
    @Published var message=""
    @Published var busy=false
    @Published var installationNotice:AgentInstallNotice?
    @Published var dshPathCopied=false
    @Published private(set) var antigravityQuotas: [AntigravityQuota.Source: AntigravityQuota.Snapshot] = [:]
    private var antigravityDeviceQuotas: [AgentQuotaSample] = []
    @Published var enabled=UserDefaults.standard.object(forKey:"agentAlertsEnabled") as? Bool ?? true {
        didSet { if !preview { UserDefaults.standard.set(enabled,forKey:"agentAlertsEnabled") } }
    }
    let quota=AgentQuotaCenter()
    @Published var quotaSamples:[AgentQuotaSample]=[]
    @Published var nativeQuotaIssues:[AgentID:String]=[:]
    @Published var nativeQuotaBusy:Set<AgentID>=[]
    var deliverQuota:(([AgentQuotaSample])->Void)?
    private let preview:Bool
    private var receiver:AgentReceiver?
    private var seen:[String:TimeInterval]=[:]
    private var completedCodexTurns = [String]()
    private var scans=0
    private var nativeStatusSignature=""
    private var nativeCheckInFlight=false
    var deliver:((AgentEvent)->Void)?
    init(preview:Bool=false) {
        self.preview=preview
        if preview { integrations=AgentID.allCases.map{AgentIntegration(agent:$0,executable:nil,application:nil,installed:false)};return }
        quota.onIntegrationCheck={ [weak self] in self?.checkNativeInstallation() }
        quota.onNativeState={ [weak self] issues,busy in self?.nativeQuotaIssues=issues;self?.nativeQuotaBusy=busy }
        quota.onChange={ [weak self] samples in self?.quotaSamples=samples;self?.publishQuotas() }
        quota.onAntigravityChange={ [weak self] snapshots in
            guard let self else{return}
            self.antigravityQuotas=snapshots
            self.antigravityDeviceQuotas=AntigravityQuota.deviceSamples(snapshots)
            self.publishQuotas()
        }
        do {
            let r=AgentReceiver()
            try r.start(center:self)
            receiver=r
            quota.onRefreshRequest={ AgentBridge.requestQuotaRefresh(at:$0) }
            AgentBridge.requestQuotaRefresh()
        }
        catch { message="通知接收未启动："+error.localizedDescription }
        refresh()
    }
    func refresh() {
        guard !busy else { return };busy=true;scans+=1;let scan=scans
        DispatchQueue.global(qos:.utility).async { [self] in
            let rows=AgentInstaller.detect(),signature=AgentNativeIntegration.configurationSignature()
            DispatchQueue.main.async { [weak self] in guard let self=self,self.scans==scan else { return };self.nativeStatusSignature=signature;self.integrations=rows;self.quota.configure(rows);self.busy=false }
        }
    }
    private func checkNativeInstallation() {
        guard !busy,!nativeCheckInFlight else{return};nativeCheckInFlight=true
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let signature=AgentNativeIntegration.configurationSignature()
            DispatchQueue.main.async { [weak self] in
                guard let self else{return};self.nativeCheckInFlight=false
                guard !self.quota.isSuspended,!self.busy,signature != self.nativeStatusSignature else{return}
                self.refresh()
            }
        }
    }
    private func publishQuotas() {
        let now = Date()
        let live = (quotaSamples + antigravityDeviceQuotas).filter { !$0.live(at: now).isEmpty }
        deliverQuota?(Array(live.sorted { $0.captured > $1.captured }.prefix(7)))
    }
    @discardableResult func accept(_ event:AgentEvent,now:TimeInterval=Date().timeIntervalSince1970)->AgentReceipt {
        guard event.valid,abs(now-event.created)<15 else { return .rejected }
        // A Stop retry can arrive well outside the short interaction window.
        let codexStop = event.agent == .codex && event.kind == .completed
        if codexStop && completedCodexTurns.contains(event.key) { return .duplicate }
        seen=seen.filter{let age=now-$0.value;return age>=0 && age<3}
        guard seen[event.key]==nil else { return .duplicate }
        // One interaction can emit both question and permission callbacks.
        // Keep the first immediately; do not delay or extend its one-second window.
        // Missing identities must not combine unrelated sessions.
        let group = event.session.isEmpty || event.session=="unknown" ? nil
            : "session:"+AgentEvent.digest(event.agent.rawValue+"|"+event.session)
        let suppressed=group.flatMap{seen[$0]}.map{now-$0<1} ?? false
        seen[event.key]=now // Also suppress retries of a discarded overlapping callback.
        if let group=group,!suppressed { seen[group]=now }
        if seen.count>128 {
            seen=Dictionary(uniqueKeysWithValues:seen.sorted{$0.value>$1.value}.prefix(128).map{($0.key,$0.value)})
        }
        guard !suppressed else { return .suppressed }
        if codexStop {
            completedCodexTurns.append(event.key)
            if completedCodexTurns.count > 128 { completedCodexTurns.removeFirst() }
        }
        recent.insert(event,at:0);recent=Array(recent.prefix(12))
        guard enabled else { return .alertsDisabled }
        deliver?(event)
        return .accepted
    }
    func change(_ row:AgentIntegration,install:Bool) {
        guard !busy else { return };busy=true;message=""
        DispatchQueue.global(qos:.utility).async { [self] in
            let result:Result<String,Error>=Result { try AgentInstaller.change(row,install:install) }
            DispatchQueue.main.async { [weak self] in
                guard let self=self else { return };self.busy=false
                switch result {
                case .success(let text):
                    self.message=text
                    if install { self.installationNotice=AgentInstallNotice(agent:row.agent) }
                case .failure(let error):self.message=error.localizedDescription
                }
                self.refresh()
            }
        }
    }
    func refreshNativeQuota(_ agent:AgentID) {quota.refreshNative(agent,interactive:true)}
    func test() {
        guard enabled else { message="请先开启设备提醒";return }
        let e=AgentEvent(agent:.codex,kind:.completed,session:"test",key:UUID().uuidString.replacingOccurrences(of:"-",with:"").padding(toLength:64,withPad:"0",startingAt:0),project:"测试通知")
        deliver?(e)
    }
}
