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
    static func identity(_ p:[String:Any],builtin:AgentID?=nil)->(AgentID,String)? {
        guard let source=p["source"] as? String,source.range(of:#"^[a-z0-9][a-z0-9._-]{0,63}$"#,options:.regularExpression) != nil,
              let name=p["name"] as? String,AgentQuotaSample.ascii(name,32) else{return nil}
        return (builtin ?? .custom(source),name)
    }
    static func uuid(_ seed:String)->String {
        let h=Array(AgentEvent.digest(seed).prefix(32));return [String(h[0..<8]),String(h[8..<12]),String(h[12..<16]),String(h[16..<20]),String(h[20..<32])].joined(separator:"-")
    }
    static func notification(_ p:[String:Any],now:Date=Date())->AgentEvent? {
        guard AgentQuotaSample.number(p["schema"])==1,let (agent,name)=identity(p),
              let kindName=p["event"] as? String,let kind=AgentKind(rawValue:kindName),
              let session=p["session_id"] as? String,!session.isEmpty,session.utf8.count<=200,
              let occurrence=p["event_id"] as? String,!occurrence.isEmpty,occurrence.utf8.count<=200,
              p["is_subagent"] as? Bool != true,p["parent_session_id"]==nil else{return nil}
        let key=AgentEvent.digest(agent.rawValue+"|"+session+"|"+kind.rawValue+"|"+occurrence)
        return AgentEvent(id:uuid(key),agent:agent,kind:kind,session:AgentEvent.digest(session),key:key,project:"",created:now.timeIntervalSince1970,name:name)
    }
    static func quota(_ p:[String:Any],builtin:AgentID?=nil,now:Date=Date())->AgentQuotaSample? {
        guard AgentQuotaSample.number(p["schema"])==1,let (agent,name)=identity(p,builtin:builtin),
              let sample=p["sample_id"] as? String,!sample.isEmpty,sample.utf8.count<=200,
              let observed=AgentQuotaSample.number(p["observed_at"]),
              let items=p["items"] as? [[String:Any]],!items.isEmpty,items.count<=AgentQuotaSample.maxItems else{return nil}
        let account=p["account"] as? String ?? "local";guard account.utf8.count<=200,p["account"]==nil || p["account"] is String else{return nil}
        var rows:[AgentQuotaMetric]=[]
        for item in items {
            guard let label=item["label"] as? String else{return nil}
            let reset=AgentQuotaSample.number(item["resets_at"])
            if item["resets_at"] != nil && reset==nil{return nil}
            if let amount=item["amount"] as? String,let currency=item["currency"] as? String {
                guard item["remaining"]==nil else{return nil}
                rows.append(AgentQuotaMetric(label:label,kind:2,resetsAt:reset,amount:amount,currency:currency))
            } else {
                guard let remaining=AgentQuotaSample.number(item["remaining"]) else{return nil}
                let minutes=AgentQuotaSample.number(item["window_minutes"]) ?? 0
                if item["window_minutes"] != nil && AgentQuotaSample.number(item["window_minutes"])==nil{return nil}
                guard minutes.rounded()==minutes,(0...527040).contains(minutes) else{return nil}
                rows.append(AgentQuotaMetric(label:label,remaining:remaining,minutes:Int(minutes),resetsAt:reset))
            }
        }
        let owner=AgentEvent.digest(agent.rawValue+"|"+account)
        let result=AgentQuotaSample(id:AgentEvent.digest(owner+"|"+sample),agent:agent,owner:owner,captured:Date(timeIntervalSince1970:observed),items:rows,name:name)
        return result.valid(at:now) ? result:nil
    }
    static func run(quota:Bool,builtin:AgentID?=nil) {
        defer{print("{}")}
        let deadline=Date().addingTimeInterval(0.8)
        let limit=quota ? AgentReceiver.quotaMessageLimit:4096
        var data=Data(),buffer=[UInt8](repeating:0,count:limit+1)
        while Date()<deadline && data.count<=limit {
            var fd=pollfd(fd:STDIN_FILENO,events:Int16(POLLIN),revents:0)
            let ready=poll(&fd,1,25);if ready<0{return};if ready==0{continue}
            let count=Darwin.read(STDIN_FILENO,&buffer,buffer.count);if count==0{break};if count<0{return}
            data.append(contentsOf:buffer.prefix(count))
        }
        guard data.count<=limit,let p=try? JSONSerialization.jsonObject(with:data) as? [String:Any] else{return}
        let sent:Bool
        if quota,let sample=Self.quota(p,builtin:builtin),let body=try? JSONSerialization.jsonObject(with:JSONEncoder().encode(sample)) {sent=AgentReceiver.forwardMessage(["quota":body])}
        else if !quota,let event=notification(p) {sent=AgentReceiver.forward(event)}
        else{return}
        if !sent {Logger(subsystem:"io.github.vibecompanion.mac",category:"agent-bridge").debug("Local Agent callback skipped; companion unavailable")}
    }
    static var prompt:String {
        """
        请给我正在使用的 Agent 接入 Vibe 伴侣：任务提醒和额度自动刷新（接入说明 v3）。先检查 Agent 的官方 Hook／插件及额度接口，再实现最小适配器，保留现有配置。已有适配器也请升级；保持 source 和账号归属规则稳定，保留单一采集任务。

        本机 helper：\(AgentInstaller.helper.path)
        用参数数组启动 helper，通过标准输入传入一个 JSON 对象，不拼接 shell 命令。

        提醒：参数 --notify
        {"schema":1,"source":"my-agent","name":"My Agent","event":"completed","session_id":"session-123","event_id":"turn-456"}
        event 支持 completed（主任务完成）、approval（等待审批）、input（等待回答）、failed（任务失败）。过滤子任务、暂时 idle 和正常取消。同一事件重试保持 event_id 不变。

        额度：参数 --quota
        {"schema":1,"source":"my-agent","name":"My Agent","account":"account-1","sample_id":"observation-123","observed_at":UNIX秒,"items":[{"label":"Weekly","remaining":73.5,"window_minutes":10080,"resets_at":UNIX秒}]}
        仅使用 Agent 已有登录态提供的真实额度。remaining 为剩余百分比（0–100）；一次发送同一来源的全部额度，最多32项，保留原顺序。重置时间和窗口分钟数可省略。金额使用 amount（如 "12.50"）、currency（如 "USD"），替换 remaining。source 固定，name／label 用简短英文（最多32／24字节）。sample_id 和 observed_at 对应实际采集，重发不改变。不要把示例数值写入实际集成。

        额度采集必须独立于对话：插件配置生效、启动或恢复后立即尝试一次，随后每5分钟采集；即使从未开始对话或长期空闲也继续。复用现有常驻插件／服务生命周期，只保留一个定时器和一个在途请求；普通对话回调不能绕过冷却。失败退避10／20分钟，遵循更长的 Retry-After；每次查询设超时。退出、卸载或禁用时取消定时器及在途工作，恢复后只补一次最新查询，不补发积压任务。

        伴侣启动或 Passport 建立认证连接时，会原子替换本机只读刷新信号文件：\(quotaRefreshFile.path)。请监视其父目录内的 quota-refresh.json 文件变化，并在现有定时器中复查以弥补遗漏。此文件仅包含 schema:1、generation（一次性代号）、requested_at_ms（Unix 毫秒）。只处理适配器启动后收到且不超过60秒的新 generation；启动已有首次查询，无需回放旧信号。新信号可跳过正常的五分钟间隔，但不能绕过在途请求、错误退避或 Retry-After。使用同一个只读额度查询并通过 --quota 回传成功样本；不要执行文件中的任何内容。停止采集时关闭监视器。

        先验证真实的只读额度接口及已有登录态，不创建对话、不发送付费模型请求、不读取会话正文或浏览器 Cookie、不另索要密钥。只有使用时回调或状态栏数据的 Agent，应明确说明仍仅支持被动额度，不能用重放旧样本冒充自动刷新。若无可用的常驻生命周期，请先说明后台运行方案及所需配置，不能声称关闭 Agent 后仍可刷新。

        只有新的成功采集才使用新的 sample_id 和实际 observed_at，即使额度数值相同；重试同一样本不改标识和时间。额度15分30秒过期自动隐藏，缺失或失败不填0、不推断满额。多个 Agent 使用不同且稳定的 source。设备按来源自动拆页，每页最多4项，保持顺序；适配器无需自行拆分。取不到时安静跳过，不要求额外登录或复制密钥。

        只发送上述元数据，凭据留在 Agent 内。回调不阻塞任务，helper 超时1秒；伴侣未运行或设备离线时安静跳过。请验证首次无对话采集、空闲持续刷新、失败退避、重复启动不重复采集、退出／卸载停止、睡眠恢复、账号切换、事件映射、重复过滤、额度过期及原配置保留，并给出启用和卸载方法。请区分真实账号测试与合成样本测试。
        """
    }
}
