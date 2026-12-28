import SwiftUI
import AppKit
import os

#if !VIBE_AGENT_HELPER
final class AppDelegate:NSObject,NSApplicationDelegate,NSWindowDelegate {
    var model:AppModel?,window:NSWindow?,item:NSStatusItem?
    private var permissionReloaded=false,permissionProbeRunning=false,awaitingPermissionReturn=false
    private var sleepResume=SleepResumePolicy()
    private let switchHotKey=ComputerSwitchHotKey()
    private let switchToast=ComputerSwitchToast()
    private var switchShortcutRecording=false
    private var statusMenu:NSMenu?
    private let powerLog=Logger(subsystem:"io.github.vibecompanion.mac",category:"power")
    func applicationDidFinishLaunching(_ notification:Notification) {
        guard !CommandLine.arguments.contains("--self-test") else { return }
        let preview=CommandLine.arguments.contains("--preview-ui") || Bundle.main.bundleIdentifier?.hasSuffix(".preview")==true
        var resumed:PermissionSession?
        if let i=CommandLine.arguments.firstIndex(of:"--resume-permission"),CommandLine.arguments.count>i+1 { resumed=PermissionSessionStore.consume(CommandLine.arguments[i+1]) }
        permissionReloaded=resumed != nil
        let peers=NSRunningApplication.runningApplications(withBundleIdentifier:Bundle.main.bundleIdentifier ?? "io.github.vibecompanion.mac")
        if !preview,resumed==nil,let existing=peers.first(where:{$0.processIdentifier != ProcessInfo.processInfo.processIdentifier}) { existing.activate(options:[.activateAllWindows]);NSApp.terminate(nil);return }
        let restart = preview ? nil : DesktopRestart.consume(version:AppMetadata.version)
        let m=AppModel(preview:preview,connectionPaused:resumed?.connectionPaused ?? restart?.paused ?? false);model=m
        if let resumed {
            m.restore(resumed)
            if !Shortcut.permitted {
                m.permissionHelp="若开关已打开，请移除旧条目，再从「应用程序」添加当前的 Vibe 伴侣。"
            }
        }
        m.onPermissionRequested={ [weak self] in self?.permissionReloaded=false;self?.awaitingPermissionReturn=true }
        m.onConnectionRequested={ [weak self] in self?.resumeForUserInteraction() }
        let main=NSMenu()
        let application=NSMenuItem();let applicationMenu=NSMenu();application.submenu=applicationMenu
        applicationMenu.addItem(withTitle:"关于 Vibe 伴侣",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        applicationMenu.addItem(withTitle:"关闭窗口",action:#selector(closeWindow),keyEquivalent:"w").target=self
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle:"退出 Vibe 伴侣",action:#selector(quit),keyEquivalent:"q").target=self
        main.addItem(application)
        let edit=NSMenuItem();let editMenu=NSMenu(title:"编辑");edit.submenu=editMenu
        editMenu.addItem(withTitle:"剪切",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        editMenu.addItem(withTitle:"复制",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        editMenu.addItem(withTitle:"粘贴",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        editMenu.addItem(withTitle:"全选",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        main.addItem(edit);NSApp.mainMenu=main
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:900,height:700),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Vibe 伴侣";w.delegate=self;w.minSize=NSSize(width:820,height:640);w.titlebarAppearsTransparent=true;w.backgroundColor=NSColor(srgbRed:0.065,green:0.10,blue:0.11,alpha:1);w.contentView=NSHostingView(rootView:CompanionView(model:m));w.center();w.isReleasedWhenClosed=false;window=w
        if resumed?.visible ?? restart?.visible ?? true { show() }
        let status=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        status.button?.image=CompanionBrand.image();status.button?.target=self;status.button?.action=#selector(statusClicked)
        status.button?.sendAction(on:[.leftMouseUp,.rightMouseUp]);item=status
        let menu=NSMenu();menu.autoenablesItems=false
        menu.addItem(withTitle:"切到本机",action:#selector(switchToThisComputer),keyEquivalent:"").target=self
        menu.addItem(withTitle:"打开 Vibe 伴侣",action:#selector(show),keyEquivalent:"").target=self
#if canImport(Sparkle)
        if !preview {
            let update = DesktopUpdate.shared
            update.blocked = { [weak self] in
                guard let self,let model=self.model else {return true}
                return self.sleepResume.waitingForWake || self.switchShortcutRecording ||
                    self.permissionProbeRunning || model.blocksDesktopRestart
            }
            update.prepareRestart = { [weak self] version in
                guard let self,let m=self.model else { return }
                DesktopRestart(version:version,paused:m.engine.connectionPaused,
                    visible:self.window?.isVisible == true && !NSApp.isHidden).save()
            }
            update.present = { [weak self] in self?.show();DesktopUpdate.shared.sheet = true }
            menu.addItem(withTitle:"检查客户端更新…",action:#selector(checkDesktopUpdate),keyEquivalent:"").target=self
            update.start()
        }
#endif
        menu.addItem(.separator());menu.addItem(withTitle:"退出",action:#selector(quit),keyEquivalent:"q").target=self;statusMenu=menu
        m.onStateChanged={ [weak self] _ in self?.refreshStatusItem() }
        m.onSwitchResult={ [weak self] message in
            guard let self,!self.sleepResume.waitingForWake else{return};self.switchToast.show(message)
        }
        m.configureSwitchShortcut={ [weak self,weak m] binding in
            guard let self,let m else{return false}
            let status=self.switchHotKey.register(binding)
            m.switchShortcutError=status==noErr ? "":"快捷键无法注册，请更换组合；也可通过菜单栏切换。"
            return status==noErr
        }
        m.onShortcutRecording={ [weak self] recording in
            guard let self else{return};self.switchShortcutRecording=recording
            if recording {self.switchHotKey.unregister()} else {self.registerSwitchShortcut()}
        }
        switchHotKey.action={ [weak self] in guard let self,!self.switchShortcutRecording else{return};self.switchToThisComputer() }
        registerSwitchShortcut();refreshStatusItem()
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(willSleep),name:NSWorkspace.willSleepNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(didWake),name:NSWorkspace.didWakeNotification,object:nil)
    }
    private func registerSwitchShortcut() {
        guard !switchShortcutRecording,let m=model,!m.preview,let binding=ComputerSwitchBinding.parse(m.switchShortcut) else{return}
        guard !binding.conflicts(with:m.shortcut) else {
            switchHotKey.unregister();m.switchShortcutError="与语音输入快捷键相同，请更换切换电脑的组合。";return
        }
        let status=switchHotKey.register(binding)
        m.switchShortcutError=status==noErr ? "":"快捷键无法注册，请更换组合；也可通过菜单栏切换。"
    }
    private func refreshStatusItem() {
        guard let state=model?.state else{return}
        item?.button?.title = !state.connectionNotice.isEmpty ? state.connectionNotice : state.connected ? "" : state.phase == .switching ? "切换中" : state.canSwitch ? "切到本机" : "等待设备"
        item?.button?.toolTip="Vibe 伴侣 · "+state.message+(state.canSwitch ? "\n左键切到本机，右键打开菜单":"\n点击打开菜单")
        statusMenu?.items.first?.isEnabled=state.canSwitch
    }
    @objc private func switchToThisComputer() {resumeForUserInteraction();model?.switchToThisComputer()}
    @objc private func statusClicked() {
        guard let item,let menu=statusMenu else{return}
        if NSApp.currentEvent?.type == .rightMouseUp || model?.state.connected==true || model?.state.canSwitch != true {
            item.menu=menu;item.button?.performClick(nil);item.menu=nil
        } else {switchToThisComputer()}
    }
    func applicationDidBecomeActive(_ notification:Notification) { refreshPermission() }
    func applicationDidResignActive(_ notification:Notification) { permissionReloaded=false }
    func windowDidBecomeKey(_ notification:Notification) { refreshPermission() }
    private func refreshPermission() {
        guard !sleepResume.waitingForWake,let m=model,!m.preview,!permissionProbeRunning else { return }
        // PostEvent preflight can cache both grants and denials. Check a fresh
        // process even when this instance still reports an old grant.
        guard !permissionReloaded else { m.engine.retry(resume:false);return } // One reload per activation.
        permissionProbeRunning=true;m.permissionChecking=true
        let powerGeneration=sleepResume.generation
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let granted=PermissionProbe.check()
            DispatchQueue.main.async {
                guard let self=self,let m=self.model else { return }
                self.permissionProbeRunning=false;m.permissionChecking=false
                guard self.sleepResume.acceptsCompletion(from:powerGeneration) else {
                    self.refreshPermission();return
                }
                guard PermissionRecoveryPolicy.shouldReload(current:Shortcut.permitted,fresh:granted,returnedFromSettings:self.awaitingPermissionReturn,alreadyReloaded:self.permissionReloaded) else {
                    if Shortcut.permitted { self.awaitingPermissionReturn=false }
                    m.engine.retry(resume:false);return
                }
                // Defer the reload until in-flight saves/probes/capture finish.
                if m.saving || m.radioLoading || m.radioChecking || m.state.recording {
                    DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self] in self?.refreshPermission() };return
                }
                self.reloadAfterPermission()
            }
        }
    }
    private func reloadAfterPermission() {
        guard !sleepResume.waitingForWake else { return }
        guard let m=model,let id=PermissionSessionStore.save(m.permissionSession(visible:awaitingPermissionReturn || window?.isVisible==true)) else {
            model?.result="无法保留当前草稿，请保存后重新打开应用以检测权限";return
        }
        permissionReloaded=true;awaitingPermissionReturn=false;m.permissionChecking=true;m.result="正在重新检测快捷键…"
        let powerGeneration=sleepResume.generation
        m.engine.stop { [weak self] in
            guard let self=self else { PermissionSessionStore.discard(id);return }
            guard self.sleepResume.acceptsCompletion(from:powerGeneration) else {
                PermissionSessionStore.discard(id);self.permissionReloaded=false
                m.permissionChecking=false;m.result="";self.refreshPermission();return
            }
            if PermissionRelaunch.schedule(resumeID:id) { NSApp.terminate(nil) }
            else {
                PermissionSessionStore.discard(id);self.model?.permissionChecking=false
                self.model?.result="无法重新载入快捷键权限，请稍后重试";self.model?.engine.start()
            }
        }
    }

    func windowWillClose(_ notification:Notification) { NSApp.hide(nil) }
    @objc func closeWindow() { window?.performClose(nil) }
    @objc func show() { resumeForUserInteraction();NSApp.unhide(nil);window?.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true);refreshPermission() }
#if canImport(Sparkle)
    @MainActor @objc private func checkDesktopUpdate() {
        let update=DesktopUpdate.shared
        update.present()
        update.check(manual:true)
    }

    // Close the small race between consenting to a relaunch and the installer
    // requesting termination, e.g. a new push-to-talk gesture arriving meanwhile.
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        let update=DesktopUpdate.shared
        guard update.phase == .installing, update.blocked() else { return .terminateNow }
        Timer.scheduledTimer(withTimeInterval:1,repeats:true) { timer in
            MainActor.assumeIsolated {
                if !update.blocked() { timer.invalidate(); sender.reply(toApplicationShouldTerminate:true) }
            }
        }
        return .terminateLater
    }
#endif
    @objc func quit() { NSApp.terminate(nil) }
    @objc func willSleep() {
        switchToast.hide()
        powerLog.notice("System sleep: suspending device links and quota polling")
        sleepResume.willSleep();model?.agents.quota.suspend();model?.engine.suspendForSleep()
    }
    @objc func didWake() {
        let resume=sleepResume.didWake()
        powerLog.notice("System wake resumeLinks=\(resume)")
        if resume { resumeDeviceWork() }
    }
    private func resumeForUserInteraction() {
        if sleepResume.userRequestedResume() {
            powerLog.notice("User interaction: resuming device links and quota polling")
            resumeDeviceWork()
        }
    }
    private func resumeDeviceWork() {
        guard let model=model,!model.preview else { return }
        model.agents.quota.resume();model.engine.resumeAfterSleep();refreshPermission()
    }
    func applicationWillTerminate(_ notification:Notification) {switchToast.hide();switchHotKey.unregister();model?.engine.stop()}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { false }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool)->Bool { show();return true }
}

#endif

@main struct VibeMain {
    static func main() {
        let arguments=Array(CommandLine.arguments.dropFirst())
        if arguments.contains(where: { ["--notify","--quota","--check","--receipt"].contains($0) }) {
            exit(AgentBridge.command(arguments))
        }
        if let i=CommandLine.arguments.firstIndex(of:"--vibe-quota-hook"),CommandLine.arguments.count>i+1,let agent=AgentID(rawValue:CommandLine.arguments[i+1]),[AgentID.opencode,.dsh].contains(agent) {AgentBridge.run(quota:true,builtin:agent);return}
        if CommandLine.arguments.contains("--vibe-quota-statusline") { AgentQuotaHook.run();return }
        if CommandLine.arguments.contains("--agent-quota-probe") {
            guard let executable=AgentInstaller.executable(["codex"]),let sample=try? CodexQuotaProbe.read(executable:executable) else { print("unavailable");exit(1) }
            let report:[String:Any]=["agent":sample.agent.rawValue,"items":sample.items.map{["label":$0.title,"remaining":$0.remaining,"minutes":$0.minutes]}]
            if let data=try? JSONSerialization.data(withJSONObject:report,options:.sortedKeys) { print(String(decoding:data,as:UTF8.self)) };return
        }
        if let i=CommandLine.arguments.firstIndex(of:AgentInstaller.marker) { AgentReceiver.runHook(Array(CommandLine.arguments.dropFirst(i+1)));return }
#if VIBE_AGENT_HELPER
        print(#"{"ok":false,"code":"invalid_arguments"}"#); exit(2)
#else
        if let i=CommandLine.arguments.firstIndex(of:"--relaunch-permission"),CommandLine.arguments.count>i+2 {
            exit(PermissionRelaunch.run(parent:CommandLine.arguments[i+1],resumeID:CommandLine.arguments[i+2]))
        }
        if CommandLine.arguments.contains("--permission-status") { print(Shortcut.permitted ? "granted" : "denied");return }
        if let i=CommandLine.arguments.firstIndex(of:"--radio-stream-tests"),i+1<CommandLine.arguments.count,let url=URL(string:CommandLine.arguments[i+1]) { exit(RadioTests.streaming(base:url)) }
        if CommandLine.arguments.contains("--self-test") { NativeTests.run();return }
        if CommandLine.arguments.contains("--ble-radio-device-test") { exit(HardwareConnectionTests.runBLE(radioOnly:true)) }
        if CommandLine.arguments.contains("--ble-device-test") { exit(HardwareConnectionTests.runBLE()) }
        if CommandLine.arguments.contains("--quota-device-test") { exit(Engine.runQuotaDeviceTest(ble:CommandLine.arguments.contains("--ble-only"))) }
        if URL(fileURLWithPath:CommandLine.arguments[0]).lastPathComponent=="agent-bridge" {
            print(#"{"ok":false,"code":"invalid_arguments"}"#);exit(2)
        }
        let app=NSApplication.shared;let delegate=AppDelegate();app.delegate=delegate
        app.setActivationPolicy(.accessory);app.run();withExtendedLifetime(delegate){}
#endif
    }
}
