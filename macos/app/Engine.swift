import Foundation
import Darwin
import CryptoKit
import os
struct ConnectionState {
    var message="正在查找设备…",device="",address="",paired=false,connected=false,recording=false
    var devices:[DiscoveredDevice]=[],canPair=false,paused=false
    var transport=ConnectionTransport.wifi,bluetoothStatus=""
    var bluetoothLinkActive=false,connectionRequestActive=false,waitingForConfirmation=false,wifiConnected=false,bleConnected=false
    var bluetoothPairingRepairRequired=false
    var phase=ConnectionPhase.searching,detail="",connectionNotice=""
    var canSwitch=false
    var permission=false,audio=false,packets=0,dropped=0,error=""
    var computerManagement=false
    var powerAvailable=false,powerLoading=false,powerError=""
    var powerSnapshot:PowerSnapshot?
}

final class Engine {
    private let voiceLog=Logger(subsystem:"io.github.vibecompanion.mac",category:"voice")
    private let work=DispatchQueue(label:"vibe.network")
    private var inputPermitted:Bool {keyboard.inputReady}
#if VIBE_VOICE_BENCH
    private var benchRun:VoiceBenchRun?
    func attachVoiceBench(_ run:VoiceBenchRun) {
        work.async {
            self.benchRun=run
            run.send={ [weak self] body in
                guard let self,self.authenticated else{return false}
                var command=body;command["token"]=self.token
                guard let packet=self.encode(command,type:2) else{return false}
                return self.submit(packet,over:self.ownerLinks,delivery:.mirror)
            }
        }
    }
#endif
    private let bleEnabled:Bool
    private let lanEnabled:Bool
    private let keyboard:Shortcut
    private let output:VoicePCMOutput
    private let inputCommands=InputCommands()
    private lazy var voice=makeVoiceSession()
    private var voiceTimer:DispatchSourceTimer?
    private var active:Bool {voice.active}
    private var socketFD:Int32 = -1
    private var localPort:UInt16=0,socketGeneration=0
    private var reader:DispatchSourceRead?,timer:DispatchSourceTimer?
    private var peer:sockaddr_in?,device="",token="",candidateToken=""
    private var discovery=DeviceDiscovery(),lastDiscovery=Date.distantPast
    private var clientID=""
    private var bluetooth:BluetoothLink?
    private var transport=ConnectionTransport.wifi
    private var transportPolicy=TransportPolicy()
    private var dualControl:DualControl?
    // Discovery is mutable and public. Pin owner traffic to the individual
    // attachments which actually received an authorized device hello.
    private var authorizedWiFi:sockaddr_in?
    private var trustedWiFi:sockaddr_in?,trustedBLE=false
    private var voiceEventScope=""
    private var audioAvailable=false,audioProbeBusy=false,audioProbeGeneration=0
    private var lastAudioProbe=Date.distantPast,lastAudioUI:TimeInterval=0
    private var authenticated=false,pairing=false,running=false,tearingDown=false
    private let lifecycle=EngineLifecycle()
    private var paused:Bool {get{lifecycle.userPaused} set{lifecycle.userPaused=newValue}}
    private var powerSuspended:Bool {lifecycle.isSuspended}
    var connectionPaused:Bool {lifecycle.userPaused}
    private var connectionRequest="",requestStarted=Date.distantPast,lastRequest=Date.distantPast,connectIntent=false
    private var requestDelivered=false
    private var waitingForOwner=false
    private lazy var computerSwitch=makeComputerSwitch()
    private var fastSwitchUntil:TimeInterval=0
    private var switchResultUntil:TimeInterval=0
    var onSwitchResult:((String)->Void)?
    private var ownerEpoch:UInt32=0,ownerBoot:UInt32=0
    private var noticeUntil:TimeInterval=0
    private var wifiLastSeen=Date.distantPast,bleLastSeen=Date.distantPast
    private var connectionMessage="",searchStarted=Date()
    private var lastSeen=Date.distantPast,lastBeacon=Date.distantPast
    private var pending:[String:(body:[String:Any],tries:Int,at:Date,kind:String)]=[:]
    private var state=ConnectionState()
    private var shortcut="ctrl+option+v"
    private var recentEvents:[Int]=[]
    private var bootID:Int?
    private var settingsRevision:UInt32?
    private var weatherCapable=false,weatherJob:WeatherFetch?,weatherLocation:WeatherLocation?,weatherGeneration=0,weatherHasAir=false
    // The device downloads OTA independently after a manual check. Older
    // firmware does not send an install-finished event, so cover the download
    // deadline and first-boot validation even if the radio link disappears.
    private var desktopRestartAfter:TimeInterval = 0
    var blocksDesktopRestart:Bool {
        work.sync {
            active || inputCommands.pendingCount != 0 || pairing || !connectionRequest.isEmpty ||
            powerSuspended || computerSwitch.requesting || computerSwitch.yielding ||
            radioPlayback != nil || radioDelivery != nil || radioTransfer != nil ||
            !pending.isEmpty || firmwareJob != nil || firmwareResult != nil || firmwareRelay.active ||
            ProcessInfo.processInfo.systemUptime < desktopRestartAfter
        }
    }
    private var firmware = FirmwareSchedule()
    private var relayVersion:String?
    private var relayOffered=false
    private lazy var firmwareRelay:FirmwareRelay={
        let relay=FirmwareRelay(queue:work)
        relay.onEnd={ [weak self] in self?.bluetooth?.discardFirmware() }
        return relay
    }()
    private var firmwareJob: Task<Void,Never>?
    private var firmwareResult: (body:[String:Any], attempts:Int, deadline:Date)?
    private var nextWeather=Date.distantPast
    private var agentCapable=false,agentMulti=false,computerManagement=false
    private var computers:[PairedComputer]=[],computerRevision=""
    var onComputers:(([PairedComputer],String,String)->Void)?
    private var quotaCapable=false,quotaSamples:[AgentID:AgentQuotaSample]=[:],quotaSent:[AgentID:(String,Date)]=[:]
    private var quotaProgress:[AgentID:(sample:String,next:Int)]=[:]
    private var quotaDispatchAt=Date.distantPast
    private var quotaClears:[AgentID:[String:Any]]=[:]
    var onQuotaReconnect:(()->Void)?
    private var quotaAcceptanceReply:(([String:Any])->Void)?
    private var deviceStandby=false,lastReadiness=""
    private var powerHistory:PowerHistoryStore?
    private var powerSamples=PowerSampleSchedule()
    private var peerTimeout:TimeInterval { ConnectionTiming.sessionTimeout }
    private var agentPending:[String:(body:[String:Any],expires:Date,at:Date,tries:Int)]=[:]
    var onAgentResult:((String)->Void)?
    private var radioPlayback:RadioPlayback?
    private var radioDelivery:RadioDelivery?
    private var radioActivity:NSObjectProtocol?
    private var radioProgressAt=Date.distantPast
    private var radioTickAt=Date.distantPast,radioMaxTickGap=0.0
    private var radioClock:DispatchSourceTimer?
    private var radioFailureSent=false
    private var radioReportAt=Date.distantPast
    private var radioTransfer:RadioListTransfer?
    var onRadio:(([RadioStation],Int,Int,String)->Void)?
    var onRadioLoading:((Bool)->Void)?
    var onRadioVerified:((String)->Void)?
    var onState:((ConnectionState)->Void)?
    var onSettings:((DeviceSettings,String)->Void)?
    var onResult:((Bool,String)->Void)?
    init(preview:Bool=false,lanEnabled:Bool=true,bleEnabled:Bool=true,connectionPaused:Bool=false,keyboard:Shortcut=Shortcut(),output:VoicePCMOutput=AudioSink()) {
        self.keyboard=keyboard;self.output=output;self.lanEnabled=lanEnabled;self.bleEnabled=bleEnabled
        inputCommands.postEnter={ [weak self] in
            guard let self,!self.powerSuspended,self.authenticated,!self.paused else {return false}
            return self.keyboard.enter()
        }
        inputCommands.log={ [weak self] message in self?.voiceLog.notice("\(message,privacy:.public)") }
        lifecycle.userPaused=connectionPaused
#if !VIBE_VOICE_BENCH
        if !preview {powerHistory=PowerHistoryStore()}
#endif
        if preview { return }
        clientID=ComputerIdentity.load()
        device=UserDefaults.standard.string(forKey:"device") ?? ""
        transport=ConnectionTransport(rawValue:UserDefaults.standard.string(forKey:"connectionTransport") ?? "wifi") ?? .wifi
        token=PairingStore.load(device) ?? ""
        shortcut=UserDefaults.standard.string(forKey:"shortcut") ?? "ctrl+option+v"
    }
    func start() { work.async {self.startNow()} }
    private func startNow() {
        guard !running,!powerSuspended else { return }
        running=true
        keyboard.resume(if:{!self.powerSuspended})
        if bleEnabled {
        let ble=BluetoothLink(queue:self.work);self.bluetooth=ble
        ble.onFound={ [weak self,weak ble] id,identifier,connectable in
            guard let self=self,!self.powerSuspended else { return }
            self.discovery.foundBLE(id,identifier:identifier,connectable:connectable)
            if id==self.device,!self.paused,(!self.token.isEmpty || !self.connectionRequest.isEmpty) {
                if connectable { ble?.connect(id) }

            }
            self.publish()
        }
        ble.onPacket={ [weak self] id,data in
            guard let self=self,!self.powerSuspended,id==self.device else { return }
            self.processPacket(data,from:Self.bleEndpoint,viaBLE:true);self.publish(force:data.first != 1 && data.first != 6)
        }
        ble.onReady={ [weak self] in
            guard let self=self,!self.powerSuspended,!self.paused else { return }
            self.bleLastSeen = .distantPast;self.trustedBLE=false
            if self.peer==nil { self.peer=Self.bleEndpoint }
            if !self.token.isEmpty { self.beacon(broadcast:false) }
            self.sendConnectionRequest();self.lastBeacon=Date();self.publish()
        }
        ble.onDisconnected={ [weak self] message in
            guard let self=self,!self.powerSuspended else { return }
            self.trustedBLE=false;self.bleLastSeen = .distantPast;self.updateTransport()
            self.voiceLog.info("BLE reconnect: \(message,privacy:.public)")
            self.publish()
        }
        ble.onAuthenticationFailed={ [weak self] message in
            guard let self=self,!self.powerSuspended else { return }
            self.trustedBLE=false;self.bleLastSeen = .distantPast;self.updateTransport()
            self.voiceLog.info("BLE authentication: \(message,privacy:.public)")
            self.publish()
        }
        ble.onStatus={ [weak self] status in
            guard let self=self,!self.powerSuspended else { return }
            self.voiceLog.info("BLE status: \(status,privacy:.public)")
            self.publish()
        }
        ble.onPairingRepairChanged={ [weak self] id,required in
            guard let self=self,!self.powerSuspended else {return};self.setBluetoothPairingRepair(id,required:required)
        }
        }
        self.startTimer();self.open()
    }
    private static var bleEndpoint:sockaddr_in {
        var address=sockaddr_in();address.sin_family=sa_family_t(AF_INET);address.sin_port=LANSocket.discoveryPort.bigEndian
        address.sin_addr.s_addr=inet_addr("127.0.0.1");return address
    }
    private func publish(force:Bool=true) {
        let now=ProcessInfo.processInfo.systemUptime
        if !force && now-lastAudioUI<0.2 {return};lastAudioUI=now
        state.device=device;state.connected=authenticated && peer != nil && Date().timeIntervalSince(lastSeen)<peerTimeout
        state.devices=discovery.visible();state.paused=paused;state.transport=transport;state.bluetoothLinkActive=bluetooth?.isActive ?? false
        state.computerManagement=authenticated && computerManagement
        state.canPair=false;state.connectionRequestActive = !connectionRequest.isEmpty
        state.waitingForConfirmation = state.connectionRequestActive && requestDelivered
        state.wifiConnected=authenticated && Date().timeIntervalSince(wifiLastSeen)<ConnectionTiming.linkFresh
        state.bleConnected=authenticated && Date().timeIntervalSince(bleLastSeen)<ConnectionTiming.linkFresh
        state.paired = !token.isEmpty && authenticated;state.recording=active
        if !powerSuspended {state.audio=audioAvailable}
        let selected=device,available=state.devices.contains{$0.id==device}
        if !selected.isEmpty && !available {
            state.devices.append(DiscoveredDevice(id:selected,endpoint:sockaddr_in(),paired:!token.isEmpty,busy:false,selection:false,seen:.distantPast))
        }
        state.bluetoothStatus=bluetooth?.availabilityMessage ?? ""
        state.canSwitch = !token.isEmpty && !device.isEmpty && !state.connected && available && !state.connectionRequestActive && !computerSwitch.requesting && !computerSwitch.yielding
        if now>=noticeUntil {state.connectionNotice=""}
        let presentation=ConnectionPresentation.resolve(selected:!selected.isEmpty,available:available,hasDevices:!state.devices.isEmpty,
            connected:state.connected,recording:active,paused:paused,occupied:waitingForOwner,
            requesting:state.connectionRequestActive,confirmation:state.waitingForConfirmation,
            switching:computerSwitch.requesting || computerSwitch.yielding,trusted:!token.isEmpty,
            searchAge:Date().timeIntervalSince(searchStarted),notice:connectionMessage)
        state.phase=presentation.phase;state.message=presentation.title;state.detail=presentation.detail
        var copy=state
        DispatchQueue.main.async {
            copy.permission=self.inputPermitted
            self.onState?(copy)
        }
    }
    private func startTimer() {
        guard timer==nil else { return }
        let clock=DispatchSource.makeTimerSource(queue:work)
        clock.schedule(deadline:.now(),repeating:.milliseconds(500),leeway:.milliseconds(100))
        clock.setEventHandler { [weak self] in self?.tick() };timer=clock;clock.resume()
    }
    private func probeAudio(force:Bool=false) {
        guard running,!powerSuspended,!audioProbeBusy,force || Date().timeIntervalSince(lastAudioProbe)>=1 else {return}
        audioProbeBusy=true;lastAudioProbe=Date();let expected=audioProbeGeneration
        DispatchQueue.global(qos:.utility).async { [weak self] in
            guard let self=self,!self.powerSuspended else {return}
            let available=AudioSink.deviceUID() != nil
            self.work.async {
                guard self.running,!self.powerSuspended,self.audioProbeGeneration==expected else {return}
                self.audioProbeBusy=false
                if self.audioAvailable != available {self.audioAvailable=available;self.lastBeacon = .distantPast;self.publish()}
            }
        }
    }
    private func open() {
        startTimer()
        guard lanEnabled else { publish();return }
        guard socketFD<0 else { return }
        let connection:LANSocket
        do { connection=try LANSocket.open() } catch { state.error=error.localizedDescription;publish();return }
        let fd=connection.descriptor;socketFD=fd;localPort=connection.port;state.error=""
        lastBeacon = .distantPast;socketGeneration+=1;let opened=socketGeneration
        let source=DispatchSource.makeReadSource(fileDescriptor:fd,queue:work)
        source.setEventHandler { [weak self] in guard let self=self,self.socketGeneration==opened else { return };self.receive() };source.setCancelHandler { Darwin.close(fd) };reader=source;source.resume()
        publish()
    }
    func retry(resume:Bool=true) { work.async { self.retryNow(resume:resume) } }
    private func retryNow(resume:Bool) {
        guard running,!powerSuspended else { return }
        guard resume || !paused else { publish();return }
        probeAudio(force:true)
        paused=false;connectionMessage="";state.error="";searchStarted=Date();lastDiscovery = .distantPast;lastBeacon = .distantPast
        if socketFD<0 { open() }
        bluetooth?.scan()
        if !device.isEmpty && !token.isEmpty { bluetooth?.connect(device,resetBackoff:resume) }
        beacon(broadcast:true)
        if peer != nil && !token.isEmpty { beacon(broadcast:false) }
        publish()
    }
    func selectDevice(_ id:String,via preference:ConnectionTransport?=nil) { work.async {
        self.selectDeviceNow(id,preference:preference)
    } }
    private func setBluetoothPairingRepair(_ id:String,required:Bool) {
        guard id==device else { return };state.bluetoothPairingRepairRequired=required;publish()
    }
    func retryBluetooth() { work.async {
        guard self.running,!self.powerSuspended,!self.device.isEmpty else { return }
        self.paused=false
        self.waitingForOwner=false
        if !self.authenticated { self.connectIntent=true;self.connectionMessage="正在连接蓝牙…" }
        if !self.authenticated && self.connectionRequest.isEmpty && self.token.isEmpty { self.beginConnectionRequest() }
        self.bluetooth?.scan();self.bluetooth?.connect(self.device,resetBackoff:true);self.publish()
    } }
    func switchToThisComputer() {work.async {
        guard self.switchResultUntil==0 else{return}
        self.switchResultUntil=ProcessInfo.processInfo.systemUptime+15
        guard self.running,!self.powerSuspended else {self.switchNotice("连接尚未就绪，请稍后再试");return}
        guard !self.device.isEmpty else {self.switchNotice("请先在 App 中连接设备");return}
        if self.authenticated {self.switchNotice("Vibe伴侣已在本机使用");return}
        guard let found=self.discovery.devices[self.device],found.hasWiFi || found.hasBLE else {self.switchNotice("设备未上线，暂时无法切换");return}
        self.selectDeviceNow(self.device,reportSwitchResult:true)
    }}
    private func selectDeviceNow(_ id:String,reportSwitchResult:Bool=false,preference:ConnectionTransport?=nil) {
        guard running,!powerSuspended,let found=discovery.devices[id],found.hasWiFi || found.hasBLE else { return }
        switchResultUntil=reportSwitchResult ? ProcessInfo.processInfo.systemUptime+15:0
        computerSwitch.reset();fastSwitchUntil=0;ownerBoot=0;ownerEpoch=0
        cancelConnectionRequest()
        if authenticated { sendDisconnect() }
        bluetooth?.disconnect();disconnect("已切换设备");
        if device != id {computers=[];computerRevision="";DispatchQueue.main.async{self.onComputers?([],"","")}}
        device=id;token=PairingStore.load(id) ?? ""
        transport=found.hasWiFi && !(found.hasBLE && preference == .bluetooth) ? .wifi : .bluetooth
        state.powerSnapshot=nil;state.bluetoothPairingRepairRequired=false;state.bluetoothStatus="";candidateToken="";waitingForOwner=false;peer=transport == .wifi ? found.endpoint : Self.bleEndpoint
        paused=false;connectionMessage="";connectIntent=true
        state.connectionNotice="";noticeUntil=0
        if !token.isEmpty {fastSwitchUntil=ProcessInfo.processInfo.systemUptime+8}
        if found.hasBLE { bluetooth?.connect(id,resetBackoff:true) }
        if token.isEmpty { beginConnectionRequest() } else { beacon(broadcast:false) }
        publish()
    }
    func cancelConnection() { paused=true;work.async {
        self.switchResultUntil=0
        self.computerSwitch.reset();self.fastSwitchUntil=0;self.cancelConnectionRequest();self.paused=true;self.bluetooth?.disconnect();self.disconnect("已取消连接");self.connectionMessage="已取消连接";self.publish()
    } }
    private func cancelConnectionRequest() {
        if !connectionRequest.isEmpty { sendOnAvailableLinks(connectionBody(type:"connection.cancel")) }
        pending=pending.filter{$0.value.kind != "pair"}
        connectionRequest="";requestDelivered=false;pairing=false;candidateToken="";connectIntent=false
    }
    private func beginConnectionRequest(retainCredential:Bool=false) {
        guard connectionRequest.isEmpty else { return }
        if !retainCredential {token=""}
        candidateToken=PairingStore.random();connectionRequest=UUID().uuidString.lowercased()
        requestDelivered=false;requestStarted=Date();lastRequest = .distantPast;pairing=true;connectionMessage="正在请求连接…";sendConnectionRequest()
    }
    private func connectionBody(type:String)->[String:Any] {
        ["type":type,"device":device,"client":clientID,"request":connectionRequest,
         "digest":SHA256.hash(data:Data(candidateToken.utf8)).map{String(format:"%02x",$0)}.joined(),"name":ComputerIdentity.displayName]
    }
    private func sendConnectionRequest() {
        guard !connectionRequest.isEmpty,!pending.values.contains(where:{$0.kind=="pair"}) else { return }
        sendOnAvailableLinks(connectionBody(type:"connection.request"));lastRequest=Date()
    }
    private func updateTransport() {
        let previous=transport
        let severe=active && !voice.isDraining && voice.usesLegacy && voice.hasSevereLegacyLoss(now:Date())
        guard let change=transportPolicy.select(current:transport,wifi:wifiLastSeen,ble:bleLastSeen,now:Date(),
                                               voiceStarted:active && !voice.isDraining && voice.usesLegacy ? voice.startedDate:nil,audio:voice.lastAudioDate,severeLoss:severe) else {return}
        transport=change.transport
        peer=transport == .wifi ? authorizedWiFi:Self.bleEndpoint
        if transport != previous && authenticated && !paused && !token.isEmpty {
            voiceLog.info("Transport changed from=\(previous.rawValue,privacy:.public) to=\(self.transport.rawValue,privacy:.public) reason=\(change.reason,privacy:.public) recording=\(self.active) loss_pct=\(self.voice.legacyLoss.percent)")
            beacon(broadcast:false);lastBeacon=Date()
        }
        voice.resetLegacyLoss()
    }
    private var discoveredLinks:ControlLinks {
        // Do not redirect a live unicast heartbeat when a public discovery
        // reply for this ID arrives from a different address.
        let pinned=Date().timeIntervalSince(wifiLastSeen)<ConnectionTiming.linkFresh ? authorizedWiFi:nil
        let endpoint=pinned ?? discovery.devices[device].flatMap{$0.hasWiFi ? $0.endpoint:nil}
        return ControlLinks(wifi:socketFD>=0 ? endpoint:nil,bluetooth:bluetooth?.isActive==true)
    }
    private var ownerLinks:ControlLinks {
        let now=Date()
        return ControlLinks(wifi:authenticated && socketFD>=0 && now.timeIntervalSince(wifiLastSeen)<ConnectionTiming.linkFresh ? authorizedWiFi:nil,
                            bluetooth:authenticated && bluetooth?.isActive==true && now.timeIntervalSince(bleLastSeen)<ConnectionTiming.linkFresh)
    }
    private var notificationLinks:ControlLinks {
        let found=discovery.devices[device]
        return ControlLinks(wifi:socketFD>=0 && found?.hasWiFi==true ? trustedWiFi:nil,
                            bluetooth:trustedBLE && bluetooth?.isActive==true)
    }
    @discardableResult private func submit(_ packet:Data,over links:ControlLinks,delivery:ControlLinks.Delivery,voice:Bool=false)->Bool {
        guard !powerSuspended || tearingDown else {return false}
        return links.submit(delivery,lan:{LANSocket.send(packet,from:socketFD,to:$0)},ble:{bluetooth?.send(packet,voice:voice)==true})
    }
    @discardableResult private func sendOnAvailableLinks(_ body:[String:Any],type:UInt8=2,voice:Bool=false)->Bool {
        guard let packet=encode(body,type:type) else{return false}
        return submit(packet,over:voice ? ownerLinks:discoveredLinks,delivery:.mirror,voice:voice)
    }
    @discardableResult private func sendControl(_ body:[String:Any],attempt:Int=0)->Bool {
        guard let packet=encode(body,type:2) else{return false}
        let links=body["type"] as? String=="pair" ? discoveredLinks:ownerLinks
        let delivery=ControlLinks.delivery(body,primary:transport,attempt:attempt)
        return submit(packet,over:links,delivery:delivery)
    }
    private func sendDisconnect() {
        var body:[String:Any]=["type":"pc.disconnect","token":token,"id":UUID().uuidString]
        dualControl?.bind(&body);sendControl(body)
    }
    func disconnectDevice() { paused=true;work.async { [self] in
        self.switchResultUntil=0
        self.computerSwitch.reset();self.fastSwitchUntil=0
        if self.authenticated { self.sendDisconnect() }
        self.cancelConnectionRequest();self.paused=true;self.disconnect("已断开");self.connectionMessage="已断开";self.publish()
        if self.bluetooth?.isActive==true { self.bluetooth?.disconnect(after:0.5) { [weak self] in self?.paused==true } }
    } }
    func unpairDevice() { work.async {
        self.computerSwitch.reset();self.fastSwitchUntil=0
        guard self.authenticated else { return };self.request("pc.unpair",extra:[:])
    } }
    private func encode(_ body:[String:Any],type:UInt8)->Data? {
        var payload=body
        if payload["device"]==nil && type != 3 { payload["device"]=device }
        if payload["client"]==nil && type != 3 { payload["client"]=clientID }
        guard let data=try? JSONSerialization.data(withJSONObject:payload),data.count<=1536 else { return nil }
        var packet=Data([type]);packet.append(data)
        return packet
    }
    private func sendVoiceRepair(_ body:[String:Any],completion:@escaping VoiceRepairCompletion) {
        guard authenticated,!paused,!powerSuspended else {
            completion(.notSubmitted,ProcessInfo.processInfo.systemUptime);return
        }
        var command=body;command["token"]=token
        guard let packet=encode(command,type:2) else {
            completion(.notSubmitted,ProcessInfo.processInfo.systemUptime);return
        }
        let links=ownerLinks,endpoint=links.wifi
        let ble=links.bluetooth ? bluetooth:nil
        guard endpoint != nil || ble != nil else {
            completion(.notSubmitted,ProcessInfo.processInfo.systemUptime);return
        }
        var receipt=VoiceRepairReceipt(wifi:endpoint != nil,bluetooth:ble != nil)
        let finish:(ConnectionTransport,VoiceRepairSubmission,TimeInterval)->Void={leg,result,now in
            if let combined=receipt.complete(leg,result) {completion(combined,now)}
        }
        if let endpoint {
            let result=LANSocket.send(packet,from:socketFD,to:endpoint)
            finish(.wifi,result ? .submitted:.notSubmitted,ProcessInfo.processInfo.systemUptime)
        }
        ble?.sendVoiceRepair(packet) {result,now in finish(.bluetooth,result,now)}
    }
    private func destinations() -> [sockaddr_in] {
        var result:[sockaddr_in]=[];var head:UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&head)==0 {
            var item=head
            while let node=item {
                let iface=node.pointee
                if let addr=iface.ifa_addr,let mask=iface.ifa_netmask,addr.pointee.sa_family==UInt8(AF_INET), iface.ifa_flags & UInt32(IFF_UP|IFF_BROADCAST)==UInt32(IFF_UP|IFF_BROADCAST) {
                    let ip=UnsafeRawPointer(addr).assumingMemoryBound(to:sockaddr_in.self).pointee
                    let net=UnsafeRawPointer(mask).assumingMemoryBound(to:sockaddr_in.self).pointee
                    var b=ip;b.sin_addr.s_addr=ip.sin_addr.s_addr | ~net.sin_addr.s_addr;b.sin_port=LANSocket.discoveryPort.bigEndian
                    if !result.contains(where:{$0.sin_addr.s_addr==b.sin_addr.s_addr}) { result.append(b) }
                }
                item=iface.ifa_next
            }
            freeifaddrs(head)
        }
        if result.isEmpty {
            var all=sockaddr_in();all.sin_len=UInt8(MemoryLayout<sockaddr_in>.size);all.sin_family=sa_family_t(AF_INET);all.sin_addr.s_addr=INADDR_BROADCAST;all.sin_port=LANSocket.discoveryPort.bigEndian;result.append(all)
        }
        return result
    }
    private func beacon(broadcast:Bool) {
        if !broadcast && computerSwitch.yielding {return}
        var body=LANSocket.beacon(port:localPort,token:broadcast ? "" : token,audioReady:audioAvailable,
            hotkeyReady:self.inputPermitted,epoch:Int(Date().timeIntervalSince1970),tz:TimeZone.current.secondsFromGMT()/60)
        body["computerSwitch"]=true
        if broadcast {
            guard lanEnabled else { return }
            var sent=false
            guard let packet=encode(body,type:3) else{return}
            for dest in destinations() { if LANSocket.send(packet,from:socketFD,to:dest) {sent=true} }
            if !sent && transport == .wifi { voiceLog.info("LAN beacon unavailable; discovery continues") }
        } else if !paused { body["device"]=device;body["client"]=clientID;body["primaryTransport"]=transport.rawValue;body.merge(VoiceCapabilities.advertised){_,new in new};body["radioPCM"]=1;body["radioFormats"]=RadioFormat.supportedMask;sendOnAvailableLinks(body,type:3) }
    }
    func updateAgentQuotas(_ samples:[AgentQuotaSample]) { work.async {
        let next=Dictionary(uniqueKeysWithValues:samples.map{($0.agent,$0)})
        if self.authenticated,self.quotaCapable {
            for (agent,old) in self.quotaSamples where next[agent]==nil {
                self.quotaClears[agent]=["agent":agent.rawValue,"owner":old.owner,"sample":old.id]
                self.quotaSent[agent]=nil
            }
        }
        self.quotaClears=self.quotaClears.filter{next[$0.key]==nil}
        self.pending=self.pending.filter { _,entry in
            guard entry.kind.hasPrefix("quota."),let raw=entry.body["agent"] as? String,let agent=AgentID(rawValue:raw) else{return true}
            if entry.kind=="quota.clear" {return next[agent]==nil}
            return next[agent]?.id==entry.body["sample"] as? String
        }
        self.quotaProgress=self.quotaProgress.filter { next[$0.key]?.id==$0.value.sample }
        self.quotaSamples=next;self.flushQuotas()
    } }
    private func flushQuotas() {
        guard !powerSuspended,authenticated,quotaCapable,!paused,!active,!firmwareRelay.active,pending.isEmpty,radioTransfer==nil,
              Date().timeIntervalSince(lastSeen)<peerTimeout else{return}
        let now=Date()
        guard now>=quotaDispatchAt,transport != .bluetooth || (bluetooth?.queuedWrites ?? 0)==0 || ownerLinks.wifi != nil else{return}
        if let (agent,clear)=quotaClears.first {
            if dualControl != nil {request("quota.clear",extra:clear)}
            else {
                var body=clear;body["type"]="quota.clear";body["token"]=token
                guard sendControl(body) else{return}
            }
            quotaClears[agent]=nil;quotaDispatchAt=now.addingTimeInterval(0.25)
            return
        }
        for (agent,sample) in quotaSamples {
            if let sent=quotaSent[agent],sent.0==sample.id,now.timeIntervalSince(sent.1)<30 {continue}
            let packets=sample.wirePackets(at:now)
            guard !packets.isEmpty else{continue}
            var next=quotaProgress[agent]?.next ?? 0
            while next<packets.count {
                var body=packets[next]
                if dualControl != nil {
                    request("quota.cache",extra:body)
                    quotaDispatchAt=now.addingTimeInterval(0.25)
                    return
                }
                body["type"]="quota.cache";body["token"]=token
                guard sendControl(body) else{break}
                next+=1
                // Quotas are background traffic. One segment per turn leaves
                // control/ingress queues available for settings, diagnostics
                // and station-list synchronization on either transport.
                quotaDispatchAt=now.addingTimeInterval(0.25)
                break
            }
            if next==packets.count {
                quotaSent[agent]=(sample.id,now);quotaProgress[agent]=nil
            } else {
                // Resume after the last accepted packet when the BLE queue drains.
                quotaProgress[agent]=(sample.id,next)
            }
            if now<quotaDispatchAt {return}
        }
    }
    private func acknowledgeQuota(_ reply:[String:Any]) {
        guard let id=reply["id"] as? String,let entry=pending[id],entry.kind.hasPrefix("quota.") else{return}
        pending[id]=nil
        guard entry.kind=="quota.cache",let raw=entry.body["agent"] as? String,let agent=AgentID(rawValue:raw),
              let sample=quotaSamples[agent],sample.id==entry.body["sample"] as? String else{return}
        guard reply["ok"] as? Bool==true else {
            quotaProgress[agent]=nil;quotaDispatchAt=Date().addingTimeInterval(2);return
        }
        let end=(entry.body["offset"] as? Int ?? 0)+AgentQuotaSample.segmentSize
        if end>=sample.items.count {
            quotaSent[agent]=(sample.id,Date());quotaProgress[agent]=nil
        } else {quotaProgress[agent]=(sample.id,end/AgentQuotaSample.segmentSize)}
    }
    func notifyAgent(_ event:AgentEvent) {
        work.async {
            guard !self.powerSuspended,!self.paused,!self.token.isEmpty,
                  (self.authenticated && self.agentCapable) || self.agentMulti else{return}
            guard event.agent != .antigravity || self.agentMulti else { return }
            self.pruneAgentNotifications()
            guard self.agentPending.count<8 else{return}
            let expires=Date(timeIntervalSince1970:event.created+(self.agentMulti ? 120:10))
            guard expires>Date() else{return}
            let name=self.computers.first(where:{$0.id==self.clientID})?.name
            // Older helper processes may still supply uppercase UUIDs.
            let id=event.id.lowercased()
            var body=event.deviceBody
            body.merge(["type":"agent.notify","id":id,"token":self.token,
                        "computerLabel":PairedComputer.label(name?.isEmpty==false ? name!:PairedComputer.localName()),
                        "ttl_ms":self.agentMulti ? 120000:10000,"expires":expires.timeIntervalSince1970]){_,new in new}
            self.agentPending[id]=(body,expires,.distantPast,0)
            self.flushAgentNotifications()
        }
    }
    private func pruneAgentNotifications() {
        let now=Date()
        for (id,entry) in agentPending where now>=entry.expires {agentPending.removeValue(forKey:id)}
    }
    private func flushAgentNotifications() {
        pruneAgentNotifications()
        guard !powerSuspended,!paused,!active,!firmwareRelay.active,
              !computerSwitch.requesting,!computerSwitch.yielding else{return}
        let now=Date()
        for (id,entry) in agentPending {
            if now>=entry.expires {agentPending.removeValue(forKey:id);continue}
            let cadence:TimeInterval=agentMulti ? 5:0.8
            guard now.timeIntervalSince(entry.at)>=cadence else{continue}
            if !agentMulti && entry.tries>=4 {agentPending.removeValue(forKey:id);continue}
            guard authenticated || agentMulti else{continue}
            // Existing attachments only. Sending an alert never starts a BLE
            // connection, changes ownership, or refreshes a voice lease.
            if agentMulti {
                guard let packet=encode(entry.body,type:2) else{agentPending[id]=nil;continue}
                submit(packet,over:notificationLinks,delivery:.mirror)
            } else {sendControl(entry.body,attempt:entry.tries)}
            agentPending[id]=(entry.body,entry.expires,now,entry.tries+1)
        }
    }
    func readComputers() {work.async {
        guard self.authenticated,self.computerManagement,!self.active else {
            DispatchQueue.main.async{self.onComputers?(self.computers,self.computerRevision,"请先结束语音，并将设备切到本机")};return
        }
        self.request("computers.get",extra:[:])
    }}
    func changeComputer(_ row:PairedComputer,revision:String,remove:Bool=false) {work.async {
        guard self.authenticated,self.computerManagement,!self.active else {
            DispatchQueue.main.async{self.onComputers?(self.computers,self.computerRevision,"请先结束语音，并将设备切到本机")};return
        }
        if !remove && !PairedComputer.validName(row.name) {DispatchQueue.main.async{self.onComputers?(self.computers,self.computerRevision,"名称不能为空，最多 48 字节")};return}
        self.request(remove ? "computers.remove":"computers.set",extra:["target":row.id,"revision":revision,
                     "name":row.name,"label":PairedComputer.label(row.name),"alerts":row.alerts])
    }}
    private func tick() {
        guard !powerSuspended else { return }
        let monotonic=ProcessInfo.processInfo.systemUptime
        firmwareRelay.tick()
        computerSwitch.tick(now:monotonic)
        if switchResultUntil>0 && monotonic>=switchResultUntil {emitSwitchResult("暂未完成切换，请重试")}
        if fastSwitchUntil>0 && monotonic>=fastSwitchUntil && !computerSwitch.requesting {
            fastSwitchUntil=0;connectIntent=false
        }
#if VIBE_VOICE_BENCH
        if let run=benchRun {
            let wifi=Date().timeIntervalSince(wifiLastSeen)<3,ble=Date().timeIntervalSince(bleLastSeen)<3
            run.tick(connected:authenticated && (run.plan.transport == .ble || wifi) && (run.plan.transport == .wifi || ble),recording:active)
        }
#endif
        probeAudio()
        if powerHistory != nil,powerSamples.due(now:monotonic,
            connected:authenticated && !paused && state.powerAvailable,
            busy:active || firmwareRelay.active || inputCommands.pendingCount>0 || computerSwitch.requesting || computerSwitch.yielding ||
                 pending.values.contains(where:{$0.kind.hasPrefix("power.")})) {
            request("power.get",extra:[:],kind:"power.sample")
        }
        let now=Date()
        // Fresh connectable advertisements drive automatic BLE attachment via
        // onFound. Do not repeatedly connect to a radio that stopped advertising.
        if radioPlayback != nil && now.timeIntervalSince(radioProgressAt)>12 { stopRadioPlayback() }
        updateTransport()
        if !connectionRequest.isEmpty {
            if now.timeIntervalSince(requestStarted)>55 { cancelConnectionRequest();paused=true;connectionMessage="连接确认已超时，请重试" }
            else if now.timeIntervalSince(lastRequest)>1.5 { sendConnectionRequest() }
        }
        if authenticated && now.timeIntervalSince(lastSeen)>peerTimeout { disconnect("设备已断开，未保存的修改已保留");connectionMessage="正在重新连接…" }
        if now.timeIntervalSince(lastDiscovery)>((authenticated || (waitingForOwner && agentMulti)) ? 10 : 2) {
            beacon(broadcast:true);lastDiscovery=now
        }
        let readiness="\(audioAvailable)/\(self.inputPermitted)/\(TimeZone.current.secondsFromGMT())"
        let changed=readiness != lastReadiness;lastReadiness=readiness
        let busy=active || firmwareRelay.active || radioPlayback != nil || radioTransfer != nil || !pending.isEmpty ||
            inputCommands.pendingCount>0 || computerSwitch.requesting || computerSwitch.yielding
        let interval=StandbyHeartbeat.interval(blank:authenticated && deviceStandby,busy:busy,
                                                wifi:wifiLastSeen,ble:bleLastSeen,now:now)
        if now.timeIntervalSince(lastBeacon)>=interval || (changed && peer != nil) {
            if !paused && peer != nil && !token.isEmpty { beacon(broadcast:false) };lastBeacon=now
        }
        for (id,entry) in pending where now.timeIntervalSince(entry.at)>(entry.kind=="pair" && transport == .bluetooth ? 5 : 1.2) {
            if entry.tries>=(entry.kind=="pair" && transport == .bluetooth ? 18 : 4) {
                pending.removeValue(forKey:id)
                if entry.kind=="pair" {cancelConnectionRequest();paused=true;connectionMessage="连接未完成，请重试"}
                if entry.kind.hasPrefix("computers.") {
                    DispatchQueue.main.async{self.onComputers?(self.computers,self.computerRevision,"读取或保存超时，请刷新后重试")}
                } else if entry.kind.hasPrefix("power.") {
                    if entry.kind != "power.sample" {
                        state.powerLoading=false;state.powerError="读取超时，请重试；下方保留上次读取结果。"
                    }
                } else if entry.kind.hasPrefix("radio.") {cancelRadio("电台同步超时，原列表已保留，请重新读取")}
                else if entry.kind=="weather.cache" {nextWeather=now.addingTimeInterval(60)}
                else if entry.kind.hasPrefix("quota.") {quotaDispatchAt=now.addingTimeInterval(2)}
                else {DispatchQueue.main.async {self.onResult?(false,"设备没有响应，请检查连接后重试")}}
            }
            else {
                if (active || firmwareRelay.active) && entry.kind.hasPrefix("quota.") {continue}
                sendControl(entry.body,attempt:entry.tries)
                pending[id]=(entry.body,entry.tries+1,now,entry.kind)
            }
        }
        flushAgentNotifications()
        checkFirmware()
        deliverFirmwareResult()
        refreshWeather();flushQuotas();publish()
    }
    private func receive() {
        var bytes=[UInt8](repeating:0,count:2048)
        var control=false
        for _ in 0..<32 {
            var from=sockaddr_in();var size=socklen_t(MemoryLayout<sockaddr_in>.size)
            let n=withUnsafeMutablePointer(to:&from) { p in p.withMemoryRebound(to:sockaddr.self,capacity:1) { Darwin.recvfrom(socketFD,&bytes,bytes.count,0,$0,&size) } }
            if n<=0 { break }
            let data=Data(bytes.prefix(n))
            guard from.sin_family==sa_family_t(AF_INET),from.sin_port==LANSocket.discoveryPort.bigEndian else { continue }
            if data.first != 1 && data.first != 6 {control=true}
            processPacket(data,from:from,viaBLE:false)
        }
        publish(force:control)
    }
    private func processPacket(_ data:Data,from:sockaddr_in,viaBLE:Bool) {
        guard !powerSuspended else {return}
        guard let packet=Packet.parse(data) else { return }
        if case .event(let body)=packet,body["event"] as? String=="agent.reply" {
            guard !paused,!token.isEmpty,viaBLE ? trustedBLE : trustedWiFi.map({LANSocket.sameEndpoint($0,from)})==true,
                  let id=body["id"] as? String,agentPending.removeValue(forKey:id.lowercased()) != nil else{return}
            let ok=body["ok"] as? Bool==true
            DispatchQueue.main.async{self.onAgentResult?(ok ? "设备已接收提醒":body["state"] as? String=="disabled" ? "这台电脑的提醒已在设备上关闭":"设备未接受提醒")}
            return
        }
        if case .event(let body)=packet,let event=body["event"] as? String,
           event=="connection.yield" || event=="connection.resume" {
            guard !paused,ownerEpoch>0,
                  viaBLE ? trustedBLE : trustedWiFi.map({LANSocket.sameEndpoint($0,from)})==true else{return}
            if authenticated || computerSwitch.yielding {
                _=computerSwitch.control(body,boot:ownerBoot,owner:ownerEpoch,
                    canYield:authenticated && !active && !firmwareRelay.active && inputCommands.pendingCount==0 &&
                        pending.values.allSatisfy{$0.kind=="power.sample" || $0.kind.hasPrefix("quota.")},
                    now:ProcessInfo.processInfo.systemUptime)
            }
            return
        }
        if case .event(let body)=packet,body["event"] as? String=="connection.reply" {
            guard !paused else{return}
            if !viaBLE { guard let found=discovery.devices[device],LANSocket.sameEndpoint(found.endpoint,from) else { return } }
            if computerSwitch.reply(body) {publish();return}
            guard !connectionRequest.isEmpty,body["request"] as? String==connectionRequest else{return}
            switch body["state"] as? String {
            case "pending":
                if !requestDelivered { requestStarted=Date();requestDelivered=true }
                connectionMessage="请在设备上按上键确认"
                if switchResultUntil>0 {emitSwitchResult("请在设备上确认这台电脑")}
            case "accepted":
                if !pending.values.contains(where:{$0.kind=="pair"}) {
                    peer=from;transport=viaBLE ? .bluetooth : .wifi
                    connectionMessage="正在完成连接…";request("pair",extra:["request":connectionRequest])
                }
            case "denied","expired","cancelled","busy","full":
                let status=body["state"] as? String ?? ""
                let message=status=="full" ? "设备已记住 4 台电脑，请先在其中一台解除配对" : status=="denied" ? "设备已拒绝连接" : status=="busy" ? "设备忙，请稍后重试" : "连接确认已取消或超时"
                cancelConnectionRequest();paused=true;connectionMessage=message;bluetooth?.disconnect()
            default:break
            }
            return
        }
        if case .event(let body)=packet,body["event"] as? String=="device.hello",body["device"] as? String==device,
           !viaBLE,let pinned=authorizedWiFi,Date().timeIntervalSince(wifiLastSeen)<ConnectionTiming.linkFresh,
           !LANSocket.sameEndpoint(pinned,from) {return}
        if case .event(let body)=packet,let found=(viaBLE ? discovery.acceptBLE(body,id:device) : discovery.accept(body,from:from)) {
            guard !paused,found.id==device else { return }
            let advertisedOwner=VoiceControl.unsigned(body["owner"]) ?? 0
            let advertisedBoot=VoiceControl.unsigned(body["boot"]) ?? 0
            if advertisedBoot==ownerBoot,body["authChecked"] as? Bool==true,
               advertisedOwner>0,Int32(bitPattern:advertisedOwner &- ownerEpoch)<0,ownerEpoch != 0 {return}
            if computerSwitch.yielding {
                guard body["authChecked"] as? Bool==true else{return}
                if computerSwitch.ownerHello(authorized:body["authorized"] as? Bool==true,boot:advertisedBoot,owner:advertisedOwner) {return}
            }
            if !token.isEmpty,body["authChecked"] as? Bool==true,body["authorized"] as? Bool==false {
                if body["trusted"] as? Bool==true {
                    if advertisedOwner>0 {ownerBoot=advertisedBoot;ownerEpoch=advertisedOwner}
                    if viaBLE {trustedBLE=true} else {trustedWiFi=from}
                    if connectIntent {
                        if fastSwitchUntil>ProcessInfo.processInfo.systemUptime && body["computerSwitch"] as? Int==1 && advertisedOwner>0 {
                            computerSwitch.begin(boot:advertisedBoot,owner:advertisedOwner,name:ComputerIdentity.displayName,now:ProcessInfo.processInfo.systemUptime)
                        } else {beginConnectionRequest(retainCredential:true)}
                    }
                    else {
                        let message="设备正在其他电脑上使用，空闲后自动连接"
                        let multi=body["agentMulti"] as? Int==1
                        if !waitingForOwner {disconnect(message,preserveAlerts:multi)}
                        agentMulti=multi;waitingForOwner=true;connectionMessage=message
                        if multi {bluetooth?.setNotificationOnly(true)} else {bluetooth?.waitForOwner(device)}
                    }
                } else if connectIntent { beginConnectionRequest() }
                else {
                    let message=found.paired ? "设备已切换到其他电脑" : "设备已解除配对"
                    disconnect(message);paused=true;connectionMessage=message;bluetooth?.disconnect()
                    if !found.paired { PairingStore.remove(device);token="" }
                }
                return
            }
            if token.isEmpty { if peer==nil || !viaBLE { peer=from };return }
            guard body["authorized"] as? Bool==true,body["authChecked"] as? Bool != false else {
                if peer==nil { peer=found.hasWiFi ? found.endpoint : Self.bleEndpoint }
                if Date().timeIntervalSince(lastBeacon)>1 { beacon(broadcast:false);lastBeacon=Date() }
                return
            }
            let channel=DualControl(body)
            let rebooted=bootID != nil && (body["boot"] as? Int) != bootID
            if dualControl != nil && channel==nil && !rebooted {return}
            if rebooted || (dualControl != nil && dualControl != channel) {
                disconnect("设备重新连接，请确认未完成的保存")
            }
            let reconnect = !authenticated
            dualControl=channel
            relayVersion=VoiceControl.unsigned(body["otaRelay"])==1 && VoiceControl.unsigned(body["ota"])==1 &&
                body["authChecked"] as? Bool==true ? body["firmwareVersion"] as? String:nil
            quotaCapable=body["agentQuota"] as? Int==1
            weatherCapable=body["weatherCache"] as? Int==1;agentCapable=body["agentNotify"] as? Int==1;deviceStandby=body["standby"] as? Int==1
            state.powerAvailable=body["powerDiagnostics"] as? Int==1
            if reconnect { recentEvents=[];settingsRevision=nil;quotaSent.removeAll();quotaProgress.removeAll() }
            bootID=body["boot"] as? Int;ownerEpoch=advertisedOwner;ownerBoot=advertisedBoot
            computerSwitch.acquired();fastSwitchUntil=0
            let scope="\(device)/\(bootID ?? -1)"
            if voiceEventScope != scope {voiceEventScope=scope;voice.resetScope();inputCommands.resetScope()}
            inputCommands.strict=body["inputCommands"] as? Int==1
            if let uptime=body["uptimeMs"] as? Double {inputCommands.observe(milliseconds:uptime,now:ProcessInfo.processInfo.systemUptime)}
            agentMulti=body["agentMulti"] as? Int==1;computerManagement=body["computers"] as? Int==1
            bluetooth?.setNotificationOnly(false)
            authenticated=true;waitingForOwner=false;connectIntent=false;lastSeen=Date();connectionMessage=""
            if switchResultUntil>0 {emitSwitchResult("Vibe伴侣已切换")}
            if viaBLE {trustedBLE=true;bleLastSeen=Date()}
            else {trustedWiFi=from;authorizedWiFi=from;wifiLastSeen=Date()}
            if peer==nil || (transport == .bluetooth)==viaBLE {peer=from}
            updateTransport();state.address=transport.title
            if reconnect {
                DispatchQueue.main.async { [weak self] in self?.onQuotaReconnect?() }
            }
            if body["ota"] as? Int == 1 {
                firmware.connect()
                checkFirmware()
            }
            var newer=false
            if let revision=VoiceControl.unsigned(body["settingsRevision"]) {
                newer=settingsRevision.map { Int32(bitPattern:revision &- $0)>0 } ?? true
            }
            if !firmwareRelay.active && (reconnect || newer) && pending.isEmpty { request("config.get",extra:[:]) }
            return
        }
        guard !paused else { return }
        if authenticated {
            guard viaBLE ? bleLastSeen != .distantPast : authorizedWiFi.map({LANSocket.sameEndpoint($0,from)})==true else{return}
            if case .event(let body)=packet,!acceptsReply(body) {return}
            lastSeen=Date();if viaBLE { bleLastSeen=Date() } else { wifiLastSeen=Date() }
            // Accept a recovered audio packet before considering a stall.
            switch packet {case .audio,.voice:break;default:updateTransport()}
        }
        switch packet {
        case .ping:break
        case .audio(let sequence,let pcm):
            guard authenticated else {return}
            voice.acceptLegacy(sequence:sequence,pcm:pcm,now:ProcessInfo.processInfo.systemUptime)
        case .voice(let frame):
            guard authenticated else {return}
#if VIBE_VOICE_BENCH
            benchRun?.received(frame)
#endif
            voice.accept(frame,via:viaBLE ? .bluetooth:.wifi,now:ProcessInfo.processInfo.systemUptime)
        case .event(let body):
            if !authenticated {
                guard pairing,body["event"] as? String=="config.reply",let id=body["id"] as? String,
                      pending[id]?.kind=="pair",viaBLE || discovery.devices[device].map({LANSocket.sameEndpoint($0.endpoint,from)})==true else{return}
                peer=from;transport=viaBLE ? .bluetooth : .wifi
                if body["ok"] as? Bool==true {
                    if viaBLE {trustedBLE=true} else {trustedWiFi=from;authorizedWiFi=from}
                }
            }
            handle(body)
        }
    }

    // Match the transaction, response family and negotiated owner before
    // refreshing a link, consuming an eid or removing the pending request.
    private func acceptsReply(_ body:[String:Any])->Bool {
        guard let event=body["event"] as? String,
              ["config.reply","computers.reply","power.reply","weather.reply","quota.reply","radio.reply","firmware.reply"].contains(event) else{return true}
        if event=="quota.reply",(body["id"] as? String ?? "").isEmpty {return quotaAcceptanceReply != nil}
        guard let id=body["id"] as? String else{return false}
        let request:[String:Any]
        if event=="firmware.reply" {
            guard let result=firmwareResult,result.body["id"] as? String==id else{return false}
            request=result.body
        } else {
            guard let entry=pending[id] else{return false}
            let family=entry.kind=="pc.unpair" || entry.kind=="pair" ? "config" : String(entry.kind.prefix{$0 != "."})
            guard event==family+".reply" else{return false}
            request=entry.body
        }
        return request["dualControl"]==nil || (dualControl?.matches(request)==true && dualControl?.matches(body)==true)
    }

    private func handle(_ body:[String:Any]) {
        if let id=body["eid"] as? Int {
            if recentEvents.contains(id) { return }
            recentEvents.append(id);if recentEvents.count>64 { recentEvents.removeFirst() }
        }
        switch body["event"] as? String ?? "" {
#if VIBE_VOICE_BENCH
        case "fixture.reply":benchRun?.reply(body)
#endif
        case "quota.reply":acknowledgeQuota(body);quotaAcceptanceReply?(body)
        case "firmware.pull","firmware.done":receiveFirmwareRelay(body)
        case "firmware.check":
            if let nonce = VoiceControl.unsigned(body["nonce"]), nonce != 0 {
                desktopRestartAfter = ProcessInfo.processInfo.systemUptime + 420
                checkFirmware(manual: nonce)
            }
        case "firmware.reply":
            if let id = body["id"] as? String, id == firmwareResult?.body["id"] as? String {
                firmwareResult = nil
            }
        case "weather.reply":
            guard let id=body["id"] as? String,let entry=pending[id],entry.kind=="weather.cache" else{return}
            pending.removeValue(forKey:id)
            nextWeather=Date().addingTimeInterval(body["ok"] as? Bool==true && weatherHasAir ? 900:60)
        case "radio.open":
            stopWeather()
            guard !active,let session=body["session"] as? String,let urlText=body["url"] as? String,
                  let url=URL(string:urlText),urlText.utf8.count<=256,let format=RadioFormat(rawValue:body["format"] as? Int ?? 1),
                  let delivery=RadioDelivery(session:session,window:body["window"] as? Int ?? 4,format:format) else { return }
            if radioPlayback?.session != session {
                stopRadioPlayback();radioFailureSent=false;radioDelivery=delivery
                // Radio decodes without a local audio output, so macOS cannot
                // infer that background timers carry live audio. Scope this
                // precision request to the session; never retain it while idle.
                radioActivity=ProcessInfo.processInfo.beginActivity(options:[.userInitiatedAllowingIdleSystemSleep,.latencyCritical],reason:"Streaming audio to FoloToy")
                radioProgressAt=Date();radioTickAt=Date();radioMaxTickGap=0
                let playback=RadioPlayback(session:session,url:url,format:format) { [weak self] in self?.work.async { [weak self] in self?.flushRadioPlayback() } };radioPlayback=playback
                let clock=DispatchSource.makeTimerSource(queue:work)
                clock.schedule(deadline:.now(),repeating:.milliseconds(VoicePolicy.tickMilliseconds),leeway:.milliseconds(3))
                clock.setEventHandler{ [weak self] in
                    guard let self=self,!self.powerSuspended else{return};let now=Date()
                    self.radioMaxTickGap=max(self.radioMaxTickGap,now.timeIntervalSince(self.radioTickAt));self.radioTickAt=now
                    self.flushRadioPlayback()
                };radioClock=clock;clock.resume()
            }
        case "radio.progress":
            if let delivery=radioDelivery,body["session"] as? String==delivery.session {radioProgressAt=Date()}
            radioDelivery?.accept(body)
            if let delivery=radioDelivery {bluetooth?.acknowledgeRadio(session:delivery.nonce,next:delivery.acknowledged,mask:delivery.mask)}
            flushRadioPlayback()
        case "radio.close":
            if body["session"] as? String==radioPlayback?.session { stopRadioPlayback() }
        case "voice.start":
            guard authenticated,!token.isEmpty,!paused,!powerSuspended else {return}
            _=voice.start(body,shortcut:shortcut,now:ProcessInfo.processInfo.systemUptime)
        case "voice.stats":
#if VIBE_VOICE_BENCH
            benchRun?.diagnostics(body)
#endif
            if let radio=body["radio"] as? [Int],radio.count==16,let net=body["net"] as? [Int],net.count==4 {
                let radioText=radio.map{String($0)}.joined(separator:","),netText=net.map{String($0)}.joined(separator:",")
                voiceLog.notice("Device transport radio=[\(radioText,privacy:.public)] net=[\(netText,privacy:.public)] session=\(body["voiceSession"] as? String ?? "",privacy:.public)")
            }
            if let tx=body["tx"] as? [Int],tx.count==10,let session=VoiceSessionEvents.session(body) {
                voiceLog.notice("Device voice frames=\(body["frames"] as? Int ?? -1) duration_ms=\(body["captureMs"] as? Int ?? -1) capture_gap_ms=\(body["captureGapMs"] as? Int ?? -1) send_gap_ms=\(body["sendGapMs"] as? Int ?? -1) stop=\(body["stop"] as? Int ?? -1) wifi_sent=\(tx[0]) ble_sent=\(tx[1]) tx_failed=\(tx[2]) replaced=\(tx[3]) expired=\(tx[4]) repaired=\(tx[5]) ble_pressure=\(tx[6]) pool_total=\(tx[7]) pool_selected=\(tx[8]) ble_result=\(tx[9]) session=\(String(format:"%016llx",session),privacy:.public)")
            }
        case "voice.end":
            if let session=VoiceSessionEvents.session(body),session==voice.identity?.session,
               let at=body["atMs"] as? Double {inputCommands.observe(milliseconds:at,now:ProcessInfo.processInfo.systemUptime)}
            voice.end(body,now:ProcessInfo.processInfo.systemUptime)
        case "key.action":
            guard authenticated,!token.isEmpty,!paused,!powerSuspended else {return}
            inputCommands.receive(body,now:ProcessInfo.processInfo.systemUptime)
        case "radio.verified":
            if let url=body["url"] as? String { DispatchQueue.main.async { self.onRadioVerified?(url) } }
        case "radio.reply":
            guard let id=body["id"] as? String,let entry=pending[id],entry.kind.hasPrefix("radio."),var transfer=radioTransfer else { return }
            pending.removeValue(forKey:id)
            if body["verified"] as? Bool==true,let station=body["station"] as? [String:Any],let url=station["url"] as? String { DispatchQueue.main.async { self.onRadioVerified?(url) } }
            do {
                if try transfer.accept(body) {
                    radioTransfer=nil
                    let source=device
                    DispatchQueue.main.async { self.onRadio?(transfer.stations,transfer.revision,transfer.capacity,source);self.onRadioLoading?(false);if transfer.writing { self.onResult?(true,"电台及顺序已保存到设备") } }
                } else { radioTransfer=transfer;sendRadioStep() }
            } catch { cancelRadio(error.localizedDescription) }
        case "power.reply":
            guard let id=body["id"] as? String,let entry=pending[id],entry.kind.hasPrefix("power.") else { return }
            pending.removeValue(forKey:id);state.powerLoading=false
            if body["ok"] as? Bool==false {
                if entry.kind != "power.sample" {state.powerError=body["error"] as? String ?? "设备忙，请稍后再试"}
                return
            }
            state.powerSnapshot=PowerSnapshot(body);state.powerError=""
            powerSamples.observed(now:ProcessInfo.processInfo.systemUptime)
            if let history=powerHistory,let snapshot=state.powerSnapshot,
               let record=PowerHistoryRecord.make(snapshot,device:device,boot:bootID,transport:transport.rawValue) {
                history.append(record)
            }
        case "config.reply":
            guard let id=body["id"] as? String,let entry=pending[id],entry.kind.hasPrefix("config.") || entry.kind=="pair" || entry.kind=="pc.unpair" else { return }
            pending[id]=nil
            let ok=body["ok"] as? Bool ?? false
            if ok,entry.kind=="pair" {
                token=candidateToken;candidateToken="";connectionRequest="";requestDelivered=false;pairing=false;authenticated=true;waitingForOwner=false;connectIntent=false;lastSeen=Date();connectionMessage=""
                if transport == .wifi { wifiLastSeen=Date() } else { bleLastSeen=Date() }
                if PairingStore.save(token,device:device) { UserDefaults.standard.set(device,forKey:"device") }
                else { state.error="无法保存本地配对信息，重启后需要重新配对。请检查账户文件权限。" }
                beacon(broadcast:false)
            }
            if entry.kind=="pair" { pairing=false;if !ok { connectionMessage=body["error"] as? String ?? "配对失败，请重试" } }
            if ok,entry.kind=="config.get" { authenticated=true;lastSeen=Date();connectionMessage="";UserDefaults.standard.set(device,forKey:"device") }
            if ok,entry.kind=="pc.unpair" {
                if transport == .bluetooth { bluetooth?.disconnect(after:0.3) { [weak self] in self?.paused==true } }
                PairingStore.remove(device);UserDefaults.standard.removeObject(forKey:"device")
                token="";candidateToken="";paused=true;disconnect("已解除配对")
                DispatchQueue.main.async { self.onResult?(true,"已解除配对") };return
            }
            if ok { receiveSettings(body) }
            if ok,entry.kind=="config.get",computerManagement {request("computers.get",extra:[:])}
            if ok,(entry.kind=="config.get" || entry.kind=="pair"),radioTransfer==nil,(body["settings"] as? [String:Any])?["radio_list_version"] as? Int==1 { beginRadioRead() }
            if entry.kind != "config.get" { DispatchQueue.main.async { self.onResult?(ok,ok ? "已保存到设备" : (body["error"] as? String ?? "设备拒绝了这次操作")) } }
        case "computers.reply":receiveComputers(body)
        case "config.changed":
            if !token.isEmpty { receiveSettings(body) }
        default: break
        }
    }
    private func checkFirmware(manual: UInt32 = 0) {
        guard authenticated, !paused, !powerSuspended, firmwareRelay.prepareCheck(manual:manual != 0),
              let generation = firmware.begin(now: Date(), manual: manual) else { return }
        firmwareResult = nil;relayOffered=false
        firmwareJob = FirmwareOffer.start { [weak self] offer in
            self?.work.async { [weak self] in self?.finishFirmware(generation,offer) }
        }
    }
    private func finishFirmware(_ generation: UInt64, _ offer: FirmwareOffer?) {
        guard let nonce = firmware.finish(generation) else { return }
        firmwareJob = nil
        guard authenticated, !paused, !powerSuspended else { return }
        var result: [String:Any] = ["type":"firmware.result", "id":UUID().uuidString,
            "nonce":nonce, "ok":offer != nil, "token":token]
        if let offer {
            result["version"] = offer.version
            result["sha256"] = offer.sha256
            result["size"] = offer.size
            if let current=relayVersion,offer.canRelay,offer.isNewer(than:current) {
                firmwareRelay.offer(offer);relayOffered=true
                result["relay"]=1
            }
        }
        dualControl?.bind(&result)
        firmwareResult = (result, 0, .distantPast)
        deliverFirmwareResult()
    }
    // Isolated from pending config/voice work. Never make an update result
    // hold up an input command, status heartbeat, or the settings queue.
    private func deliverFirmwareResult() {
        guard let result = firmwareResult, authenticated, !paused, !powerSuspended,
              !active, inputCommands.pendingCount == 0, !computerSwitch.yielding,
              Date() >= result.deadline else { return }
        sendControl(result.body,attempt:result.attempts)
        firmwareResult = result.attempts >= 2 ? nil :
            (result.body, result.attempts+1, Date().addingTimeInterval(2))
    }
    private func receiveFirmwareRelay(_ body:[String:Any]) {
        guard authenticated,!paused,!powerSuspended,!computerSwitch.yielding,relayVersion != nil else{return}
        let done=body["event"] as? String=="firmware.done"
        // A reconnect can deliver pulls before the new metadata check. Wait
        // for the signed project's offer instead of rejecting a valid resume.
        guard done || (relayOffered && !active && radioPlayback==nil) else{return}
        let wasActive=firmwareRelay.active
        guard firmwareRelay.handle(body,send:{ [weak self] packet,preferBLE in
            guard let self,self.authenticated,!self.paused,!self.powerSuspended,self.relayVersion != nil,
                  !self.computerSwitch.yielding,!self.active,self.radioPlayback==nil else{return false}
            let links=self.ownerLinks
            // Backpressure on an explicitly requested BLE repair must not
            // bounce all of its blocks straight back to the known-lossy LAN.
            if preferBLE && links.bluetooth {return self.bluetooth?.sendFirmware(packet)==true}
            return links.submit(.first(.wifi),lan:{LANSocket.send(packet,from:self.socketFD,to:$0)},
                                ble:{self.bluetooth?.sendFirmware(packet)==true})
        }) else{return}
        let now=ProcessInfo.processInfo.systemUptime
        desktopRestartAfter=max(desktopRestartAfter,now+120)
        if done {
            let ok=body["ok"] as? Bool==true
            let error=VoiceControl.unsigned(body["error"]) ?? 0
            let percent=min(100,VoiceControl.unsigned(body["percent"]) ?? 0)
            voiceLog.notice("Firmware relay done ok=\(ok) error=\(error) percent=\(percent)")
            state.connectionNotice=ok ? "固件已传输，等待设备重启" : "固件更新失败（\(percent)%），请查看设备提示"
            noticeUntil=now+10
        } else if !wasActive {
            firmwareResult=nil;stopWeather()
            pending=pending.filter{!$0.value.kind.hasPrefix("quota.") && $0.value.kind != "power.sample"}
            voiceLog.notice("Firmware relay started")
        }
    }
    private func stopWeather() {
        weatherGeneration+=1;weatherJob?.cancel();weatherJob=nil
        pending=pending.filter{$0.value.kind != "weather.cache"}
    }
    private func refreshWeather() {
        guard !powerSuspended,authenticated,!paused,weatherCapable,!active,!firmwareRelay.active,radioPlayback==nil,weatherJob==nil,pending.isEmpty,Date()>=nextWeather,let location=weatherLocation else{return}
        nextWeather=Date().addingTimeInterval(60);weatherGeneration+=1;let expected=weatherGeneration
        weatherJob=WeatherFetch(location:location) { [weak self] result in self?.work.async { [weak self] in
            guard let self=self,!self.powerSuspended,self.weatherGeneration==expected,self.authenticated,self.weatherLocation==location else{return}
            self.weatherJob=nil
            guard !self.active,self.radioPlayback==nil else{return}
            if case .success(let sample)=result {
                self.weatherHasAir=sample["air"] != nil
                self.request("weather.cache",extra:["latitude":location.latitude,"longitude":location.longitude,"city":location.city,"sample":sample])
            }
        } }
    }
    private func stopRadioPlayback() {
        radioClock?.cancel();radioClock=nil;
        if let activity=radioActivity {ProcessInfo.processInfo.endActivity(activity);radioActivity=nil}
        bluetooth?.discardRadio();radioPlayback?.stop();radioPlayback=nil;radioDelivery=nil
    }
    private func flushRadioPlayback() {
        guard !powerSuspended,authenticated,!paused,let playback=radioPlayback,var delivery=radioDelivery else { return }
        while delivery.hasCredit,let block=playback.take() { _=delivery.append(block) }
        let links=ownerLinks
        for (packet,ble) in delivery.packets(now:Date().timeIntervalSince1970,wifi:links.wifi != nil,ble:links.bluetooth,primaryBLE:transport == .bluetooth) {
            if ble { _=bluetooth?.send(packet) }
            else if let endpoint=links.wifi { _=LANSocket.send(packet,from:socketFD,to:endpoint) }
        }
        radioDelivery=delivery
        if Date().timeIntervalSince(radioReportAt)>=5 {
            radioReportAt=Date()
            voiceLog.info("Radio delivery next=\(delivery.next) played=\(delivery.acknowledged) mask=\(delivery.mask) queued=\(playback.queued) retries=\(delivery.retransmissions) ble=\(delivery.preferBLE) nr=\(self.bluetooth?.radioWithoutResponse ?? false) tx=\(self.bluetooth?.queuedWrites ?? 0) timerGapMs=\(Int(self.radioMaxTickGap*1000))")
            radioMaxTickGap=0
        }
        if let error=playback.failure(),delivery.frames.isEmpty,!radioFailureSent {
            radioFailureSent=true
            if let packet=encode(["type":"playback.status","token":token,"session":playback.session,"failed":true],type:2) {
                submit(packet,over:links,delivery:.mirror)
            }
            voiceLog.error("Radio source stopped: \(error,privacy:.private)")
        }
    }
    private func receiveComputers(_ body:[String:Any],removeCredential:(String)->Void={PairingStore.remove($0)}) {
        guard let id=body["id"] as? String,let entry=pending[id],entry.kind.hasPrefix("computers.") else{return}
        let message=body["error"] as? String ?? ""
        guard body["ok"] as? Bool==true else {
            pending.removeValue(forKey:id)
            DispatchQueue.main.async{self.onComputers?(self.computers,self.computerRevision,message)}
            return
        }
        guard let (rows,revision)=PairedComputer.parse(body) else{return}
        pending.removeValue(forKey:id)
        let own=rows.first(where:{$0.id==clientID})
        let removingSelf=entry.kind=="computers.remove" && entry.body["target"] as? String==clientID
        // A truncated or stale list must never revoke a local credential.
        // Removal needs a matching explicit request and a consistent result.
        guard (own==nil)==removingSelf else {
            let saved=computers,previous=computerRevision
            DispatchQueue.main.async{self.onComputers?(saved,previous,"电脑名单不完整，请刷新后重试")}
            return
        }
        computers=rows;computerRevision=revision
        if entry.kind=="computers.get",let own,own.name.isEmpty,!active {
            let name=PairedComputer.localName()
            request("computers.identify",extra:["target":clientID,"revision":revision,"name":name,"label":PairedComputer.label(name)]);return
        }
        DispatchQueue.main.async{self.onComputers?(rows,revision,"")}
        if removingSelf {
            removeCredential(device);token="";paused=true;disconnect("已解除这台电脑的配对")
        }
    }
    private func receiveSettings(_ body:[String:Any]) {
        // Two carriers can deliver different revisions out of order. Revision
        // zero follows UInt32.max within a boot. Explicit reads can refresh
        // the UI at the same revision; a mirrored change cannot do so twice.
        let revision=VoiceControl.unsigned(body["settingsRevision"])
        if body["settingsRevision"] != nil && revision==nil {return}
        if let previous=settingsRevision,let revision {
            let delta=Int32(bitPattern:revision &- previous)
            if delta<0 || (delta==0 && body["event"] as? String=="config.changed") {return}
        }
        guard let settings=body["settings"] as? [String:Any],let data=try? JSONSerialization.data(withJSONObject:settings),var prefs=try? JSONDecoder().decode(DeviceSettings.self,from:data),prefs.valid else { return }
        prefs.requireWeather()
        let location=WeatherLocation(prefs)
        if weatherLocation != location {stopWeather();weatherLocation=location;nextWeather = .distantPast}
        if let revision {settingsRevision=revision}
        let value=prefs,source=device;DispatchQueue.main.async { self.onSettings?(value,source) }
    }
    private func makeVoiceSession()->VoiceSession {
        let value=VoiceSession(output:output,shortcut:keyboard)
        value.beforeStart={ [weak self] in
            self?.stopWeather();self?.stopRadioPlayback()
            if self?.firmwareRelay.active==true {self?.bluetooth?.discardFirmware()}
        }
        value.send={ [weak self] body in
            guard let self,self.authenticated,!self.paused,!self.powerSuspended else {return false}
            var command=body;command["token"]=self.token
            return self.sendOnAvailableLinks(command,voice:true)
        }
        value.sendRepair={ [weak self] body,completion in
            guard let self else {completion(.notSubmitted,ProcessInfo.processInfo.systemUptime);return}
            self.sendVoiceRepair(body,completion:completion)
        }
        value.sendFeedback={ [weak self] feedback in
            guard let self,self.authenticated,!self.paused,!self.powerSuspended,
                  let packet=feedback.packet(token:self.token) else{return false}
            return self.submit(packet,over:self.ownerLinks,delivery:.mirror,voice:true)
        }
        value.onProgress={ [weak self] packets,dropped in
            self?.state.packets+=packets;self?.state.dropped+=dropped
        }
        value.onStarted={ [weak self] identity in
            guard let self else {return}
            self.state.error="";self.inputCommands.voiceStarted(identity)
#if VIBE_VOICE_BENCH
            self.benchRun?.voiceBegan(identity)
#endif
            self.startVoiceTimer()
        }
        value.onFinished={ [weak self] result in
            guard let self else {return}
            self.voiceTimer?.cancel();self.voiceTimer=nil
            self.bluetooth?.discardVoiceRepair()
            self.desktopRestartAfter = max(self.desktopRestartAfter,ProcessInfo.processInfo.systemUptime + 10)
            self.inputCommands.voiceFinished(result,now:ProcessInfo.processInfo.systemUptime)
#if VIBE_VOICE_BENCH
            self.benchRun?.ended(result)
#endif
            self.publish()
        }
        value.onError={ [weak self] message in self?.state.error=message }
        value.log={ [weak self] message in self?.voiceLog.notice("\(message,privacy:.public)") }
        return value
    }

    private func startVoiceTimer() {
        voiceTimer?.cancel()
        let timer=DispatchSource.makeTimerSource(queue:work)
        timer.schedule(deadline:.now(),repeating:.milliseconds(VoicePolicy.tickMilliseconds),leeway:.milliseconds(3))
        timer.setEventHandler { [weak self] in
            guard let self,!self.powerSuspended else {return}
            self.voice.tick(now:ProcessInfo.processInfo.systemUptime,permitted:self.inputPermitted)
        }
        voiceTimer=timer;timer.resume()
    }
    private func request(_ type:String,extra:[String:Any],kind:String?=nil) {
        let id=UUID().uuidString
        var body=extra;body["type"]=type;body["id"]=id;body["device"]=device;body["client"]=clientID;body["token"]=type=="pair" ? candidateToken : token
        if type != "pair" {dualControl?.bind(&body)}
        pending[id]=(body,1,Date(),kind ?? type);sendControl(body)
    }
    func save(_ prefs:DeviceSettings,changes:[String:Any]) { work.async {
        guard self.authenticated,prefs.validForSave,!self.token.isEmpty else {
            DispatchQueue.main.async { self.onResult?(false,"设备未连接，请重新连接后保存") };return
        }
        self.request("config.set",extra:["settings":changes])
    } }
    func reload() { work.async { if self.authenticated,!self.token.isEmpty { self.request("config.get",extra:[:]) } } }
    func readPower(reset:Bool=false) {
        work.async {
            guard self.authenticated,self.peer != nil,!self.token.isEmpty,self.state.powerAvailable,!self.state.powerLoading else { return }
            // A manual read/reset supersedes the background read. Its late
            // reply must not replace the user's new measurement window.
            self.pending=self.pending.filter{$0.value.kind != "power.sample"}
            self.state.powerLoading=true;self.state.powerError="";self.request(reset ? "power.reset" : "power.get",extra:[:]);self.publish()
        }
    }
    private func sendRadioStep() {
        guard let transfer=radioTransfer else { return }
        let (type,extra)=transfer.command;request(type,extra:extra)
    }
    private func beginRadioRead() {
        guard authenticated,!token.isEmpty,peer != nil,radioTransfer==nil else { return }
        radioTransfer=RadioListTransfer();DispatchQueue.main.async { self.onRadioLoading?(true) };sendRadioStep()
    }
    private func cancelRadio(_ message:String) {
        guard let transfer=radioTransfer else { return }
        if transfer.writing && authenticated {
            var abort:[String:Any]=["type":"radio.abort","transaction":transfer.transaction,"token":token,"id":UUID().uuidString]
            dualControl?.bind(&abort);sendControl(abort)
        }
        radioTransfer=nil;pending=pending.filter { !$0.value.kind.hasPrefix("radio.") }
        DispatchQueue.main.async { self.onRadioLoading?(false);self.onResult?(false,message) }
    }
    func reloadRadio() { work.async { self.beginRadioRead() } }
    func saveRadio(_ stations:[RadioStation],revision:Int,capacity:Int) {
        work.async {
            guard self.authenticated,self.peer != nil,!self.token.isEmpty,!self.active,self.radioTransfer==nil else { DispatchQueue.main.async { self.onResult?(false,"请等待设备连接及电台读取完成，并结束语音输入") };return }
            do { self.radioTransfer=try RadioListTransfer(stations:stations,revision:revision,capacity:capacity);DispatchQueue.main.async { self.onRadioLoading?(true) };self.sendRadioStep() }
            catch { DispatchQueue.main.async { self.onResult?(false,error.localizedDescription) } }
        }
    }
    func setShortcut(_ spec:String) throws {
        _=try Shortcut.resolve(spec);UserDefaults.standard.set(spec,forKey:"shortcut")
        work.async { self.voice.cancel(reason:"shortcut-changed");self.inputCommands.cancel(now:ProcessInfo.processInfo.systemUptime);self.shortcut=spec }
    }
    private func switchNotice(_ message:String) {
        if switchResultUntil>0 {emitSwitchResult(message)}
        state.connectionNotice=message;noticeUntil=ProcessInfo.processInfo.systemUptime+6;publish()
    }
    private func emitSwitchResult(_ message:String) {
        switchResultUntil=0
        DispatchQueue.main.async { [weak self] in self?.onSwitchResult?(message) }
    }
    private func makeComputerSwitch()->ComputerSwitch {
        let value=ComputerSwitch()
        value.send={ [weak self] body in
            guard let self,!self.powerSuspended,!self.paused,!self.token.isEmpty else{return}
            var command=body;command["token"]=self.token
            guard let packet=self.encode(command,type:2) else{return}
            self.submit(packet,over:self.notificationLinks,delivery:.mirror)
        }
        value.onYield={ [weak self] in
            guard let self else{return}
            self.disconnect("设备正在切换电脑",preserveAlerts:true);self.waitingForOwner=true;self.publish()
        }
        value.onResume={ [weak self] in
            guard let self,self.running,!self.paused,!self.powerSuspended,!self.token.isEmpty else{return}
            // Yield cleared the active peer. BLE-only Macs cannot rely on a
            // later LAN discovery to resume authenticated status beacons.
            // Keep input closed until the device confirms ownership again.
            self.connectionMessage=""
            self.peer=self.trustedBLE ? Self.bleEndpoint:self.trustedWiFi
            if self.peer != nil {
                self.bluetooth?.setNotificationOnly(false)
                self.beacon(broadcast:false);self.lastBeacon=Date()
            }
            self.publish()
        }
        value.onSwitched={ [weak self] in
            guard let self else{return};self.fastSwitchUntil=0;self.connectIntent=false;self.waitingForOwner=false
            self.connectionMessage="";self.beacon(broadcast:false);self.publish()
        }
        value.onApprovalRequired={ [weak self] in
            guard let self else{return};self.fastSwitchUntil=0;self.beginConnectionRequest(retainCredential:true);self.publish()
        }
        value.onNotice={ [weak self] message in
            guard let self else{return};self.fastSwitchUntil=0;self.connectIntent=false;self.switchNotice(message)
        }
        return value
    }
    private func disconnect(_ message:String,preserveAlerts:Bool=false) {
        waitingForOwner=false
        transportPolicy.reset()
        dualControl=nil;authorizedWiFi=nil
        if !preserveAlerts {trustedWiFi=nil;trustedBLE=false}
        firmware.reset();firmwareRelay.reset();relayVersion=nil;relayOffered=false
        firmwareJob?.cancel();firmwareJob=nil;firmwareResult=nil
        stopWeather();weatherLocation=nil;stopRadioPlayback()
        authenticated=false;pairing=false;connectionMessage="";deviceStandby=false;wifiLastSeen = .distantPast;bleLastSeen = .distantPast;state.powerAvailable=false;state.powerLoading=false
        powerSamples.disconnected()
        if !preserveAlerts {agentPending.removeAll();agentMulti=false}
        agentCapable=false;computerManagement=false;quotaCapable=false;quotaSent.removeAll();quotaProgress.removeAll();quotaClears.removeAll()
        cancelRadio(message)
        let interrupted = pending.values.contains{!$0.kind.hasPrefix("quota.") && $0.kind != "power.sample"}
        if pending.values.contains(where:{$0.kind.hasPrefix("computers.")}) {
            let rows=computers,revision=computerRevision
            DispatchQueue.main.async{self.onComputers?(rows,revision,"连接已断开，请重连后刷新")}
        }
        pending.removeAll();peer=nil;state.address="";lastSeen = .distantPast;lastBeacon = .distantPast
        settingsRevision=nil;bootID=nil;recentEvents.removeAll()
        voice.cancel(reason:"disconnected");inputCommands.cancel(now:ProcessInfo.processInfo.systemUptime)
        voiceTimer?.cancel();voiceTimer=nil
        if interrupted { DispatchQueue.main.async { self.onResult?(false,message) } }
    }
    static func testMultiComputerNotifications(_ check:(Bool,String)->Void) {
        let value=Engine(preview:true,keyboard:Shortcut(permissionCheck:{true},eventSink:{_,_,_ in}))
        value.work.sync {
            value.clientID="11111111-1111-1111-1111-111111111111";value.device="aabbccddeeff";value.token=String(repeating:"a",count:64)
            value.agentMulti=true;value.authenticated=false;value.waitingForOwner=true
            var endpoint=sockaddr_in();endpoint.sin_family=sa_family_t(AF_INET);endpoint.sin_port=UInt16(33333).bigEndian;endpoint.sin_addr.s_addr=inet_addr("192.168.1.20")
            _=value.discovery.accept(["event":"device.hello","device":value.device,"paired":true],from:endpoint)
            value.trustedWiFi=endpoint
            let id=UUID().uuidString.lowercased();value.agentPending[id]=(["type":"agent.notify","id":id],Date().addingTimeInterval(120),.distantPast,0)
            let packet=Data([2])+(try! JSONSerialization.data(withJSONObject:["event":"agent.reply","id":id,"ok":true]))
            var foreign=endpoint;foreign.sin_addr.s_addr=inet_addr("192.168.1.21")
            value.processPacket(packet,from:foreign,viaBLE:false);check(value.agentPending[id] != nil,"foreign acknowledgement cannot consume a pending alert")
            value.processPacket(packet,from:endpoint,viaBLE:false)
            check(value.agentPending.isEmpty && !value.authenticated && value.waitingForOwner,"standby acknowledgement never acquires input ownership")
            value.agentPending[id]=([:],Date().addingTimeInterval(-1),.distantPast,0);value.flushAgentNotifications()
            check(value.agentPending.isEmpty,"expired standby alerts are discarded without reconnecting")
            value.paused=true
            value.agentPending[id]=([:],Date().addingTimeInterval(-1),.distantPast,0);value.flushAgentNotifications()
            check(value.agentPending.isEmpty,"expired alerts never occupy queue slots while delivery is suspended")
            value.paused=false
            value.agentPending[id]=([:],Date().addingTimeInterval(120),.distantPast,0)
            value.disconnect("yield",preserveAlerts:true);check(value.agentPending[id] != nil,"input handover retains bounded pending alerts")
            value.disconnect("manual");check(value.agentPending.isEmpty && !value.agentMulti,"manual disconnect clears notification authority")
        }
        var legacy=AgentEvent(agent:.codex,kind:.completed,session:"legacy-helper",key:AgentEvent.digest("legacy"),project:"")
        legacy.id="ABCDEF01-2345-6789-ABCD-EF0123456789"
        value.work.sync {value.agentMulti=true;value.trustedBLE=true;value.token=String(repeating:"a",count:64)}
        value.notifyAgent(legacy)
        value.work.sync {
            let id=legacy.id.lowercased()
            check(value.agentPending[id]?.body["id"] as? String==id,"old helper UUIDs are canonicalized in both wire body and retry queue")
            let packet=Data([2])+(try! JSONSerialization.data(withJSONObject:["event":"agent.reply","id":legacy.id,"ok":true]))
            value.processPacket(packet,from:sockaddr_in(),viaBLE:true)
            check(value.agentPending.isEmpty,"uppercase acknowledgements resolve the canonical pending event")
        }
    }
    static func testFirmwareDispatch(_ check:(Bool,String)->Void) {
        let engine=Engine(preview:true)
        engine.authenticated=true
        engine.token=String(repeating:"a",count:64)
        engine.firmware.connect()
        let generation=engine.firmware.begin(now:Date())!
        engine.handle(["event":"firmware.check","nonce":UInt32.max,"eid":3])
        let sample=FirmwareOffer(version:"1.2.1",sha256:String(repeating:"b",count:64),size:0x352000)
        engine.finishFirmware(generation,sample)
        let result=engine.firmwareResult?.body ?? [:]
        check(result["type"] as? String=="firmware.result" && result["nonce"] as? UInt32==UInt32.max &&
              result["version"] as? String==sample.version && result["sha256"] as? String==sample.sha256 &&
              result["token"] as? String==engine.token && result["url"]==nil && engine.pending.isEmpty,
              "manual firmware query shares automatic work and cannot send an install command")
        engine.handle(["event":"firmware.reply","id":"stale"])
        check(engine.firmwareResult != nil,"unrelated acknowledgements do not suppress a retry")
        engine.handle(["event":"firmware.reply","id":result["id"] as! String])
        check(engine.firmwareResult==nil,"firmware result acknowledged")
        check(engine.blocksDesktopRestart,"manual firmware check protects the independent device install window")
        let stale=engine.firmware.begin(now:Date(),manual:8)!
        engine.disconnect("test")
        engine.finishFirmware(stale,sample)
        check(engine.firmwareResult==nil && !engine.firmware.capable,"disconnect discards stale update results")
    }
    static func testQuotaDispatch(_ check:(Bool,String)->Void) {
        do {
            let receiver=try LANSocket.open(),sender=try LANSocket.open()
            defer {Darwin.close(receiver.descriptor);Darwin.close(sender.descriptor)}
            let engine=Engine(preview:true)
            var endpoint=Self.bleEndpoint;endpoint.sin_port=receiver.port.bigEndian
            engine.device="aabbccddeeff";engine.clientID="11111111-1111-1111-1111-111111111111"
            engine.token=String(repeating:"a",count:64);engine.authenticated=true;engine.quotaCapable=true
            engine.peer=endpoint;engine.socketFD=sender.descriptor;engine.lastSeen=Date();engine.transport = .wifi
            engine.authorizedWiFi=endpoint;engine.wifiLastSeen=Date()
            defer {engine.socketFD = -1}
            let metrics=(0..<9).map {AgentQuotaMetric(label:"window \($0)",remaining:50,minutes:300)}
            engine.quotaSamples[.codex]=AgentQuotaSample(id:"quota-dispatch",agent:.codex,owner:"test",captured:Date(),items:metrics)
            func packets(wait:Bool=false)->[[String:Any]] {
                let deadline=Date().addingTimeInterval(0.25)
                var result=[[String:Any]](),bytes=[UInt8](repeating:0,count:2048)
                while true {
                    let count=Darwin.recv(receiver.descriptor,&bytes,bytes.count,0)
                    if count<=0 {
                        if wait && result.isEmpty && Date()<deadline {Thread.sleep(forTimeInterval:0.001);continue}
                        return result
                    }
                    if let body=(try? JSONSerialization.jsonObject(with:Data(bytes[1..<count]))) as? [String:Any] {result.append(body)}
                }
            }
            engine.pending["foreground"]=([:],1,Date(),"config.get")
            engine.flushQuotas();check(packets().isEmpty,"quota upload waits for foreground configuration")
            engine.pending.removeAll();engine.radioTransfer=RadioListTransfer()
            engine.flushQuotas();check(packets().isEmpty,"quota upload cannot compete with station-list synchronization")
            engine.radioTransfer=nil;engine.flushQuotas()
            let first=packets(wait:true)
            check(first.count==1 && first[0]["offset"] as? Int==0,"one quota segment per dispatch bounds device ingress pressure")
            engine.flushQuotas();check(packets().isEmpty,"immediate callbacks cannot bypass quota pacing")
            engine.quotaDispatchAt = .distantPast;engine.flushQuotas()
            let second=packets(wait:true)
            check(second.count==1 && second[0]["offset"] as? Int==4,"paced upload resumes the same observation at the next segment")
            engine.quotaDispatchAt = .distantPast;engine.flushQuotas()
            let third=packets(wait:true)
            check(third.count==1 && third[0]["offset"] as? Int==8 && engine.quotaSent[.codex]?.0=="quota-dispatch","last segment completes background delivery bookkeeping")
        } catch {check(false,"quota dispatch UDP regression: \(error.localizedDescription)")}
    }
    static func testPowerSampling(_ check:(Bool,String)->Void) {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent("vibe-power-engine-"+UUID().uuidString,isDirectory:true)
        defer {try? FileManager.default.removeItem(at:directory)}
        let engine=Engine(preview:true)
        engine.work.sync {
            engine.device="aabbccddeeff";engine.bootID=123;engine.token=String(repeating:"a",count:64)
            engine.authenticated=true;engine.running=true;engine.peer=Self.bleEndpoint
            engine.state.powerAvailable=true;engine.audioProbeBusy=true;engine.lastSeen=Date()
            engine.powerHistory=PowerHistoryStore(directory:directory)
            _=engine.powerSamples.due(now:ProcessInfo.processInfo.systemUptime-10,connected:true,busy:false)
            engine.tick()
            let request=engine.pending.first!
            check(request.value.kind=="power.sample" && request.value.body["type"] as? String=="power.get","automatic collection uses read-only power.get")
            check(!engine.state.powerLoading,"background collection does not take over the manual UI")
            engine.tick();check(engine.pending.count==1,"pending sample cannot create duplicate polling")
            engine.handle(["event":"power.reply","id":request.key,"battery":89,"voice_ms":800,"uptime_ms":5000])
            check(engine.pending.isEmpty && engine.state.powerSnapshot?.voiceMS==800,"correlated power reply updates the live snapshot once")
        }
        let file=directory.appendingPathComponent("current.jsonl"),deadline=Date().addingTimeInterval(3)
        while Date()<deadline {
            if let data=try? Data(contentsOf:file),data.last==10 {break}
            Thread.sleep(forTimeInterval:0.005)
        }
        let saved=try! Data(contentsOf:file)
        let record=try! JSONSerialization.jsonObject(with:saved) as! [String:Any]
        check(record["battery"] as? Int==89 && record["boot"] as? Int==123,"production reply routing durably records device and boot measurements")
        engine.work.sync {engine.pending["late-background"]=([:],1,Date(),"power.sample")}
        engine.readPower(reset:true)
        engine.work.sync {
            check(engine.pending.values.contains{$0.kind=="power.reset"} && engine.pending["late-background"]==nil,"manual reset supersedes an in-flight background sample")
            engine.handle(["event":"power.reply","id":"late-background","battery":1])
            check(engine.state.powerSnapshot?.battery==89,"late superseded sample cannot overwrite the manual measurement window")
            engine.pending.removeAll();engine.state.powerLoading=false;engine.state.powerError="previous manual read error"
            engine.pending["sample-timeout"]=([:],4,Date().addingTimeInterval(-10),"power.sample")
            engine.tick()
            check(engine.pending.isEmpty && engine.state.powerError=="previous manual read error","automatic timeout stays silent and retains the last snapshot")
            engine.disconnect("power test complete")
        }
    }
    static func testVoiceMerge(_ check:(Bool,String)->Void) {
        VoiceSessionTests.run(check)
        var keys:[UInt16]=[]
        let keyboard=Shortcut(permissionCheck:{true},eventSink:{code,down,_ in if down {keys.append(code)}})
        let engine=Engine(preview:true,keyboard:keyboard,output:TestVoiceOutput())
        engine.work.sync {
            engine.device="aabbccddeeff";engine.authenticated=true;engine.token=String(repeating:"a",count:64)
            var endpoint=Self.bleEndpoint
            endpoint.sin_addr.s_addr=inet_addr("192.0.2.20")
            _=engine.discovery.accept(["event":"device.hello","device":engine.device,"paired":true],from:endpoint)
            engine.authorizedWiFi=endpoint;engine.wifiLastSeen=Date();engine.bleLastSeen=Date()
            let now=ProcessInfo.processInfo.systemUptime
            engine.inputCommands.observe(milliseconds:now*1000,now:now)
            engine.handle(["event":"voice.start","voiceVersion":2,"voiceSession":"0000000000000001", "voiceRequest":1,"eid":1])
            var wire=Data([6,1,0,0,0,0,0,0,0,0,0,0,0])
            wire.append(Data(repeating:0,count:804))
            engine.processPacket(wire,from:endpoint,viaBLE:false)
            engine.processPacket(wire,from:Self.bleEndpoint,viaBLE:true)
            check(engine.state.packets==1,"authenticated Engine routes two carriers through one voice admission")
            wire[1]=2;engine.processPacket(wire,from:endpoint,viaBLE:false)
            check(engine.state.packets==1,"old session cannot enter current playback through Engine routing")
            engine.handle(["event":"voice.end","voiceVersion":2,"voiceSession":"0000000000000001","frames":1.0,"eid":2])
            engine.voice.tick(now:now+VoicePolicy.prefill+0.1)
            check(!engine.active && engine.voiceTimer==nil && !keys.contains(36),"Engine voice completion releases its timer and cannot inject Enter")
            let at=ProcessInfo.processInfo.systemUptime
            let command:[String:Any]=["event":"key.action","action":"enter","inputVersion":1,"command":1,
                "voiceRequest":1,"pressedAtMs":(at-0.06)*1000,"atMs":at*1000,"eid":3]
            for _ in 0..<6 {engine.handle(command)}
            check(keys.filter{$0==36}.count==1,"Engine dispatches one explicit Enter despite mirrored control retries")
            engine.disconnect("test complete")
        }
    }
    static func testDesktopRestart(_ check:(Bool,String)->Void) {
        let engine=Engine(preview:true,keyboard:Shortcut(permissionCheck:{true},eventSink:{_,_,_ in}),output:TestVoiceOutput())
        check(!engine.blocksDesktopRestart,"idle companion permits an update")
        engine.work.sync {
            _=engine.voice.start([:],shortcut:"ctrl+option+v",now:ProcessInfo.processInfo.systemUptime)
        }
        check(engine.blocksDesktopRestart,"voice prevents desktop update")
        engine.work.sync {engine.voice.cancel(reason:"test")}
        check(engine.blocksDesktopRestart,"allow input method to commit after voice release")
        engine.work.sync {engine.desktopRestartAfter=0;engine.pairing=true}
        check(engine.blocksDesktopRestart,"pairing prevents desktop update")
        engine.work.sync {engine.pairing=false;engine.radioTransfer=RadioListTransfer()}
        check(engine.blocksDesktopRestart,"radio transfer prevents desktop update")
        engine.work.sync {engine.radioTransfer=nil}
        check(!engine.blocksDesktopRestart,"completed work permits an update")
    }
    private static func testComputerSwitch(_ check:(Bool,String)->Void) {
        var keys:[UInt16]=[]
        let keyboard=Shortcut(permissionCheck:{true},eventSink:{code,down,_ in if down {keys.append(code)}})
        let owner=Engine(preview:true,keyboard:keyboard,output:TestVoiceOutput())
        let target=Engine(preview:true)
        var switchResults:[String]=[]
        target.onSwitchResult={switchResults.append($0)}
        let id="aabbccddeeff",request=UUID().uuidString.lowercased()
        var lan=Self.bleEndpoint;lan.sin_addr.s_addr=inet_addr("192.0.2.20")
        var hello:[String:Any]=["event":"device.hello","device":id,"paired":true,"authorized":true,"trusted":true,
            "authChecked":true,"computerSwitch":1,"boot":7,"owner":12]
        func feed(_ engine:Engine,_ body:[String:Any]) {
            var bytes=Data([2]);bytes.append(try! JSONSerialization.data(withJSONObject:body))
            engine.processPacket(bytes,from:lan,viaBLE:false)
        }
        owner.device=id;owner.token=String(repeating:"a",count:64);owner.running=true
        feed(owner,hello)
        let yield:[String:Any]=["event":"connection.yield","request":request,"target":UUID().uuidString.lowercased(),"boot":7,"owner":12]
        feed(owner,yield)
        check(owner.authenticated && !owner.computerSwitch.yielding,"pending settings prevent Engine input handover")
        owner.pending.removeAll()
        owner.pending["power-background"]=([:],1,Date(),"power.sample")
        feed(owner,yield)
        check(!owner.authenticated && owner.computerSwitch.yielding && !owner.active && owner.pending.isEmpty,"background power reads cannot block input handover or survive it")
        var publicHello=hello;publicHello["authChecked"]=false;publicHello["authorized"]=false
        feed(owner,publicHello);feed(owner,hello)
        check(owner.computerSwitch.yielding && !owner.authenticated,"public metadata and old authorized replies cannot reopen input during handover")
        var resume=yield;resume["event"]="connection.resume";feed(owner,resume);feed(owner,hello)
        check(owner.authenticated && !owner.computerSwitch.yielding,"aborted handover restores the old Engine session")
        owner.pending.removeAll();feed(owner,yield)
        var occupied=hello;occupied["authorized"]=false;occupied["owner"]=13
        feed(owner,occupied)
        check(owner.waitingForOwner && !owner.authenticated && !owner.computerSwitch.yielding,"committed handover leaves the old Engine in standby")
        target.device=id;target.token=String(repeating:"b",count:64);target.running=true
        feed(target,occupied)
        check(target.waitingForOwner && !target.computerSwitch.requesting,"background standby never requests takeover")
        var sent:[[String:Any]]=[];target.computerSwitch.send={sent.append($0)}
        target.connectIntent=true;target.fastSwitchUntil=ProcessInfo.processInfo.systemUptime+8
        target.switchResultUntil=ProcessInfo.processInfo.systemUptime+15
        feed(target,occupied)
        check(target.computerSwitch.requesting && target.connectionRequest.isEmpty,"explicit trusted switch uses quick handover instead of physical pairing")
        let identity=sent.last!["request"]!
        feed(target,["event":"connection.reply","request":identity,"state":"switched"])
        RunLoop.current.run(until:Date().addingTimeInterval(0.01))
        check(switchResults.isEmpty,"commit acknowledgement alone cannot show a successful-input toast")
        hello["owner"]=14;feed(target,hello)
        RunLoop.current.run(until:Date().addingTimeInterval(0.01))
        check(switchResults==["Vibe伴侣已切换"],"confirmed explicit switch emits one lightweight success result")
        feed(target,hello);RunLoop.current.run(until:Date().addingTimeInterval(0.01))
        check(switchResults.count==1,"background heartbeats cannot repeat the switch toast")
        check(target.authenticated && !target.computerSwitch.requesting && !target.waitingForOwner,"new authorized Engine becomes ready after handover")
        check(keys.isEmpty,"no handover message synthesizes voice keys or Enter")
        owner.disconnect("test complete");target.disconnect("test complete")
    }
    static func testHandoverRecovery(_ check:(Bool,String)->Void) {
        let engine=Engine(preview:true,lanEnabled:false,keyboard:Shortcut(permissionCheck:{true},eventSink:{_,_,_ in}),
                          output:TestVoiceOutput())
        let id="aabbccddeeff"
        engine.device=id;engine.token=String(repeating:"a",count:64);engine.running=true
        engine.discovery.foundBLE(id,identifier:UUID(),connectable:true)
        let hello:[String:Any]=["event":"device.hello","device":id,"paired":true,"authorized":true,
            "trusted":true,"authChecked":true,"computerSwitch":1,"boot":7,"owner":12]
        func feed(_ body:[String:Any]) {
            let packet=Data([2])+(try! JSONSerialization.data(withJSONObject:body))
            engine.processPacket(packet,from:Self.bleEndpoint,viaBLE:true)
        }
        for timeout in [false,true] {
            feed(hello);engine.pending.removeAll()
            let request=UUID().uuidString.lowercased()
            let yield:[String:Any]=["event":"connection.yield","request":request,
                "target":UUID().uuidString.lowercased(),"boot":7,"owner":12]
            feed(yield)
            check(engine.computerSwitch.yielding && engine.peer==nil && engine.trustedBLE &&
                  engine.trustedWiFi==nil && !engine.authenticated,"yield retains only a trusted BLE recovery route")
            var resume=yield;resume["event"]="connection.resume"
            if timeout {engine.computerSwitch.tick(now:ProcessInfo.processInfo.systemUptime+4)}
            else {feed(resume)}
            let firstProbe=engine.lastBeacon
            check(!engine.computerSwitch.yielding && engine.peer?.sin_addr.s_addr==Self.bleEndpoint.sin_addr.s_addr &&
                  firstProbe != .distantPast && !engine.authenticated && engine.pending.isEmpty,
                  "resume or timeout restores status probes before any authorized hello")
            feed(resume)
            check(engine.lastBeacon==firstProbe && !engine.authenticated,"a duplicate resume cannot open input or restart recovery")
            feed(hello)
            check(engine.authenticated && !engine.waitingForOwner && engine.transport == .bluetooth,
                  "a fresh authorized BLE hello restores the original session without a LAN")
        }
        engine.disconnect("test complete")
    }
    static func testComputerRemoval(_ check:(Bool,String)->Void) {
        let engine=Engine(preview:true,keyboard:Shortcut(permissionCheck:{true},eventSink:{_,_,_ in}))
        let own="11111111-1111-1111-1111-111111111111",other="22222222-2222-2222-2222-222222222222"
        engine.clientID=own;engine.device="aabbccddeeff";engine.authenticated=true
        engine.token=String(repeating:"a",count:64)
        let row:[String:Any]=["client":own,"alerts":true,"current":true,"name":"Mac"]
        var removed:[String]=[]
        func reply(_ kind:String,_ target:String,_ ok:Bool,_ rows:[[String:Any]]) {
            let id=UUID().uuidString
            engine.pending[id]=(["target":target],1,Date(),kind)
            let response:[String:Any]=["id":id,"event":"computers.reply","ok":ok,
                "revision":"0123456789abcdef","computers":rows]
            for _ in 0..<2 {engine.receiveComputers(response){removed.append($0)}}
        }
        reply("computers.get","",true,[row])
        reply("computers.get","",true,[])
        reply("computers.set",own,true,[])
        reply("computers.remove",other,true,[])
        reply("computers.remove",own,false,[])
        reply("computers.remove",own,true,[row])
        check(removed.isEmpty && engine.authenticated && !engine.token.isEmpty && engine.computers.first?.id==own,
              "incomplete or conflicting replies preserve the credential and the previous computer list")
        reply("computers.remove",own,true,[])
        check(removed==[engine.device] && engine.token.isEmpty && engine.paused && !engine.authenticated,
              "only a successful self-removal revokes the local credential exactly once")
    }
    static func testSettingsOrder(_ check:(Bool,String)->Void) {
        let engine=Engine(preview:true,keyboard:Shortcut(permissionCheck:{true},eventSink:{_,_,_ in}))
        let id="aabbccddeeff"
        engine.device=id;engine.token=String(repeating:"a",count:64)
        var endpoint=Self.bleEndpoint;endpoint.sin_addr.s_addr=inet_addr("192.0.2.20")
        var hello:[String:Any]=["event":"device.hello","device":id,"paired":true,"authorized":true,
            "trusted":true,"authChecked":true,"boot":7,"owner":12]
        func feed(_ body:[String:Any],ble:Bool=false) {
            let packet=Data([2])+(try! JSONSerialization.data(withJSONObject:body))
            engine.processPacket(packet,from:ble ? Self.bleEndpoint:endpoint,viaBLE:ble)
        }
        func change(_ revision:UInt32?,_ city:String)->[String:Any] {
            var prefs=DeviceSettings();prefs.city=city
            var body:[String:Any]=["event":"config.changed","settings":prefs.object]
            if let revision {body["settingsRevision"]=revision}
            return body
        }
        feed(hello);feed(hello,ble:true);engine.pending.removeAll()
        feed(change(UInt32.max,"A"));feed(change(0,"B"))
        feed(change(UInt32.max,"C"),ble:true);feed(change(0,"D"),ble:true)
        check(engine.settingsRevision==0 && engine.weatherLocation?.city=="B","late and mirrored changes cannot overwrite a wrapped revision")
        hello["settingsRevision"]=UInt32.max;feed(hello,ble:true)
        check(engine.pending.isEmpty,"a delayed hello cannot request a stale settings refresh")
        var reply=change(0,"E");reply["event"]="config.reply"
        engine.receiveSettings(reply)
        check(engine.pending.isEmpty && engine.weatherLocation?.city=="E","an explicit config.get refreshes the current revision")
        feed(change(25,"F"))
        hello["boot"]=8;hello["settingsRevision"]=0;feed(hello)
        check(engine.settingsRevision==nil,"a new boot clears the prior settings generation")
        feed(change(0,"G"));check(engine.weatherLocation?.city=="G","the first change after reboot may use revision zero")
        engine.disconnect("legacy")
        hello["settingsRevision"]=nil;feed(hello)
        feed(change(nil,"H"));feed(change(nil,"I"))
        check(engine.settingsRevision==nil && engine.weatherLocation?.city=="I","unversioned settings still work on legacy firmware")
        engine.disconnect("test complete")
    }
    static func testConnections(_ check:(Bool,String)->Void) {
        testComputerSwitch(check)
        testHandoverRecovery(check)
        testComputerRemoval(check)
        testSettingsOrder(check)
        testDualControl(check)
        let engine=Engine(preview:true)
        engine.clientID="11111111-1111-1111-1111-111111111111";engine.device="aabbccddeeff"
        engine.setBluetoothPairingRepair("112233445566",required:true)
        check(!engine.state.bluetoothPairingRepairRequired,"late BLE repair state from another device is ignored")
        engine.setBluetoothPairingRepair(engine.device,required:true)
        check(engine.state.bluetoothPairingRepairRequired,"lost pairing records expose a repair action for the selected device")
        engine.setBluetoothPairingRepair(engine.device,required:false)
        testTrustedStandby(check)
        var lan=sockaddr_in();lan.sin_family=sa_family_t(AF_INET);lan.sin_port=LANSocket.discoveryPort.bigEndian;lan.sin_addr.s_addr=inet_addr("192.168.1.20")
        let hello:[String:Any]=["event":"device.hello","device":engine.device,"paired":true,"authorized":true,"authChecked":true,"boot":1,"agentNotify":1]
        _=engine.discovery.accept(hello,from:lan)
        engine.discovery.foundBLE(engine.device,identifier:UUID(),connectable:true)
        func feed(_ body:[String:Any],ble:Bool=false) {
            var data=Data([2]);data.append(try! JSONSerialization.data(withJSONObject:body));engine.processPacket(data,from:ble ? Self.bleEndpoint : lan,viaBLE:ble)
        }
        engine.beginConnectionRequest()
        let request=engine.connectionRequest,body=engine.connectionBody(type:"connection.request")
        check(!engine.requestDelivered,"request transmission alone cannot claim the device is awaiting confirmation")
        feed(["event":"connection.reply","request":UUID().uuidString.lowercased(),"state":"pending"])
        check(!engine.requestDelivered,"ignore delivery acknowledgement for another request")
        feed(["event":"connection.reply","request":request,"state":"pending"])
        let deliveredAt=engine.requestStarted
        check(engine.requestDelivered && engine.connectionMessage=="请在设备上按上键确认","matching device acknowledgement enables the physical-confirmation prompt")
        feed(["event":"connection.reply","request":request,"state":"pending"])
        check(engine.requestStarted==deliveredAt,"repeated pending replies cannot extend the approval window")
        check(body["token"]==nil && (body["digest"] as? String)?.count==64,"approval request reveals a commitment, not the credential")
        feed(["event":"connection.reply","request":UUID().uuidString,"state":"accepted"])
        check(engine.pending.isEmpty,"ignore approval for another request")
        feed(["event":"connection.reply","request":request,"state":"accepted"])
        check(engine.pending.count==1 && engine.pending.values.first?.body["request"] as? String==request,"physical acceptance commits the same request")
        feed(["event":"connection.reply","request":request,"state":"accepted"],ble:true)
        check(engine.pending.count==1,"dual-link acceptance cannot create duplicate commits")
        engine.pending=[:];engine.connectionRequest="";engine.pairing=false;engine.token=String(repeating:"a",count:64)
        engine.peer=nil
        var rediscovery=hello;rediscovery["authChecked"]=false;rediscovery["authorized"]=false;feed(rediscovery)
        check(engine.peer != nil && !engine.paused,"rediscovery restores an endpoint before authenticated reconnect")
        feed(hello,ble:true);feed(hello)
        var sleeping=hello;sleeping["standby"]=1;feed(sleeping,ble:true)
        check(engine.deviceStandby,"authenticated blank status enables standby timing")
        feed(rediscovery)
        check(engine.deviceStandby,"anonymous discovery does not change standby timing")
        feed(hello)
        check(!engine.deviceStandby,"legacy firmware without a standby flag keeps normal timing")
        check(engine.authenticated && engine.transport == .bluetooth && Date().timeIntervalSince(engine.wifiLastSeen)<1,"one authorized session keeps both attachments without preempting healthy BLE")
        let mirrored:[String:Any]=["event":"key.action","action":"test-no-input","eid":321]
        for _ in 0..<3 {feed(mirrored);feed(mirrored,ble:true)}
        check(engine.recentEvents.filter{$0==321}.count==1,"mirrored critical event retries enter the action path once across both links")
        engine.transport = .wifi;engine.transportPolicy.reset()
        engine.wifiLastSeen=Date().addingTimeInterval(-7);engine.updateTransport()
        check(engine.transport == .bluetooth && engine.authenticated,"LAN timeout falls back to BLE without losing authorization")
        do {
            let receiver=try LANSocket.open(),sender=try LANSocket.open()
            defer { Darwin.close(receiver.descriptor);Darwin.close(sender.descriptor) }
            var endpoint=Self.bleEndpoint;endpoint.sin_port=receiver.port.bigEndian
            let fallback=Engine(preview:true);fallback.device=engine.device;fallback.clientID=engine.clientID
            fallback.token=engine.token;fallback.authenticated=true;fallback.peer=Self.bleEndpoint
            fallback.transport = .bluetooth;fallback.bleLastSeen=Date();fallback.lastSeen=Date()
            fallback.socketFD=sender.descriptor;fallback.lastDiscovery=Date();fallback.lastBeacon=Date()
            _=fallback.discovery.accept(hello,from:endpoint)
            // No BLE transport exists here: the first attempt really cannot
            // arrive. Age it and exercise the production timeout path.
            fallback.request("power.get",extra:[:])
            let id=fallback.pending.keys.first!,entry=fallback.pending[id]!
            fallback.authorizedWiFi=endpoint;fallback.wifiLastSeen=Date()
            fallback.pending[id]=(entry.body,1,Date().addingTimeInterval(-2),entry.kind)
            fallback.tick()
            // Loopback delivery can trail send() on a nonblocking socket.
            // Allow up to one second, ignoring unrelated heartbeat packets.
            let deadline=ProcessInfo.processInfo.systemUptime+1
            var received=false,bytes=[UInt8](repeating:0,count:2048)
            var ready=pollfd(fd:receiver.descriptor,events:Int16(POLLIN),revents:0)
            while !received {
                let remaining=deadline-ProcessInfo.processInfo.systemUptime
                guard remaining>0 else {break}
                let status=Darwin.poll(&ready,1,Int32(ceil(remaining*1000)))
                if status<0 && errno==EINTR {continue}
                guard status>0 else {break}
                let count=Darwin.recv(receiver.descriptor,&bytes,bytes.count,0)
                if count<=0 {break}
                if let body=(try? JSONSerialization.jsonObject(with:Data(bytes[1..<count]))) as? [String:Any],body["type"] as? String=="power.get" {
                    received=body["id"] as? String==id
                }
            }
            check(received && fallback.pending[id]?.tries==2,"timed-out power read reaches alternate real UDP endpoint with unchanged request ID")
            fallback.pending=[:];fallback.socketFD = -1
        } catch { check(false,"power read alternate-path integration: \(error.localizedDescription)") }
        engine.connectIntent=false
        var denied=hello;denied["authorized"]=false;feed(denied)
        check(engine.paused && !engine.authenticated,"revoked computer stops automatic reconnect")
        engine.paused=false;engine.beginConnectionRequest()
        feed(["event":"connection.reply","request":engine.connectionRequest,"state":"denied"])
        check(engine.paused && engine.connectionRequest.isEmpty,"device refusal ends the connection attempt")

        let switching=Engine(preview:true)
        switching.running=true
        switching.clientID=engine.clientID
        let first="001122334455",second="001122334466"
        var otherLAN=lan;otherLAN.sin_addr.s_addr=inet_addr("192.168.1.21")
        var firstHello=hello;firstHello["device"]=first
        var secondHello=hello;secondHello["device"]=second
        _=switching.discovery.accept(firstHello,from:lan)
        _=switching.discovery.accept(secondHello,from:otherLAN)
        func packet(_ body:[String:Any],from:sockaddr_in) {
            var bytes=Data([2]);bytes.append(try! JSONSerialization.data(withJSONObject:body))
            switching.processPacket(bytes,from:from,viaBLE:false)
        }
        switching.device=first;switching.token=String(repeating:"a",count:64)
        switching.peer=lan;packet(firstHello,from:lan)
        check(switching.authenticated && !switching.pending.isEmpty,"first device has an authenticated pending read")
        switching.selectDeviceNow(second)
        check(!switching.state.bluetoothPairingRepairRequired,"device selection clears unrelated BLE repair state")
        let secondRequest=switching.connectionRequest
        check(switching.device==second && !switching.authenticated && switching.pending.isEmpty && switching.recentEvents.isEmpty,"device switch clears old authentication, requests and event deduplication")
        check(LANSocket.sameEndpoint(switching.peer!,otherLAN) && !secondRequest.isEmpty,"second device gets its own endpoint and confirmation request")
        packet(firstHello,from:lan)
        packet(["event":"config.reply","id":UUID().uuidString,"ok":true],from:lan)
        check(switching.device==second && !switching.authenticated && switching.pending.isEmpty && switching.connectionRequest==secondRequest,"late old-device discovery and business packets cannot revive its session")
        packet(["event":"connection.reply","request":UUID().uuidString,"state":"accepted"],from:otherLAN)
        check(switching.pending.isEmpty,"stale approval after switching is ignored")
        switching.connectionRequest="";switching.pairing=false;switching.token=String(repeating:"b",count:64)
        packet(secondHello,from:otherLAN)
        check(switching.authenticated && switching.transport == .wifi,"new device can authenticate independently")
        var previous=""
        for index in 0..<100 {
            let target=index%2==0 ? first:second
            switching.selectDeviceNow(target)
            check(switching.device==target && !switching.authenticated && switching.pending.isEmpty && !switching.active,"rapid switches cannot carry an old voice or pending write")
            check(!switching.connectionRequest.isEmpty && switching.connectionRequest != previous,"each switch has a fresh confirmation identity")
            previous=switching.connectionRequest
        }
        switching.cancelConnectionRequest();switching.paused=true;switching.disconnect("cancelled")
        packet(secondHello,from:otherLAN)
        check(switching.paused && !switching.authenticated && switching.connectionRequest.isEmpty,"cancelled switching cannot reconnect from late discovery")
        switching.connectionMessage="已断开";switching.retryNow(resume:false)
        check(switching.paused && !switching.authenticated && switching.connectionRequest.isEmpty && switching.connectionMessage=="已断开","foreground permission refresh preserves an explicit disconnect")

        let radio=Engine(preview:true)
        radio.work.sync {
            let session="0123456789abcdef"
            radio.handle(["event":"radio.open","session":session,"url":"http://127.0.0.1:9/absent","window":10])
            check(radio.radioPlayback != nil && radio.radioActivity != nil,"live radio owns its background timing activity")
            radio.handle(["event":"radio.close","session":"1111111111111111"])
            check(radio.radioPlayback != nil,"a stale close cannot stop current radio")
            radio.radioProgressAt=Date().addingTimeInterval(-13)
            radio.handle(["event":"radio.progress","session":session,"next":0,"mask":0]);radio.tick()
            check(radio.radioPlayback != nil,"current session progress renews the radio lease")
            radio.radioProgressAt=Date().addingTimeInterval(-13);radio.tick()
            check(radio.radioPlayback==nil && radio.radioActivity==nil && radio.radioDelivery==nil,"lost close or stopped progress cancels decoder, cache, timer and background activity")
            radio.stopRadioPlayback()
            radio.handle(["event":"radio.open","session":session,"url":"http://127.0.0.1:9/absent","window":16,"format":2])
            check(radio.radioDelivery?.format == .buffered16k && radio.radioDelivery?.window==16,"explicit format 2 negotiates the larger receiver cache")
            radio.stopRadioPlayback()
            radio.handle(["event":"radio.open","session":session,"url":"http://127.0.0.1:9/absent","window":16,"format":3])
            check(radio.radioPlayback==nil && radio.radioActivity==nil,"unsupported format cannot create a decoder or timing activity")
        }
    }
    private static func testDualControl(_ check:(Bool,String)->Void) {
        let wifi=Self.bleEndpoint
        var foreign=wifi;foreign.sin_port=UInt16(33334).bigEndian
        let links=ControlLinks(wifi:wifi,bluetooth:true)
        var attempts:[ConnectionTransport]=[]
        func record(_ links:ControlLinks,_ delivery:ControlLinks.Delivery,fail:Bool=false)->[ConnectionTransport] {
            attempts=[]
            links.submit(delivery,lan:{_ in attempts.append(.wifi);return !fail},
                         ble:{attempts.append(.bluetooth);return !fail})
            return attempts
        }
        for first in ConnectionTransport.allCases {
            let other:ConnectionTransport=first == .wifi ? .bluetooth:.wifi
            check(record(links,.first(first),fail:true)==[first,other],"local send failure immediately tries the remaining link")
            check(record(ControlLinks(wifi:nil,bluetooth:true),.first(first))==[.bluetooth],"BLE alone reaches the owner")
            check(record(ControlLinks(wifi:wifi,bluetooth:false),.first(first))==[.wifi],"Wi-Fi alone reaches the owner")
            for command in ["pair","config.set","computers.remove","pc.unpair","power.reset","radio.commit","weather.cache","quota.cache","firmware.result"] {
                var payload:[String:Any]=["type":command]
                if command != "pair" {payload["dualControl"]=1}
                let firstSend=ControlLinks.delivery(payload,primary:first,attempt:0)
                let retry=ControlLinks.delivery(payload,primary:first,attempt:1)
                check(record(links,firstSend)==[first] && record(links,retry)==[other],"lost \(command) response chooses the alternate attachment")
            }
            check(record(links,ControlLinks.delivery(["type":"power.reset"],primary:first,attempt:1))==[first],"legacy writes do not gain replay semantics")
        }
        check(record(links,.mirror)==[.wifi,.bluetooth],"payloads that require duplication submit on both legs")
        check(record(ControlLinks(wifi:nil,bluetooth:false),.mirror).isEmpty,"discovery cannot substitute for an authorized leg")

        let engine=Engine(preview:true,keyboard:Shortcut(permissionCheck:{true},eventSink:{_,_,_ in}),output:TestVoiceOutput())
        engine.work.sync {
            engine.device="aabbccddeeff";engine.clientID=UUID().uuidString.lowercased()
            engine.token=String(repeating:"a",count:64)
            engine.discovery.foundBLE(engine.device,identifier:UUID(),connectable:true)
            var hello:[String:Any]=["event":"device.hello","device":engine.device,"authorized":true,"authChecked":true,
                "trusted":true,"paired":true,"agentMulti":1,"boot":UInt32.max,"owner":16,"dualControl":1,"agentQuota":1]
            func feed(_ body:[String:Any],_ endpoint:sockaddr_in?=nil) {
                let data=Data([2])+(try! JSONSerialization.data(withJSONObject:body))
                engine.processPacket(data,from:endpoint ?? Self.bleEndpoint,viaBLE:endpoint==nil)
            }
            feed(hello)
            let scope=DualControl(hello)!
            check(engine.authenticated && engine.transport == .bluetooth && engine.authorizedWiFi==nil && engine.dualControl==scope,
                  "an authorized BLE-only hello negotiates control without a LAN")
            guard let read=engine.pending.first else{check(false,"missing initial configuration read");return}
            check(read.value.kind=="config.get" && scope.matches(read.value.body),"first read carries the owner generation")
            engine.pending.removeAll()
            engine.request("power.reset",extra:[:])
            let id=engine.pending.keys.first!
            var ack:[String:Any]=["event":"power.reply","eid":101,"id":id,"battery":89,"ctrlBoot":UInt32.max,"ctrlOwner":16]
            feed(["event":"device.hello","device":engine.device,"authChecked":false,"authorized":false],wifi)
            feed(ack,wifi)
            check(engine.pending[id] != nil && engine.wifiLastSeen == .distantPast,"an anonymous secondary route cannot acknowledge an owner write")
            feed(hello,wifi)
            feed(hello,foreign)
            feed(ack,foreign)
            check(engine.pending[id] != nil && LANSocket.sameEndpoint(engine.authorizedWiFi!,wifi),"a foreign endpoint cannot replace a live authorized route")
            var wrong=ack;wrong["event"]="config.reply";feed(wrong)
            wrong=ack;wrong["ctrlOwner"]=15;feed(wrong,wifi)
            wrong=ack;wrong["ctrlBoot"]=nil;feed(wrong)
            check(engine.pending[id] != nil && !engine.recentEvents.contains(101),"wrong reply family, stale owner and missing boot cannot consume a write")
            feed(ack,wifi);ack["battery"]=2;feed(ack)
            check(engine.pending.isEmpty && engine.recentEvents.filter{$0==101}.count==1,"either authorized route can retire a write exactly once")
            let now=Date()
            let rows=(0..<9).map{_ in AgentQuotaMetric(label:String(repeating:"\\",count:24),kind:2,
                resetsAt:now.timeIntervalSince1970+30000000,amount:"999999999999.99",currency:"USD")}
            let sample=AgentQuotaSample(id:String(repeating:"\\",count:64),agent:.codex,owner:String(repeating:"\\",count:64),
                captured:now,items:rows,name:String(repeating:"\\",count:32))
            engine.quotaSamples[.codex]=sample;engine.flushQuotas()
            guard let quota=engine.pending.first else{check(false,"missing negotiated quota packet");return}
            check(engine.encode(quota.value.body,type:2) != nil && quota.value.body["owner"] as? String==sample.owner &&
                  scope.matches(quota.value.body),"maximum escaped quota fields fit 1536 bytes with owner identity preserved")
            check(engine.quotaProgress.isEmpty && engine.quotaSent.isEmpty,"enqueue alone never commits a negotiated quota segment")
            let receipt:[String:Any]=["event":"quota.reply","id":quota.key,"ok":true,"ctrlBoot":UInt32.max,"ctrlOwner":16]
            feed(receipt);feed(receipt,wifi)
            check(engine.quotaProgress[.codex]?.next==1 && engine.pending.isEmpty,"mirrored receipts advance the quota window once")
            engine.request("config.set",extra:[:])
            let stale=engine.pending.keys.first!
            hello["owner"]=17;feed(hello,wifi)
            hello["owner"]=16;feed(hello)
            check(engine.ownerEpoch==17 && engine.pending[stale]==nil && engine.bleLastSeen == .distantPast,
                  "owner change clears old requests and a delayed hello cannot restore a stale attachment")
            engine.pending.removeAll()
            // Install an isolated loader. A real HTTPS request is forbidden
            // even if a regression admits an unexpected pull in this test.
            var ended=0
            engine.firmwareRelay=FirmwareRelay(queue:engine.work,loader:{ _ in throw FirmwareRelayError.download })
            engine.firmwareRelay.onEnd={ended+=1}
            engine.relayVersion="1.1.3";engine.firmware.connect()
            let offer=FirmwareOffer(version:"1.1.4",sha256:String(repeating:"b",count:64),size:FirmwarePull.imageSize)
            let generation=engine.firmware.begin(now:Date())!
            engine.finishFirmware(generation,offer)
            let result=engine.firmwareResult?.body ?? [:]
            check(result["relay"] as? Int==1 && engine.dualControl?.matches(result)==true && !engine.firmwareRelay.active,
                  "newer authorized offer advertises relay without downloading")
            let session="0011223344556677"
            let pull:[String:Any]=["event":"firmware.pull","sha256":offer.sha256,"session":session,"offset":0,"mask":15,"attempt":0]
            feed(pull)
            check(!engine.firmwareRelay.active,"a stale attachment cannot request a download")
            feed(pull,wifi);feed(pull,wifi)
            check(engine.firmwareRelay.active && engine.firmwareResult==nil && engine.desktopRestartAfter>ProcessInfo.processInfo.systemUptime,
                  "one confirmed pull starts a transfer and protects against desktop restart")
            engine.quotaDispatchAt = .distantPast;engine.flushQuotas()
            check(engine.pending.isEmpty,"background quota does not compete with update data")
            let done:[String:Any]=["event":"firmware.done","session":session,"ok":true,"error":0,"percent":100]
            feed(done,wifi);feed(done,wifi);feed(pull,wifi)
            check(!engine.firmwareRelay.active && ended==1 && !engine.state.connectionNotice.isEmpty,"completion closes both routes, publishes status and fences late pulls")
            engine.disconnect("test")
            check(engine.dualControl==nil && !engine.relayOffered && engine.authorizedWiFi==nil,"disconnect clears negotiated capabilities and credentials for routing")
        }
    }
    private static func testTrustedStandby(_ check:(Bool,String)->Void) {
        let engine=Engine(preview:true,lanEnabled:false,bleEnabled:false)
        engine.device="aabbccddeeff";engine.token=String(repeating:"a",count:64)
        engine.clientID="11111111-1111-1111-1111-111111111111"
        var lan=sockaddr_in();lan.sin_family=sa_family_t(AF_INET);lan.sin_port=LANSocket.discoveryPort.bigEndian;lan.sin_addr.s_addr=inet_addr("192.168.1.20")
        let ready:[String:Any]=["event":"device.hello","device":engine.device,"paired":true,"authorized":true,"authChecked":true,"trusted":true,"boot":1]
        var occupied=ready;occupied["authorized"]=false;occupied["busy"]=true
        func feed(_ body:[String:Any]) {
            var data=Data([2]);data.append(try! JSONSerialization.data(withJSONObject:body));engine.processPacket(data,from:lan,viaBLE:false)
        }
        let credential=engine.token
        for _ in 0..<100 {
            feed(occupied)
            check(engine.waitingForOwner && !engine.paused && !engine.authenticated && engine.token==credential && engine.connectionRequest.isEmpty,
                "trusted standby keeps its credential and automatic reconnect without issuing a physical request")
            feed(ready)
            check(engine.authenticated && !engine.waitingForOwner && !engine.paused && engine.token==credential,
                "an available trusted device reconnects without a click or another pairing")
        }
        feed(occupied);engine.running=true;engine.audioProbeBusy=true
        engine.retryNow(resume:true);feed(occupied);engine.running=false
        check(engine.waitingForOwner && !engine.connectIntent && engine.connectionRequest.isEmpty && engine.token==credential,
            "Refresh preserves automatic standby instead of requesting a physical takeover")
        engine.disconnect("manual-test");engine.paused=true;feed(ready)
        check(engine.paused && !engine.authenticated,"trusted availability never overrides a manual disconnect")
        engine.paused=false;engine.connectIntent=true;feed(occupied)
        check(!engine.connectionRequest.isEmpty && engine.token==credential && !engine.candidateToken.isEmpty,
            "explicit takeover requests confirmation without losing the prior trusted credential")
        let request=engine.connectionRequest
        feed(["event":"connection.reply","request":request,"state":"denied"])
        check(engine.paused && engine.token==credential && engine.connectionRequest.isEmpty,
            "a declined manual takeover preserves the previous credential and stops that request")
        engine.paused=false;engine.connectIntent=false
        var revoked=occupied;revoked["trusted"]=false;feed(revoked)
        check(engine.paused && !engine.authenticated,"a genuinely revoked credential still stops automatic connection")
        engine.paused=false;engine.beginConnectionRequest(retainCredential:true)
        feed(["event":"connection.reply","request":engine.connectionRequest,"state":"full"])
        check(engine.paused && engine.connectionRequest.isEmpty && engine.connectionMessage.contains("4") && engine.token==credential,
            "a full registry explains how to free a slot without deleting the local credential")
    }
    private static func testSocketLifetime(_ check:(Bool,String)->Void) {
        let engine=Engine(preview:true),cancelled=DispatchSemaphore(value:0)
        var previous:Int32 = -1,replacement:Int32 = -1
        engine.work.sync {
            let old=try! LANSocket.open();previous=old.descriptor
            let source=DispatchSource.makeReadSource(fileDescriptor:previous,queue:engine.work)
            source.setEventHandler {}
            source.setCancelHandler {Darwin.close(old.descriptor);cancelled.signal()}
            source.resume();engine.reader=source;engine.socketFD=previous
            engine.stopNow()
            check(engine.reader==nil && engine.socketFD<0,"stop revokes socket admission immediately")
            check(fcntl(previous,F_GETFD)>=0,"Dispatch retains its registered descriptor until cancellation completes")
            replacement=try! LANSocket.open().descriptor
            check(replacement != previous,"restart cannot reuse a still-registered descriptor")
        }
        defer {Darwin.close(replacement)}
        check(cancelled.wait(timeout:.now()+5) == .success,"the original cancel handler completes exactly once")
        check(fcntl(previous,F_GETFD)<0 && fcntl(replacement,F_GETFD)>=0,"cancellation closes only its own socket")
        check(dup2(replacement,previous)==previous,"force descriptor reuse after cancellation")
        defer {Darwin.close(previous)}
        engine.stop()
        check(fcntl(previous,F_GETFD)>=0 && fcntl(replacement,F_GETFD)>=0,"repeated cleanup cannot close a reused descriptor")
    }
    static func testSleepLifecycle(_ check:(Bool,String)->Void) {
        testSocketLifetime(check)
        let backlog=Engine(preview:true),entered=DispatchSemaphore(value:0),release=DispatchSemaphore(value:0)
        backlog.work.async {entered.signal();_=release.wait(timeout:.now()+5)}
        check(entered.wait(timeout:.now()+5) == .success,"create a stalled worker before system sleep")
        let before=ProcessInfo.processInfo.systemUptime
        backlog.suspendForSleep()
        check(ProcessInfo.processInfo.systemUptime-before<0.5 && backlog.powerSuspended,"sleep closes work admission without waiting for a stalled network queue")
        backlog.resumeAfterSleep();backlog.suspendForSleep();release.signal()
        backlog.work.sync {
            check(backlog.powerSuspended && !backlog.running && backlog.bluetooth==nil,"late resume behind a stalled worker cannot reconnect after another sleep")
        }
        let paused=Engine(preview:true,connectionPaused:true)
        check(paused.connectionPaused,"permission recovery applies disconnect intent before startup")
        let engine=Engine(preview:true)
        let receiver=try! LANSocket.open();defer{Darwin.close(receiver.descriptor)}
        engine.device="aabbccddeeff";engine.token=String(repeating:"a",count:64)
        engine.work.sync {
            engine.running=true
            engine.state.connected=true;engine.state.recording=true
            let clock=DispatchSource.makeTimerSource(queue:engine.work)
            clock.schedule(deadline:.now()+3600);clock.resume();engine.timer=clock
            let connection=try! LANSocket.open()
            engine.socketFD=connection.descriptor
            let source=DispatchSource.makeReadSource(fileDescriptor:connection.descriptor,queue:engine.work)
            source.setCancelHandler{Darwin.close(connection.descriptor)};source.resume();engine.reader=source
            var endpoint=Self.bleEndpoint;endpoint.sin_port=receiver.port.bigEndian
            engine.peer=endpoint;engine.authenticated=true;engine.authorizedWiFi=endpoint;engine.wifiLastSeen=Date()
            engine.dualControl=DualControl(["authChecked":true,"authorized":true,"dualControl":1,"boot":42,"owner":8])
            engine.radioTransfer=try! RadioListTransfer(stations:[],revision:1,capacity:20)
            engine.handle(["event":"radio.open","session":"0123456789abcdef","url":"http://127.0.0.1:9/absent","window":10])
            check(engine.radioActivity != nil && engine.radioClock != nil && engine.radioPlayback != nil,"sleep cleanup starts with a live radio activity and decoder")
        }
        engine.suspendForSleep()
        engine.start();engine.retry();engine.retryBluetooth()
        engine.work.sync {
            let discoveryAt=engine.lastDiscovery
            engine.tick()
            check(engine.lastDiscovery==discoveryAt,"a queued timer callback cannot perform discovery after sleep")
            check(engine.powerSuspended && !engine.running && engine.bluetooth==nil && engine.timer==nil && engine.socketFD<0,"late startup and retry requests cannot restart a sleeping engine")
            check(engine.device=="aabbccddeeff" && engine.token==String(repeating:"a",count:64) && !engine.paused,"sleep retains authorization and the user's reconnect preference")
            check(engine.radioClock==nil && engine.radioActivity==nil && !engine.active && !engine.output.running,"sleep releases audio timing, playback and keyboard capture")
            check(!engine.state.connected && !engine.state.recording,"sleep cleanup removes stale Connected/Recording UI state")
        }
        var bytes=[UInt8](repeating:0,count:2048)
        var readable=pollfd(fd:receiver.descriptor,events:Int16(POLLIN),revents:0)
        _=Darwin.poll(&readable,1,500)
        let received=Darwin.recv(receiver.descriptor,&bytes,bytes.count,0)
        let packet=received>1 ? Data(bytes[1..<received]):Data()
        let command=(try? JSONSerialization.jsonObject(with:packet)) as? [String:Any]
        check(command?["type"] as? String=="radio.abort","sleep cancels a pending station-list write before closing its transport")
        _=Darwin.poll(&readable,1,500)
        let next=Darwin.recv(receiver.descriptor,&bytes,bytes.count,0)
        let disconnectPacket=(try? JSONSerialization.jsonObject(with:next>1 ? Data(bytes[1..<next]):Data())) as? [String:Any]
        check(disconnectPacket?["type"] as? String=="pc.disconnect" && disconnectPacket?["ctrlBoot"] as? Int==42 && disconnectPacket?["ctrlOwner"] as? Int==8,
              "late mirrored disconnect cannot release a later owner generation")
        engine.suspendForSleep();engine.stop();engine.start()
        engine.work.sync {
            check(engine.powerSuspended && !engine.running && engine.timer==nil,"repeated stop or permission reload cannot bypass sleep suspension")
        }
    }
    func suspendForSleep() {
        // Close admission on the caller immediately. Slow audio/driver cleanup
        // runs on its owning queue and never blocks the system sleep callback.
        lifecycle.suspend()
        // Release held keys before acknowledging system sleep. Deferring this
        // to a later maintenance wake could itself synthesize user activity.
        keyboard.suspendForSleep()
        work.async {self.stopNow()}
    }
    func resumeAfterSleep() {
        let request=lifecycle.requestResume()
        work.async {
            guard self.lifecycle.completeResume(request) else {return}
            self.startNow()
        }
    }
    func stop(completion:(()->Void)?=nil) {
        if let completion=completion {work.async {self.stopNow(completion:completion)}}
        else {work.sync {stopNow()}}
    }
    private func stopNow(completion:(()->Void)?=nil) {
        switchResultUntil=0
        computerSwitch.reset();fastSwitchUntil=0
#if VIBE_VOICE_BENCH
        benchRun?.cancel()
#endif
        tearingDown=true;defer{tearingDown=false}
        running=false
        audioProbeGeneration+=1;audioProbeBusy=false;audioAvailable=false;lastAudioProbe = .distantPast
        cancelRadio("连接已结束，未确认的修改请重新读取")
        if authenticated { sendDisconnect() }
        cancelConnectionRequest()
        // Release radio links before potentially slow Core Audio disposal.
        bluetooth?.shutdown();bluetooth=nil
        timer?.cancel();timer=nil;socketGeneration+=1
        if let reader=reader {
            // Invalidate callbacks immediately, but let the original cancel
            // handler be the sole descriptor owner. Closing before Dispatch
            // removes its read registration can race a reused descriptor.
            reader.cancel()
        }
        reader=nil;socketFD = -1;localPort=0
        disconnect("连接已结束，未确认的修改请重新读取")
        keyboard.stop();output.stop()
        publish()
        if let completion=completion {DispatchQueue.main.async(execute:completion)}
    }
}

// Explicit acceptance command. Reuses saved authorization and never pairs or
// alters preferences. Test observations are removed before returning control.
extension Engine {
    static func runQuotaDeviceTest(ble:Bool)->Int32 {
        guard let id=UserDefaults.standard.string(forKey:"device"),PairingStore.load(id) != nil else{return 2}
        setbuf(stdout,nil)
        let engine=Engine(lanEnabled:!ble,bleEnabled:ble),clock=DispatchSource.makeTimerSource(queue:.main)
        let deadline=Date().addingTimeInterval(50),sample=UUID().uuidString,newSample=UUID().uuidString
        let stamp=Int(Date().timeIntervalSince1970*1000)
        var armed=false,done=false,step=0,baseline=0
        func send(_ body:[String:Any]) {engine.sendControl(body.merging(["token":engine.token]){a,_ in a})}
        func clear(_ value:String) {send(["type":"quota.clear","agent":"quota-test","owner":"local-acceptance","sample":value])}
        func fixture(_ value:String,_ ttl:Int,_ version:Int)->[String:Any] {
            ["type":"quota.cache","schema":1,"agent":"quota-test","name":"Quota test","owner":"local-acceptance","sample":value,"stamp":version,"ttl_ms":ttl,"age_ms":0,
             "items":[["kind":1,"label":"Weekly","remaining":4600,"minutes":10080,"reset_ms":100000]]]
        }
        func finish(_ success:Bool) {
            guard !done else{return};done=true;clock.cancel();clear(sample);clear(newSample)
            print("Quota \(ble ? "BLE-only":"LAN") acceptance: \(success ? "PASS":"FAIL")")
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {engine.stop {exit(success ? 0:1)}}
        }
        engine.quotaAcceptanceReply={body in
            guard !done,let pages=body["pages"] as? Int else{return}
            switch step {
            case 0:
                baseline=pages;step=1;send(fixture(sample,2500,stamp))
            case 1:
                guard body["ok"] as? Bool==true,pages==baseline+1 else{finish(false);return}
                print("Quota accepted over \(ble ? "BLE-only":"LAN")");step=2
                engine.work.asyncAfter(deadline:.now()+1) {guard !done else{return};send(fixture(sample,2500,stamp))}
            case 2:
                guard body["ok"] as? Bool==true else{finish(false);return};step=3
                engine.work.asyncAfter(deadline:.now()+1.8) {guard !done else{return};send(["type":"quota.get"])}
            case 3:
                guard pages==baseline else{finish(false);return}
                print("Duplicate did not renew TTL; expiry verified");step=4;send(fixture(newSample,30000,stamp+1))
            case 4:
                guard body["ok"] as? Bool==true,pages==baseline+1 else{finish(false);return};step=5;clear(sample)
            case 5:
                guard body["ok"] as? Bool==false,pages==baseline+1 else{finish(false);return}
                print("Delayed clear retained newer observation");step=6;clear(newSample)
            case 6:finish(body["ok"] as? Bool==true && pages==baseline)
            default:finish(false)
            }
        }
        engine.onState={state in
            guard !armed,state.connected,ble ? state.bleConnected:state.wifiConnected else{return}
            armed=true;engine.work.async {guard engine.quotaCapable else{finish(false);return};send(["type":"quota.get"])}
        }
        clock.schedule(deadline:.now(),repeating:1)
        clock.setEventHandler {if Date()>=deadline{engine.work.async{finish(false)}}}
        clock.resume();engine.start();dispatchMain()
    }
}
