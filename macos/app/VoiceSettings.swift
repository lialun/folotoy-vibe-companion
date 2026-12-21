import Foundation

// Read only the known voice fields. Unknown or incomplete formats stay unverified.
struct VoiceSettings {
    var hold:String?
    var toggle:String?
    var microphone:String?
    var enabled:Bool?
    var global:Bool?

    static func read(_ method:VoiceInputMethod)->Self {
        let relative=method == .weType ? "WeType/mmkv/wetype.settings" :
            "DoubaoIme/.com.apple.xpc.activityd/com.apple.xpc.activity"
        guard let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first,
              let file=try? FileHandle(forReadingFrom:base.appendingPathComponent(relative)) else {return Self()}
        defer {try? file.close()}
        guard let data=try? file.read(upToCount:2_097_152) else {return Self()}
        return decode(data,method)
    }

    // MMKV uses a little-endian payload length, a varint header and length-prefixed pairs.
    private struct Cursor {
        let bytes:[UInt8]
        var offset=0
        mutating func number()->Int? {
            var n=0
            for shift in stride(from:0,to:35,by:7) {
                guard offset<bytes.count else {return nil}
                let byte=bytes[offset];offset+=1
                n |= Int(byte & 127)<<shift
                if byte<128 {return n}
            }
            return nil
        }
        mutating func block()->Data? {
            guard let size=number(),size<=bytes.count-offset else {return nil}
            defer {offset+=size}
            return Data(bytes[offset..<(offset+size)])
        }
    }

    static func decode(_ data:Data,_ method:VoiceInputMethod)->Self {
        guard data.count>=5 else {return Self()}
        let length=data.prefix(4).reversed().reduce(0){($0<<8)+Int($1)}
        guard length<=data.count-4 else {return Self()}
        var reader=Cursor(bytes:Array(data.dropFirst(4).prefix(length)))
        guard reader.number() != nil else {return Self()}
        let wanted:Set<String>=method == .doubao ? ["d"] : ["voicePTTShortcut_keyCodes","voiceToggleShortcut_keyCodes",
            "voicePTTHotKey","voiceToggleHotKey","voicePTTShortcut_tapCount","voice.input.preferredDeviceUID.v2","voiceShortcutGlobalEnabled"]
        var fields=[String:Data]()
        while reader.offset<length {
            guard let raw=reader.block(),let value=reader.block() else {return Self()}
            if let key=String(data:raw,encoding:.utf8),wanted.contains(key) {
                fields[key]=value.isEmpty ? nil : value
            }
        }
        if method == .doubao {
            guard let archive=fields["d"],archive.starts(with:"bplist00".utf8),
                  let object=try? NSKeyedUnarchiver.unarchivedObject(ofClasses:[NSDictionary.self,NSArray.self,NSString.self,NSNumber.self,NSData.self,NSDate.self,NSNull.self],from:archive),
                  let values=object as? [String:Any] else {return Self()}
            return doubao(values)
        }
        func nested(_ key:String)->Data? {
            guard let data=fields[key] else {return nil}
            var cursor=Cursor(bytes:Array(data))
            guard let value=cursor.block(),cursor.offset==data.count else {return nil}
            return value
        }
        func flag(_ key:String)->Bool? {
            guard let data=fields[key],data.count==1,let n=data.first,n<=1 else {return nil}
            return n==1
        }
        func keys(_ key:String)->String? {
            guard let data=nested(key),let codes=try? JSONDecoder().decode([UInt16].self,from:data) else {return nil}
            return Shortcut.recordedSpec(codes)
        }
        return Self(hold:fields["voicePTTShortcut_tapCount"]==Data([1]) ? keys("voicePTTShortcut_keyCodes") : nil,
                    toggle:flag("voiceToggleHotKey")==true ? keys("voiceToggleShortcut_keyCodes") : nil,
                    microphone:nested("voice.input.preferredDeviceUID.v2").flatMap{String(data:$0,encoding:.utf8)},
                    enabled:flag("voicePTTHotKey"),global:flag("voiceShortcutGlobalEnabled"))
    }

    static func doubao(_ values:[String:Any])->Self {
        // Each low word is a macOS key code plus one, followed by a sentinel.
        func binding(_ prefix:String)->String? {
            guard var packed=values[prefix+"KeyCode"] as? Int,packed>0,
                  let flags=values[prefix+"ModifierFlags"] as? UInt64 else {return nil}
            var codes=[UInt16]()
            while packed>1 {
                let word=UInt16(packed & 0xffff)
                guard word>0 else {return nil}
                codes.append(word-1);packed >>= 16
            }
            if packed==0 {
                guard let code=values[prefix+"KeyCode"] as? UInt16 else {return nil}
                codes=Shortcut.recordingModifiers(flags)+[code]
            }
            let masks=codes.reduce(UInt64(0)) { $0 | (Shortcut.modifiers[$1] ?? 0) }
            guard masks & 0x1e0000 == flags & 0x1e0000,flags & 0xffff == 0 || masks & 0xffff == flags & 0xffff else {return nil}
            return Shortcut.recordedSpec(codes)
        }
        return Self(hold:binding("asrLongPressShortcut"),toggle:binding("asrShortcut"),
                    microphone:values["selectedMicrophoneId"] as? String,
                    enabled:values["isStartASRShortcutEnable"] as? Bool,global:values["isGloableASRShortcutEnable"] as? Bool)
    }

    static func same(_ a:String?,_ b:String?)->Bool {
        guard let a,let b,let x=try? Shortcut.resolve(a),let y=try? Shortcut.resolve(b) else {return false}
        return Set(x)==Set(y)
    }

    func issue(for method:VoiceInputMethod,all:[VoiceInputMethod:Self],switchKey:String)->String? {
        guard let enabled else {return "长按状态待核对"}
        guard enabled else {return "请开启"+method.voiceMode}
        guard let hold else {return "未读到长按快捷键"}
        if ComputerSwitchBinding.parse(switchKey)?.conflicts(with:hold)==true {return "与切到本机冲突"}
        for other in VoiceInputMethod.allCases {
            guard let item=all[other] else {continue}
            if (method != other && item.enabled != false && Self.same(hold,item.hold)) || Self.same(hold,item.toggle) {
                return "与"+other.name+"的快捷键冲突"
            }
        }
        return nil
    }
}

// Only an explicit choice changes the stored source. Existing installations
// without a source retain the active shortcut, including custom combinations.
struct VoiceSelection {
    static let manual="manual"
    var source:String?
    var manualKey:String?

    init(source:String?=nil,manualKey:String?=nil) {
        self.source=source
        self.manualKey=manualKey
    }

    init(defaults:UserDefaults) {
        source=defaults.string(forKey:"voiceShortcutSource")
        manualKey=defaults.string(forKey:"manualVoiceShortcut")
    }

    func save(to defaults:UserDefaults) {
        defaults.set(manualKey,forKey:"manualVoiceShortcut")
        defaults.set(source,forKey:"voiceShortcutSource")
    }

    func usesManual(_ key:String,options:[VoiceOption])->Bool {
        source==Self.manual || (source==nil && !options.contains {VoiceSettings.same($0.settings.hold,key)})
    }

    mutating func choose(_ method:VoiceInputMethod?,key:String,previous:String,options:[VoiceOption]) {
        if method==nil {manualKey=key}
        else if usesManual(previous,options:options) {manualKey=previous}
        source=method?.id ?? Self.manual
    }

    static func manualConflict(_ value:String,settings:[VoiceInputMethod:VoiceSettings],switchKey:String)->String? {
        if ComputerSwitchBinding.parse(switchKey)?.conflicts(with:value)==true {return "与切到本机快捷键冲突"}
        for method in VoiceInputMethod.allCases {
            guard let item=settings[method],item.global==true else {continue}
            if (item.enabled==true && VoiceSettings.same(item.hold,value)) || VoiceSettings.same(item.toggle,value) {
                return "与"+method.name+"的全局语音快捷键冲突，请换一个组合。"
            }
        }
        return nil
    }
}

// Both sections use the same snapshot. A matching key alone does not prove
// that the microphone or global activation is set up.
struct VoiceOption:Identifiable {
    let method:VoiceInputMethod
    let app:URL
    let settings:VoiceSettings
    let issue:String?
    let selected:Bool
    var id:VoiceInputMethod {method}
    var correctMicrophone:Bool {settings.microphone=="BlackHole2ch_UID"}
    var configured:Bool {issue==nil && correctMicrophone && settings.global==true}

    func nextStep(connected:Bool,audio:Bool)->String? {
        if !connected {return "请先连接设备，再按住上键说话。"}
        if !audio {return "请在下方安装 BlackHole 2ch，让输入法接收设备声音。"}
        if !configured {return "请在下方语音通道检查"+method.name+"的设置。"}
        return nil
    }

    static func make(apps:[VoiceInputMethod:URL],settings:[VoiceInputMethod:VoiceSettings],
                     shortcut:String,switchKey:String,source:String?=nil)->[Self] {
        VoiceInputMethod.allCases.compactMap { method in
            guard let url=apps[method] else {return nil}
            let item=settings[method] ?? VoiceSettings()
            let issue=item.issue(for:method,all:settings,switchKey:switchKey)
            return Self(method:method,app:url,settings:item,issue:issue,
                        selected:(source==nil || source==method.id) && issue==nil && VoiceSettings.same(item.hold,shortcut))
        }
    }
}

extension VoiceSettings {
    static func runTests(_ check:(Bool,String)->Void) {
        func varint(_ n:Int)->[UInt8] {
            n<128 ? [UInt8(n)] : [UInt8(n & 127)|128]+varint(n>>7)
        }
        func block(_ bytes:[UInt8])->[UInt8] {varint(bytes.count)+bytes}
        func file(_ pairs:[(String,[UInt8])])->Data {
            var payload=[UInt8](arrayLiteral:0)
            for (key,value) in pairs {payload+=block(Array(key.utf8))+block(value)}
            return Data(withUnsafeBytes(of:UInt32(payload.count).littleEndian){Array($0)}+payload)
        }
        let wx=file([("voicePTTShortcut_keyCodes",block(Array("[59,58,9]".utf8))),
                     ("voicePTTShortcut_tapCount",[1]),("voicePTTHotKey",[1]),
                     ("voice.input.preferredDeviceUID.v2",block(Array("BlackHole2ch_UID".utf8)))])
        let w=decode(wx,.weType)
        check(w.hold=="ctrl+option+v" && w.microphone=="BlackHole2ch_UID","WeType voice settings")
        check(decode(wx.dropLast(),.weType).hold==nil,"truncated settings")
        let values:[String:Any]=["asrLongPressShortcutKeyCode":0x1002e003b003c,"asrLongPressShortcutModifierFlags":0xc0021,
                                 "isStartASRShortcutEnable":true,"isGloableASRShortcutEnable":true]
        let archive=(try? NSKeyedArchiver.archivedData(withRootObject:values,requiringSecureCoding:true)) ?? Data()
        let d=decode(file([("d",Array(archive))]),.doubao)
        check(d.hold=="ctrl+option+n" && d.global==true,"Doubao long press")
        check(!same(d.hold,"right-ctrl+option+n") && same(d.hold,"option+ctrl+n"),"compare physical keys")
        let alternateWX=decode(file([("voicePTTShortcut_keyCodes",block(Array("[62,61,11]".utf8))),
            ("voicePTTShortcut_tapCount",[1]),("voicePTTHotKey",[1])]),.weType)
        var alternateValues=values
        alternateValues["asrLongPressShortcutKeyCode"]=0x10027003b003c
        let alternateArchive=(try? NSKeyedArchiver.archivedData(withRootObject:alternateValues,requiringSecureCoding:true)) ?? Data()
        let alternateDB=decode(file([("d",Array(alternateArchive))]),.doubao)
        check(alternateWX.hold=="right-ctrl+right-option+b" && alternateDB.hold=="ctrl+option+j","read changed keys from both stored formats")
        let url=URL(fileURLWithPath:"/test")
        func options(_ items:[VoiceInputMethod:VoiceSettings],_ shortcut:String)->[VoiceOption] {
            VoiceOption.make(apps:items.mapValues{_ in url},settings:items,shortcut:shortcut,switchKey:"ctrl+option+k")
        }
        var ready=d
        ready.microphone="BlackHole2ch_UID"
        let rows=options([.doubao:ready,.weType:w],"ctrl+option+n")
        check(rows.map(\.method)==[.weType,.doubao] && rows.map(\.selected)==[false,true],"same order and single selected method")
        check(rows[1].nextStep(connected:true,audio:true)==nil,"all voice prerequisites present")
        for missing in [(false,true),(true,false)] {
            check(rows[1].nextStep(connected:missing.0,audio:missing.1) != nil,"missing voice prerequisite")
        }
        check(rows.map(\.configured)==[false,true],"unknown global setting is not ready")
        check(options([.doubao:ready,.weType:w],"ctrl+option+v").map(\.selected)==[true,false],"switch by detected keys")
        check(options([.doubao:w,.weType:w],"ctrl+option+v").allSatisfy{!$0.selected && $0.issue != nil},"ambiguous shortcuts are not selected")
        check(options([.doubao:d],"ctrl+option+n").first?.configured==false,"unverified microphone")
        check(options([.weType:Self()],"ctrl+option+v").first?.issue != nil,"unreadable cannot be selected")
        check(options([.weType:w],"ctrl+option+n").first?.selected==false,"manual shortcut remains unmatched")
        var selection=VoiceSelection()
        let custom="right-ctrl+option+b"
        check(selection.usesManual(custom,options:[]),"manual without supported IMEs")
        check(selection.usesManual(custom,options:rows),"legacy custom with installed IMEs")
        selection.choose(.weType,key:"ctrl+option+v",previous:custom,options:rows)
        check(selection.manualKey==custom && !selection.usesManual(custom,options:rows),"retain custom when switching away")
        selection.choose(nil,key:custom,previous:"ctrl+option+v",options:rows)
        let domain="VoiceSettingsTests."+UUID().uuidString
        if let defaults=UserDefaults(suiteName:domain) {
            defer {defaults.removePersistentDomain(forName:domain)}
            selection.save(to:defaults)
            let restored=VoiceSelection(defaults:defaults)
            check(restored.manualKey==custom && restored.usesManual(custom,options:rows),"manual survives relaunch")
        } else {check(false,"create isolated preferences")}
        let manualRows=VoiceOption.make(apps:[.doubao:url],settings:[.doubao:ready],shortcut:"ctrl+option+n",switchKey:"ctrl+option+k",source:selection.source)
        check(!manualRows[0].selected,"detection does not override explicit manual selection")
        check(VoiceSelection.manualConflict("ctrl+option+n",settings:[.doubao:ready],switchKey:"ctrl+option+k") != nil,"manual global conflict")
        ready.global=false
        check(VoiceSelection.manualConflict("ctrl+option+n",settings:[.doubao:ready],switchKey:"ctrl+option+k")==nil,"non-global IME does not block manual setup")
        check(w.issue(for:.weType,all:[.doubao:d],switchKey:"ctrl+option+k")==nil,"distinct voice keys")
        check(w.issue(for:.weType,all:[.doubao:w],switchKey:"ctrl+option+k") != nil,"duplicate voice keys")
        check(w.issue(for:.weType,all:[:],switchKey:"right-ctrl+option+v") != nil,"handover conflict")
    }
}
