import AppKit
import Carbon

struct ComputerSwitchBinding:Equatable {
    let key:UInt32,modifiers:UInt32,spec:String
    static let defaultSpec="ctrl+option+k"
    static func parse(_ spec:String)->Self? {
        guard let keys=try? Shortcut.resolve(spec) else{return nil}
        var modifiers:UInt32=0,ordinary:[UInt16]=[]
        for key in keys {
            switch key {
            case 55,54:modifiers|=UInt32(cmdKey)
            case 59,62:modifiers|=UInt32(controlKey)
            case 58,61:modifiers|=UInt32(optionKey)
            case 56,60:modifiers|=UInt32(shiftKey)
            case 63:return nil
            default:ordinary.append(key)
            }
        }
        guard ordinary.count==1,modifiers & UInt32(cmdKey|controlKey) != 0,
              ![36,48,51,53].contains(ordinary[0]) else{return nil}
        let canonical=keys.map{ key -> UInt16 in
            switch key {case 54:return 55;case 60:return 56;case 61:return 58;case 62:return 59;default:return key}
        }
        let ordered:[UInt16]=[59,58,56,55].filter{canonical.contains($0)}+ordinary
        guard let normalized=Shortcut.recordedSpec(ordered) else{return nil}
        return Self(key:UInt32(ordinary[0]),modifiers:modifiers,spec:normalized)
    }
    func conflicts(with voice:String)->Bool {
        guard let other=Self.parse(voice) else{return false}
        return key==other.key && modifiers==other.modifiers
    }
}

/// Registers only the chosen shortcut with the OS; it does not monitor other
/// keyboard input or require another event-tap/Accessibility permission.
final class ComputerSwitchHotKey {
    private var reference:EventHotKeyRef?,handler:EventHandlerRef?
    private var current:ComputerSwitchBinding?
    var action:(()->Void)?
    func register(_ binding:ComputerSwitchBinding)->OSStatus {
        if current==binding,reference != nil {return noErr}
        if handler==nil {
            var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
            let status=InstallEventHandler(GetApplicationEventTarget(),{ _,event,context in
                guard let event,let context else{return OSStatus(eventNotHandledErr)}
                var id=EventHotKeyID()
                let result=GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)
                guard result==noErr,id.signature==0x56696265,id.id==1 else{return OSStatus(eventNotHandledErr)}
                Unmanaged<ComputerSwitchHotKey>.fromOpaque(context).takeUnretainedValue().action?()
                return noErr
            },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
            guard status==noErr else{return status}
        }
        var replacement:EventHotKeyRef?
        let status=RegisterEventHotKey(binding.key,binding.modifiers,EventHotKeyID(signature:0x56696265,id:1),GetApplicationEventTarget(),0,&replacement)
        if status==noErr {unregister();reference=replacement;current=binding}
        return status
    }
    func unregister() {if let reference {UnregisterEventHotKey(reference)};reference=nil;current=nil}
    deinit {unregister();if let handler {RemoveEventHandler(handler)}}
}
