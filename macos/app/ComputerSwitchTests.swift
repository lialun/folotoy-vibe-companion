import Foundation

enum ComputerSwitchTests {
    static func run(_ check:(Bool,String)->Void) {
        let target="33333333-3333-3333-3333-333333333333"
        var sent:[[String:Any]]=[],yielded=0,resumed=0,switched=0,approvals=0,notices:[String]=[]
        let value=ComputerSwitch()
        value.send={sent.append($0)};value.onYield={yielded+=1};value.onResume={resumed+=1}
        value.onSwitched={switched+=1};value.onApprovalRequired={approvals+=1};value.onNotice={notices.append($0)}
        for i in 0..<100 {
            let now=Double(i*20)
            value.begin(boot:7,owner:UInt32(i+1),name:"Test Mac",now:now)
            let id=sent.last!["request"] as! String
            value.begin(boot:7,owner:999,name:"Other",now:now+0.1)
            check(value.requesting && sent.last!["request"] as? String==id,"repeated click retains one switch identity")
            let count=sent.count;value.tick(now:now+0.2);check(sent.count==count,"bounded switch retry cadence")
            value.tick(now:now+0.5);check(sent.last!["request"] as? String==id,"retry preserves request and owner generation")
            check(!value.reply(["request":UUID().uuidString,"state":"switched"]),"foreign switch replies ignored")
            _=value.reply(["request":id,"state":"preparing"])
            value.tick(now:now+6.1);check(!value.requesting && !notices.isEmpty,"acknowledgement cannot extend original switch deadline")
        }
        value.begin(boot:7,owner:4,name:"Test Mac",now:3000)
        let id=sent.last!["request"] as! String
        _=value.reply(["request":id,"state":"switched"]);check(switched==1 && !value.requesting,"confirmed handover completes once")
        check(!value.reply(["request":id,"state":"switched"]) && switched==1,"late duplicate cannot retrigger handover")
        value.begin(boot:7,owner:5,name:"Test Mac",now:3010)
        _=value.reply(["request":sent.last!["request"]!,"state":"approvalRequired"])
        check(approvals==1 && !value.requesting,"older computers retain physical confirmation fallback")
        let request=UUID().uuidString.lowercased()
        let prepare:[String:Any]=["event":"connection.yield","boot":7,"owner":6,"request":request,"target":target]
        check(!value.control(prepare,boot:8,owner:6,canYield:true,now:3020),"old boot cannot revoke input")
        _=value.control(prepare,boot:7,owner:6,canYield:false,now:3020)
        check(!value.yielding && yielded==0 && sent.last!["ready"] as? Bool==false,"recording or pending input rejects yield without suspending input")
        _=value.control(prepare,boot:7,owner:6,canYield:true,now:3021)
        check(value.yielding && yielded==1 && sent.last!["ready"] as? Bool==true,"idle owner acknowledges before relinquishing input")
        _=value.control(prepare,boot:7,owner:6,canYield:false,now:3022)
        check(yielded==1 && sent.last!["ready"] as? Bool==true,"duplicate prepare replays its ack without repeated cleanup")
        check(value.ownerHello(authorized:true,boot:7,owner:6),"old authorized heartbeat cannot reopen yielded input")
        var cancel=prepare;cancel["event"]="connection.resume"
        _=value.control(cancel,boot:7,owner:6,canYield:false,now:3022)
        check(!value.yielding && resumed==1,"matching abort restores automatic authentication")
        _=value.control(prepare,boot:7,owner:6,canYield:true,now:3030)
        value.tick(now:3034);check(!value.yielding && resumed==2,"lost abort has bounded recovery")
        _=value.control(prepare,boot:7,owner:6,canYield:true,now:3040)
        check(!value.ownerHello(authorized:false,boot:7,owner:7) && !value.yielding,"successful transfer leaves the former owner in standby")
        value.begin(boot:7,owner:7,name:"Test Mac",now:3050);value.reset();value.tick(now:4000)
        check(!value.requesting && !value.yielding,"sleep/manual disconnect clears pending handovers")
        if let binding=ComputerSwitchBinding.parse("right-ctrl+right-option+k") {
            check(binding==ComputerSwitchBinding.parse(ComputerSwitchBinding.defaultSpec),"global shortcut normalizes modifier sides")
            check(binding.conflicts(with:"ctrl+option+k"),"voice and takeover cannot share a key combination")
        } else {check(false,"global shortcut supports right modifiers")}
        check(ComputerSwitchBinding.parse("shift+k")==nil && ComputerSwitchBinding.parse("fn")==nil && ComputerSwitchBinding.parse("command")==nil,"global shortcut requires a modified ordinary key")
        check(ComputerSwitchBinding.parse("ctrl+option+k") != nil,"custom global shortcut supported")
        check((try? Shortcut.resolve(ComputerSwitchBinding.defaultSpec).count)==3,"default switch shortcut uses three keys")
        check(ComputerSwitchBinding.parse("ctrl+9") != nil,"user can choose a two-key shortcut")
        check(ComputerSwitchBinding.parse(ComputerSwitchBinding.defaultSpec)?.conflicts(with:"ctrl+option+v")==false,"default switch and voice shortcuts differ")
        presentation(check)
    }
    private static func presentation(_ check:(Bool,String)->Void) {
        func state(available:Bool=false,connected:Bool=false,recording:Bool=false,paused:Bool=false,occupied:Bool=false,requesting:Bool=false,confirmation:Bool=false,switching:Bool=false,trusted:Bool=true,age:Double=40,notice:String="")->ConnectionPresentation {
            .resolve(selected:true,available:available,hasDevices:available,connected:connected,recording:recording,paused:paused,occupied:occupied,requesting:requesting,confirmation:confirmation,switching:switching,trusted:trusted,searchAge:age,notice:notice)
        }
        check(state(occupied:true,notice:"蓝牙连接失败").phase == .offline,"stale occupancy/retry text cannot mask an offline device")
        check(state(age:1).phase == .searching && state(age:40).phase == .offline,"discovery spinner is finite")
        check(state(available:true,occupied:true).phase == .occupied,"reachable busy device has actionable takeover status")
        check(state(available:true,connected:true,notice:"失败").phase == .connected,"healthy carrier wins over stale retry diagnostics")
        check(state(paused:true,occupied:true).phase == .paused,"manual pause is preserved")
        check(state(paused:true,notice:"已断开").detail.contains("重新连接"),"manual disconnect gives a recovery action instead of repeating its headline")
        check(state(available:true,requesting:true,confirmation:false).phase == .connecting,"unsent request does not claim physical confirmation")
        check(state(available:true,requesting:true,confirmation:true).phase == .confirmation,"acknowledged request prompts device confirmation")
        check(state(available:true,switching:true).phase == .switching,"explicit handover gets distinct progress")
        check(state(available:true,trusted:false).phase == .available,"new device offers first physical pairing")
    }
}
