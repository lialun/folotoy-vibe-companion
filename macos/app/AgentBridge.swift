import Foundation
import Darwin
import os

// Public local bridge. The Agent keeps its own login and sends metadata only.
enum AgentBridge {
    static var quotaRefreshFile:URL { PairingStore.directory.appendingPathComponent("quota-refresh.json") }
    @discardableResult static func requestQuotaRefresh(at now:Date=Date(),file:URL=quotaRefreshFile)->Bool {
        do {
            let request:[String:Any]=["schema":1,"generation":UUID().uuidString.lowercased(),
                                      "requested_at_ms":Int64(now.timeIntervalSince1970*1000)]
            try AgentInstaller.privateWrite(JSONSerialization.data(withJSONObject:request),to:file,backup:false)
            return true
        } catch {
            Logger(subsystem:"io.github.vibecompanion.mac",category:"agent-bridge").notice("Local quota refresh signal unavailable")
            return false
        }
    }
    // Only constant codes and known field names may leave the helper.
    struct Issue:Error {
        let code:String,field:String
        init(_ code:String,_ field:String="") { self.code=code;self.field=field }
    }
    private static func identity(_ p:[String:Any],builtin:AgentID?=nil)throws->(AgentID,String) {
        guard AgentQuotaSample.number(p["schema"])==1 else{throw Issue("expected_1","schema")}
        guard let source=p["source"] as? String,
              source.range(of:#"^[a-z0-9][a-z0-9._-]{0,63}\z"#,options:.regularExpression) != nil else{throw Issue("invalid_source","source")}
        guard let name=p["name"] as? String,AgentQuotaSample.ascii(name,32) else{throw Issue("printable_ascii_1_32","name")}
        return (builtin ?? .custom(source),name)
    }
    private static func identifier(_ p:[String:Any],_ field:String)throws->String {
        guard let id=p[field] as? String,!id.isEmpty,id.utf8.count<=200 else{throw Issue("string_1_200_bytes",field)}
        return id
    }
    static func uuid(_ seed:String)->String {
        let h=Array(AgentEvent.digest(seed).prefix(32));return [String(h[0..<8]),String(h[8..<12]),String(h[12..<16]),String(h[16..<20]),String(h[20..<32])].joined(separator:"-")
    }
    static func notification(_ p:[String:Any],now:Date=Date())throws->AgentEvent {
        let (agent,name)=try identity(p)
        guard let kindName=p["event"] as? String,let kind=AgentKind(rawValue:kindName) else{throw Issue("unsupported_event","event")}
        let session=try identifier(p,"session_id"),occurrence=try identifier(p,"event_id")
        if let child=p["is_subagent"] {
            guard AgentQuotaSample.number(child)==nil,let flag=child as? Bool else{throw Issue("expected_boolean","is_subagent")}
            if flag {throw Issue("subagent","is_subagent")}
        }
        if let parent=p["parent_session_id"],!(parent is NSNull),(parent as? String) != "" {throw Issue("subagent","parent_session_id")}
        let key=AgentEvent.digest(agent.rawValue+"|"+session+"|"+kind.rawValue+"|"+occurrence)
        return AgentEvent(id:uuid(key),agent:agent,kind:kind,session:AgentEvent.digest(session),key:key,project:"",created:now.timeIntervalSince1970,name:name)
    }
    static func quota(_ p:[String:Any],builtin:AgentID?=nil,now:Date=Date())throws->AgentQuotaSample {
        let (agent,name)=try identity(p,builtin:builtin)
        let sample=try identifier(p,"sample_id")
        let account=p["account"] as? String ?? "local"
        guard account.utf8.count<=200,p["account"]==nil || p["account"] is String else{throw Issue("string_max_200_bytes","account")}
        guard let observed=AgentQuotaSample.number(p["observed_at"]),observed<=now.timeIntervalSince1970 else{
            throw Issue("expected_unix_seconds_not_future","observed_at")
        }
        let captured=Date(timeIntervalSince1970:observed)
        guard now.timeIntervalSince(captured)<AgentQuotaSample.lifetime else{throw Issue("expired","observed_at")}
        guard let items=p["items"] as? [[String:Any]],!items.isEmpty,items.count<=AgentQuotaSample.maxItems else{throw Issue("expected_1_32_objects","items")}
        var rows:[AgentQuotaMetric]=[]
        for (index,item) in items.enumerated() {
            let prefix="items[\(index)]."
            guard let label=item["label"] as? String,AgentQuotaSample.ascii(label,24) else{throw Issue("printable_ascii_1_24",prefix+"label")}
            let reset=AgentQuotaSample.number(item["resets_at"])
            if item["resets_at"] != nil {
                guard let reset,reset>observed,reset-observed<=366*86400 else{throw Issue("invalid_reset_seconds",prefix+"resets_at")}
            }
            if item["amount"] != nil || item["currency"] != nil {
                guard item["remaining"]==nil else{throw Issue("mixed_metrics",prefix+"remaining")}
                guard let amount=item["amount"] as? String else{throw Issue("expected_decimal_string",prefix+"amount")}
                guard let currency=item["currency"] as? String else{throw Issue("expected_currency",prefix+"currency")}
                let row=AgentQuotaMetric(label:label,kind:2,resetsAt:reset,amount:amount,currency:currency)
                guard row.valid(at:captured) else{throw Issue("invalid_amount_or_currency","items[\(index)]")}
                rows.append(row)
            } else {
                guard let remaining=AgentQuotaSample.number(item["remaining"]),(0...100).contains(remaining) else{throw Issue("number_0_100",prefix+"remaining")}
                let minutes=item["window_minutes"]==nil ? 0:AgentQuotaSample.number(item["window_minutes"])
                guard let minutes,minutes.rounded()==minutes,(0...527040).contains(minutes) else{throw Issue("integer_0_527040",prefix+"window_minutes")}
                rows.append(AgentQuotaMetric(label:label,remaining:remaining,minutes:Int(minutes),resetsAt:reset))
            }
        }
        let owner=AgentEvent.digest(agent.rawValue+"|"+account)
        let result=AgentQuotaSample(id:AgentEvent.digest(owner+"|"+sample),agent:agent,owner:owner,captured:captured,items:rows,name:name)
        guard result.valid(at:now) else{throw Issue("invalid_sample","items")}
        guard !result.live(at:now).isEmpty else{throw Issue("all_resets_passed","items")}
        return result
    }
    private static func readInput(limit:Int,requireEOF:Bool)throws->[String:Any] {
        let deadline=DispatchTime.now() + .milliseconds(800)
        var data=Data(),buffer=[UInt8](repeating:0,count:limit+1)
        while DispatchTime.now()<deadline {
            var fd=pollfd(fd:STDIN_FILENO,events:Int16(POLLIN),revents:0)
            let ready=poll(&fd,1,25)
            if ready<0{throw Issue("stdin_error")}
            if ready==0{continue}
            let count=Darwin.read(STDIN_FILENO,&buffer,buffer.count)
            if count<0{throw Issue("stdin_error")}
            if count==0 {
                guard let object=try? JSONSerialization.jsonObject(with:data) as? [String:Any] else{throw Issue("expected_json_object")}
                return object
            }
            guard data.count+count<=limit else{throw Issue("input_too_large")}
            data.append(contentsOf:buffer.prefix(count))
        }
        // Older hooks sometimes leave stdin open while waiting for our response.
        // Preserve their bounded fallback, but surface the problem during setup.
        if !requireEOF,let object=try? JSONSerialization.jsonObject(with:data) as? [String:Any] {return object}
        throw Issue("stdin_timeout")
    }
    private static func message(quota:Bool,builtin:AgentID?=nil,diagnostic:Bool=false,dryRun:Bool=false)throws->[String:Any] {
        let p=try readInput(limit:quota ? AgentReceiver.quotaMessageLimit:4096,requireEOF:diagnostic)
        // Diagnostics are strict so typos or extra private fields cannot pass setup.
        // The original quiet hooks can still supply additional vendor metadata.
        if p["test_only"] != nil && !dryRun {throw Issue("test_only")}
        if diagnostic {
            let common:Set<String>=["schema","source","name","test_only"]
            let keys=common.union(quota ? ["account","sample_id","observed_at","items"]:
                                  ["event","session_id","event_id","is_subagent","parent_session_id"])
            guard keys.isSuperset(of:p.keys) else{throw Issue("unexpected_field")}
            if let rows=p["items"] as? [[String:Any]] {
                for (i,row) in rows.enumerated() {
                    let allowed:Set<String>=["label","resets_at","remaining","window_minutes","amount","currency"]
                    guard allowed.isSuperset(of:row.keys) else{throw Issue("unexpected_field","items[\(i)]")}
                    if row["amount"] != nil && row["window_minutes"] != nil {throw Issue("mixed_metrics","items[\(i)].window_minutes")}
                }
            }
        }
        let bytes=quota ? try JSONEncoder().encode(Self.quota(p,builtin:builtin)):try JSONEncoder().encode(notification(p))
        return [quota ? "quota":"event":try JSONSerialization.jsonObject(with:bytes)]
    }
    static func run(quota:Bool,builtin:AgentID?=nil) {
        defer{print("{}")}
        guard let payload=try? message(quota:quota,builtin:builtin) else{return}
        if !AgentReceiver.forwardMessage(payload) {
            Logger(subsystem:"io.github.vibecompanion.mac",category:"agent-bridge").debug("Local Agent callback skipped; companion unavailable")
        }
    }
    static func examples(now:Date=Date())->[String:Any] {
        let base:[String:Any]=["schema":1,"test_only":true,"source":"my-agent","name":"My Agent"]
        let alert:[String:Any]=["event":"completed","session_id":"session-123","event_id":"turn-456"]
        let rows:[[String:Any]]=[["label":"Weekly","remaining":73.5,"window_minutes":10080],
                                 ["label":"Balance","amount":"12.50","currency":"USD"]]
        let quota:[String:Any]=["account":"opaque-account","sample_id":"poll-1",
                                "observed_at":Int(now.timeIntervalSince1970),"items":rows]
        return ["notify":base.merging(alert){_,v in v},"quota":base.merging(quota){_,v in v}]
    }
    private static func output(_ object:[String:Any]) {
        if let bytes=try? JSONSerialization.data(withJSONObject:object,options:.sortedKeys) {
            print(String(decoding:bytes,as:UTF8.self))
        }
    }
    static func command(_ args:[String])->Int32 {
        if args==["--check"] {
            switch AgentReceiver.request() {
            case .ready:
                output(["ok":true,"status":"reachable","schema":1,"bridge_version":5,"examples":examples()])
                return 0
            case .outdated:output(["ok":false,"code":"companion_outdated"])
            default:output(["ok":false,"code":"companion_unreachable"])
            }
            return 3
        }
        do {
            let quota=args.contains("--quota"),dryRun=args.contains("--check")
            guard quota != args.contains("--notify") else{throw Issue("invalid_arguments")}
            if args.count==1 {run(quota:quota);return 0}
            guard args.count==2,dryRun || args.contains("--receipt") else{throw Issue("invalid_arguments")}
            let payload=try message(quota:quota,diagnostic:true,dryRun:dryRun)
            if dryRun {output(["ok":true,"status":"valid"]);return 0}
            switch AgentReceiver.request(payload) {
            case .processed(let result):
                let accepted=result == .accepted || result == .alertsDisabled
                output(["ok":accepted,"status":result.rawValue,"scope":"desktop"])
                return accepted ? 0:4
            case .outdated:output(["ok":false,"code":"companion_outdated"])
            default:output(["ok":false,"code":"receipt_unknown"])
            }
            return 3
        } catch let issue as Issue {
            output(["ok":false,"code":issue.code,"field":issue.field])
        } catch {output(["ok":false,"code":"encoding_failed"])}
        return 2
    }
}

extension AgentBridge {
    enum Scope:String,CaseIterable {
        case both="提醒和额度", alerts="仅提醒", quotas="仅额度"
    }
    static func prompt(for scope:Scope)->String {
        let checks=(scope == .alerts ? ["notify"]:scope == .quotas ? ["quota"]:["notify","quota"])
        let calls=checks.map{"if ((await client.\($0)(info.examples.\($0), true)).status !== 'valid') throw Error('\($0)')"}
        var steps=[
            """
            请在本机为我使用的 Agent 实现或升级 Vibe 伴侣接入（v5，\(scope.rawValue)）。目标不明确先问产品、版本和实际运行环境。检查该版本官方接口、已启用插件和配置文件，优先复用现有集成。逐项完成，某项不支持不影响其他项。

            1. 在插件实际运行的 Mac 用户环境中自检
            helper 位于用户主目录下的 Library/Application Support/io.github.vibecompanion.mac/agent-bridge。用系统 API 取主目录、拼绝对路径，以参数数组 ["--check"] 直接执行。退出 0 且 status=reachable、bridge_version=5 才继续。失败检查伴侣是否启动、版本、执行权限和沙箱，重新打开“接入自己的 Agent”更新文件。远程或容器不能直接调用 Mac 路径，不要开放网络端口。
            从返回的 examples 取新鲜样本，分别用 \(checks.map{"[\"--\($0)\",\"--check\"]"}.joined(separator:"、")) 校验。stdin 写单个 UTF-8 JSON 对象并立即关闭，退出 0 且 status=valid 才通过。样本带 test_only，只能校验，禁止改成真实上报。失败看 code、field，修复后重测。

            helper 同目录的 \(AgentInstaller.clientDirectory)/agents-custom.zh_CN.md 有完整协议和故障处理。不要修改伴侣管理的文件。
            Node.js 18+ 可在临时 .mjs 文件中直接运行以下自检。其他语言直接调用 helper，无需安装 Node。
            import { homedir } from 'node:os'
            import { join } from 'node:path'
            import { pathToFileURL } from 'node:url'
            const dir = join(homedir(), 'Library/Application Support/io.github.vibecompanion.mac')
            const { createClient } = await import(pathToFileURL(join(dir, '\(AgentInstaller.clientDirectory)/client.mjs')))
            const client = createClient({source:'my-agent', name:'My Agent'})
            const info = await client.check()
            if (info.status !== 'reachable' || info.bridge_version !== 5) throw Error(info.code || 'version')
            \(calls.joined(separator:"\n"))
            console.log('valid')

            2. 用真实数据实现适配器，正式接入前也要校验映射结果
            只构造所需元数据，不传原始载荷、正文、工具参数、文件内容、凭据或个人信息。schema 为数字 1。换掉示例 source 和 name。同一 Agent 共用唯一稳定的 source，完整匹配 [a-z0-9][a-z0-9._-]{0,63}。name 为 1–32 字节可打印 ASCII。ID 为 1–200 字节不透明字符串。Node 客户端自动加 schema、source、name，第二参数 true 仅校验，省略则真实提交。
            """
        ]
        if scope != .quotas {
            steps.append("""
            提醒用 ["--notify","--receipt"] 或 client.notify({event,session_id,event_id})，最多 4096 字节。映射真实主任务完成 completed、等审批 approval、等回答 input、失败 failed。过滤子任务、工具完成、暂时 idle 和正常取消。不支持的事件明确列出。session_id 标识会话，event_id 每次事件唯一，重试沿用。相同会话一秒内只保留首条。
            """)
        }
        if scope != .alerts {
            steps.append("""
            额度用 ["--quota","--receipt"] 或 client.quota({account,sample_id,observed_at,items})，最多 8192 字节。只复用已有登录态和真实额度，禁止索要密钥、读取浏览器 Cookie 或会话正文、创建对话或付费调用。helper 只接收上报。无可靠数据标不支持，使用时才有数据标被动更新，禁止重放旧值冒充刷新。
            observed_at 为真实采集的 Unix 秒，930 秒过期。新观察用新 sample_id，重试保留两者。account 可选，多账号用稳定匿名 ID，切换时丢弃旧请求。每个 source 一张卡，一次按序发 1–32 项。label 为 1–24 字节可打印 ASCII。remaining 为剩余百分比数字 0–100，window_minutes 可选整数 0–527040。余额改用 amount 非负十进制字符串（整数 1–12 位，小数最多两位）和 currency 三位大写代码。可选 resets_at 为采集后 366 天内的 Unix 秒。缺失项跳过，不估算、不填 null 或补零。

            仅有独立只读查询和常驻环境时自动刷新。Node 插件每个来源仅创建一次 client，调用 const feed = client.startQuota({account,read,onResult})。account(signal) 返回稳定匿名账号，read(signal) 只返回新查到的 items 数组，须支持取消，限流抛错附 retryAfterMs 毫秒。onResult 接收回执。唤醒调用 feed.resume()，禁用、退出或卸载调用 feed.stop()。不要另加定时器。没有常驻环境时说明限制，未经同意不加后台服务。
            其他语言实现同样调度。启动和唤醒查一次，空闲每 5 分钟查，单定时器、单在途、超时取消、失败退避 10/20 分钟，遵守更长 Retry-After。监视 helper 父目录中原子替换的 quota-refresh.json，原定时器复查。只读 schema=1、requested_at_ms 为启动后且距今 0–60 秒的 Unix 毫秒、未处理过的 generation。重连可跳过常规间隔，不能绕过退避或重复请求。退出清理，恢复不补积压。
            """)
        }
        steps.append("""
        3. 安装、验收和交付
        备份配置，幂等合并，只修改本适配器。保留原 Hook、source 和账号归属，说明重载、信任确认及单独卸载步骤。异步调用，超时 1 秒，内部消费 helper 输出，失败不影响宿主或审批。不要把回执返回给 Hook。
        用真实宿主触发验证。仅 status=accepted 证明桌面端接收，alerts_disabled 只记录、需打开设备提醒。duplicate、suppressed、older、capacity 表示重复、合并、旧样本、容量限制。receipt_unknown 结果未知，先查界面，不换标识盲重发。旧静默模式返回 {} 不算通过。
        逐项报告证据，分开写自检、真实回调、设备实显和未验证项。检查重复安装、过滤和卸载。\(scope == .alerts ? "" : "自动采集还要验证无对话首次查询、空闲、重连、退避、账号切换、睡眠恢复和过期。")只能到某一步时给出阻塞原因及下一步，禁止把示例通过当成接入完成。
        """)
        return steps.joined(separator:"\n\n")
    }
}
