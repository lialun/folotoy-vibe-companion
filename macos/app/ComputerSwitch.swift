import Foundation

/// One explicit user intent, retried only within its original deadline. All
/// callbacks run on Engine's serial queue; no timer or network is owned here.
final class ComputerSwitch {
    private struct Intent {let id:String;let boot:UInt32;let owner:UInt32;let until:TimeInterval;var sent:TimeInterval}
    private var incoming:Intent?,outgoing:Intent?
    private var name=""
    var requesting:Bool {incoming != nil}
    var yielding:Bool {outgoing != nil}
    var send:(([String:Any])->Void)?
    var onYield:(()->Void)?
    var onResume:(()->Void)?
    var onSwitched:(()->Void)?
    var onApprovalRequired:(()->Void)?
    var onNotice:((String)->Void)?
    func reset() {incoming=nil;outgoing=nil}
    func acquired() {incoming=nil}
    func begin(boot:UInt32,owner:UInt32,name:String,now:TimeInterval) {
        guard incoming==nil,outgoing==nil else{return}
        self.name=name
        incoming=Intent(id:UUID().uuidString.lowercased(),boot:boot,owner:owner,until:now+6,sent:now-1)
        tick(now:now)
    }
    func tick(now:TimeInterval) {
        if let intent=outgoing,now>=intent.until {outgoing=nil;onResume?()}
        guard var intent=incoming else{return}
        if now>=intent.until {incoming=nil;onNotice?("切换暂未完成，请重试");return}
        if now-intent.sent>=0.4 {
            intent.sent=now;incoming=intent
            send?(["type":"connection.switch","request":intent.id,"boot":intent.boot,"owner":intent.owner,"name":name])
        }
    }
    @discardableResult func reply(_ body:[String:Any])->Bool {
        guard let intent=incoming,body["request"] as? String==intent.id else{return false}
        switch body["state"] as? String {
        case "preparing":break
        case "switched":incoming=nil;onSwitched?()
        case "approvalRequired","untrusted":incoming=nil;onApprovalRequired?()
        case "busy":incoming=nil;onNotice?("设备或输入正在使用，请稍后切换")
        case "stale":incoming=nil;onNotice?("连接状态已变化，请再切换一次")
        case "unavailable":incoming=nil;onNotice?("原电脑暂未响应，请重试")
        default:return false
        }
        return true
    }
    @discardableResult func control(_ body:[String:Any],boot:UInt32,owner:UInt32,canYield:Bool,now:TimeInterval)->Bool {
        guard let event=body["event"] as? String,event=="connection.yield" || event=="connection.resume",
              let id=body["request"] as? String,UUID(uuidString:id) != nil,
              VoiceControl.unsigned(body["boot"])==boot,VoiceControl.unsigned(body["owner"])==owner else{return false}
        if event=="connection.resume" {
            if outgoing?.id==id {outgoing=nil;onResume?()}
            return true
        }
        guard let target=body["target"] as? String,UUID(uuidString:target) != nil else{return false}
        if let intent=outgoing {
            guard intent.id==id else{return true}
            send?(["type":"connection.yield","request":id,"boot":boot,"owner":owner,"ready":true])
            return true
        }
        let ready=canYield && incoming==nil
        send?(["type":"connection.yield","request":id,"boot":boot,"owner":owner,"ready":ready])
        if ready {
            outgoing=Intent(id:id,boot:boot,owner:owner,until:now+3.5,sent:now)
            onYield?()
        }
        return true
    }
    /// An old owner's heartbeats cannot reopen input while its yield is pending.
    func ownerHello(authorized:Bool,boot:UInt32,owner:UInt32)->Bool {
        guard let intent=outgoing else{return false}
        if !authorized || boot != intent.boot || owner != intent.owner {outgoing=nil;return false}
        return true
    }
}
