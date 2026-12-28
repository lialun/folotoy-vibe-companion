#if canImport(Sparkle)
import AppKit
import Sparkle
import SwiftUI

// One updater for the GUI only. The menu, sidebar and timer share a single flight.
// Sparkle verifies the signed appcast, archive and application and owns replacement.
@MainActor final class DesktopUpdate: NSObject, ObservableObject, SPUUpdaterDelegate, SPUUserDriver {
    static let shared = DesktopUpdate()
    @Published var sheet = false
    @Published private(set) var message = "尚未检查"
    @Published private(set) var version = ""
    @Published private(set) var notes = ""
    @Published private(set) var source = ""
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var progress: Double = 0
    enum Phase { case idle, checking, available, downloading, verifying, ready, installing }
    private var defaults: UserDefaults { .standard }
    @Published var automatic = UserDefaults.standard.object(forKey:"desktopAutoCheck") as? Bool ?? true {
        didSet { defaults.set(automatic,forKey:"desktopAutoCheck") }
    }
    @Published var install = UserDefaults.standard.object(forKey:"desktopAutoInstall") as? Bool ?? true {
        didSet { defaults.set(install,forKey:"desktopAutoInstall") }
    }
    @Published var route = DesktopRoute(rawValue:UserDefaults.standard.string(forKey:"desktopRoute") ?? "") ?? .automatic {
        didSet { defaults.set(route.rawValue,forKey:"desktopRoute") }
    }
    private lazy var updater = SPUUpdater(hostBundle:.main, applicationBundle:.main, userDriver:self, delegate:self)
    private var attempt = DesktopAttempt(route:.automatic)
    private var schedule = DesktopSchedule()
    private var timer: Timer?
    private var decision: ((SPUUserUpdateChoice) -> Void)?
    @Published private var cancel: (() -> Void)?
    private var userStopped = false
    var canCancel: Bool { cancel != nil }
    private var bytes: UInt64 = 0, length: UInt64 = 0
    private var interactive = false, requested = false, invalid = false
    private var nextInstall = Date.distantPast
    var blocked: () -> Bool = { true }
    var present: () -> Void = {}
    var prepareRestart: (String) -> Void = { _ in }
    var automaticInstall: Bool { automatic && install && !interactive }
    var badge: Bool { !version.isEmpty && phase != .idle }
    func start() {
        do { try updater.start() }
        catch { message = "更新服务未启动，请检查应用签名或安装位置"; return }
        // Keep network and helper startup out of Bluetooth discovery.
        timer = Timer.scheduledTimer(withTimeInterval:10,repeats:true) { [weak self] _ in
            DispatchQueue.main.async { self?.poll() }
        }
        timer?.tolerance = 2
    }
    private func poll() {
        if phase == .available && Date() >= schedule.next && !sheet && automatic {
            answer(.dismiss)
        } else if phase == .ready {
            if requested || (automaticInstall && Date() >= nextInstall && !sheet &&
                !NSApp.isActive && CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:CGEventType(rawValue:UInt32.max)!) >= 60) {
                tryInstall()
            }
        } else if phase == .idle { check(manual:false) }
    }
    func check(manual: Bool) {
        guard timer != nil, updater.canCheckForUpdates,
              schedule.begin(at:Date(),manual:manual,enabled:automatic,busy:phase != .idle) else { return }
        attempt = DesktopAttempt(route:route)
        version = ""; notes = ""; interactive = manual; requested = false; userStopped = false
        nextInstall = .distantPast
        begin()
    }
    private func begin() {
        invalid = false
        source = attempt.source
        phase = .checking
        message = attempt.retried ? "原站连接失败，正在使用 GH-Proxy…" : "正在检查 Mac 客户端…"
        updater.checkForUpdates()
    }
    private func answer(_ choice:SPUUserUpdateChoice) {
        let callback = decision
        decision = nil
        callback?(choice)
    }
    func download() {
        guard phase == .available else { return }
        requested = true
        phase = .downloading
        message = "正在准备下载…"
        answer(.install)
    }
    func later() {
        guard decision != nil, phase == .available || phase == .ready else { return }
        requested = false; userStopped = true
        sheet = false
        message = "已推迟更新，下次检查时再次提示"
        answer(.dismiss)
    }
    func cancelDownload() {
        guard let callback = cancel else { return }
        requested = false; userStopped = true
        message = "已取消更新"
        cancel = nil
        callback()
    }
    func installNow() {
        requested = true
        tryInstall()
    }
    private func tryInstall() {
        guard phase == .ready, decision != nil else { return }
        guard !blocked() else {
            message = "等待语音、设备操作结束或保存未提交的修改"
            return
        }
        phase = .installing
        message = "正在安装，重启后自动重连…"
        prepareRestart(version)
        answer(.install)
    }
    func feedURLString(for updater:SPUUpdater) -> String? { attempt.feedURL }
    func updater(_ updater:SPUUpdater, shouldDownloadReleaseNotesForUpdate item:SUAppcastItem) -> Bool { false }
    func updater(_ updater:SPUUpdater, didFinishLoading appcast:SUAppcast) {
        invalid = appcast.signingValidationStatus != .succeeded
    }
    func updater(_ updater:SPUUpdater, willDownloadUpdate item:SUAppcastItem, with request:NSMutableURLRequest) {
        request.timeoutInterval = 25
        request.httpShouldHandleCookies = false
        if attempt.mirror, let url = request.url, url.absoluteString == DesktopRoute.package(version) {
            request.url = URL(string:DesktopRoute.proxy + url.absoluteString)
        }
    }
    func updater(_ updater:SPUUpdater, didFinishUpdateCycleFor check:SPUUpdateCheck, error:Error?) {
        cancel = nil
        decision = nil
        // User cancellation also ends a pending retry. Keep the status and
        // let the next manual or scheduled check start a fresh cycle.
        if userStopped { phase = .idle; return }
        let e = error as NSError?
        // Sparkle wraps EdDSA errors as appcast (1000) or installation (4005)
        // errors. A validation failure must never trigger an alternate route.
        var underlying = e
        for _ in 0..<8 {
            guard let cause = underlying else {break}
            if cause.domain == SUSparkleErrorDomain, [3001,3002,4006,4009].contains(cause.code) {
                invalid = true
            }
            underlying = cause.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        let retryable = (e?.domain == NSURLErrorDomain && e?.code != NSURLErrorCancelled) ||
            (e?.domain == SUSparkleErrorDomain && [1000,1002,2001].contains(e?.code ?? 0))
        if !invalid, attempt.retry(networkFailure:retryable) {
            phase = .checking
            DispatchQueue.main.async { self.begin() }
            return
        }
        if invalid { message = "更新签名或版本信息不匹配，已停止更新" }
        else if let e, e.code != 1001 {
            if retryable { message = "暂时无法获取更新，请稍后重试" }
            else if e.code == NSURLErrorCancelled || e.code == 4007 { message = "已取消更新" }
            else { message = "更新未完成（\(e.code)），请检查应用权限与安装位置" }
        }
        phase = .idle
    }

    func show(_ request:SPUUpdatePermissionRequest, reply:@escaping (SUUpdatePermissionResponse)->Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks:false,sendSystemProfile:false))
    }
    func showUserInitiatedUpdateCheck(cancellation:@escaping ()->Void) { cancel = cancellation }
    func showUpdateFound(with item:SUAppcastItem, state:SPUUserUpdateState, reply:@escaping (SPUUserUpdateChoice)->Void) {
        let current = Bundle.main
        guard !invalid, !item.isInformationOnlyUpdate, item.installationType == "application",
              attempt.version == nil || attempt.version == item.displayVersionString,
              DesktopRoute.eligible(current:AppMetadata.version ?? "",
                  currentBuild:current.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "",
                  version:item.displayVersionString,buildNumber:item.versionString,
                  url:item.fileURL?.absoluteString,signed:item.signingValidationStatus == .succeeded)
        else {
            invalid = true; message = "更新签名、地址或版本不匹配，已停止更新"
            phase = .idle; reply(.dismiss); return
        }
        cancel = nil
        version = item.displayVersionString
        attempt.version = version
        notes = String((item.itemDescription ?? "").prefix(5000))
        decision = reply
        if state.stage == .installing { ready(); return }
        phase = .available
        message = "发现新版本 v" + version
        if requested || automaticInstall {
            phase = .downloading
            message = "正在准备下载…"
            answer(.install)
        }
    }
    func showUpdateReleaseNotes(with downloadData:SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error:Error) {}
    func showUpdateNotFoundWithError(_ error:Error, acknowledgement:@escaping ()->Void) {
        message = invalid ? "更新清单签名未通过" : "当前没有适用的新版本"
        acknowledgement()
    }
    func showUpdaterError(_ error:Error, acknowledgement:@escaping ()->Void) { acknowledgement() }
    func showDownloadInitiated(cancellation:@escaping ()->Void) {
        phase = .downloading; message = "正在下载更新…"; cancel = cancellation
        bytes = 0; length = 0; progress = 0
    }
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength:UInt64) { length = expectedContentLength }
    func showDownloadDidReceiveData(ofLength count:UInt64) {
        bytes &+= count
        if length > 0 { progress = min(1,Double(bytes)/Double(length)) }
    }
    func showDownloadDidStartExtractingUpdate() {
        cancel = nil; phase = .verifying; message = "正在校验并解压…"
    }
    func showExtractionReceivedProgress(_ progress:Double) {}
    func showReady(toInstallAndRelaunch reply:@escaping (SPUUserUpdateChoice)->Void) {
        // Only this Sparkle callback treats .skip as cancelling a staged
        // installation without skipping the version. In showUpdateFound
        // (including a resumed install) .skip would blacklist the version.
        decision = { choice in reply(choice == .dismiss ? .skip : choice) }
        ready()
    }
    private func ready() {
        phase = .ready
        message = "已准备好，等待重启安装"
        nextInstall = Date().addingTimeInterval(30)
        if requested { tryInstall() }
    }
    func showInstallingUpdate(withApplicationTerminated terminated:Bool, retryTerminatingApplication retry:@escaping ()->Void) {
        message = "正在重启 Vibe 伴侣…"
    }
    func showUpdateInstalledAndRelaunched(_ relaunched:Bool, acknowledgement:@escaping ()->Void) { acknowledgement() }
    func dismissUpdateInstallation() { cancel = nil }
    func showUpdateInFocus() { if interactive { present() } }
}
#endif

#if canImport(Sparkle)
struct DesktopUpdateButton: View {
    @ObservedObject private var update = DesktopUpdate.shared
    let version:String
    var body:some View {
        Button { update.sheet = true } label: {
            HStack(spacing:6) {
                Text("v"+version).font(.system(size:11,design:.monospaced))
                if update.badge {
                    Text("新版").font(.system(size:10,weight:.medium)).foregroundStyle(Palette.background)
                        .padding(.horizontal,5).padding(.vertical,2).background(Palette.accent,in:Capsule())
                } else { Image(systemName:"arrow.triangle.2.circlepath").font(.system(size:10)) }
            }.foregroundStyle(update.badge ? Palette.accent : Palette.muted)
        }.buttonStyle(.plain).help("Mac 客户端更新")
            .sheet(isPresented:$update.sheet) { DesktopUpdatePanel(update:update) }
    }
}

private struct DesktopUpdatePanel: View {
    @ObservedObject var update: DesktopUpdate
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Image(systemName:"arrow.down.circle").font(.title).foregroundStyle(Palette.accent)
                Text("Mac 客户端更新").font(.title2.bold())
                Spacer()
                Text("v"+(AppMetadata.version ?? "—")).foregroundStyle(Palette.muted)
            }
            VStack(alignment:.leading,spacing:8) {
                Text(update.message).font(.headline)
                if !update.source.isEmpty {
                    Text("更新来源 · "+update.source).foregroundStyle(Palette.muted).font(.caption)
                }
                if update.phase == .downloading { ProgressView(value:update.progress) }
                if update.badge && !update.notes.isEmpty {
                    ScrollView { Text(update.notes).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled) }
                        .frame(height:110)
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(14)
                .background(Palette.surface,in:RoundedRectangle(cornerRadius:10))
            Toggle("启动时检查更新，之后每 12 小时检查一次",isOn:$update.automatic)
            Toggle("自动下载并在空闲时重启安装",isOn:$update.install).disabled(!update.automatic)
            Picker("更新线路",selection:$update.route) {
                ForEach(DesktopRoute.allCases,id:\.self) { Text($0.label).tag($0) }
            }.disabled(update.phase != .idle)
            Text("自动选择会优先访问 GitHub，连接失败时使用第三方 GH-Proxy。安装会短暂断开设备，重启后自动重连。")
                .foregroundStyle(Palette.muted).font(.caption).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button("关闭") { update.sheet = false }.keyboardShortcut(.cancelAction)
                Spacer()
                switch update.phase {
                case .idle: Button("检查更新") { update.check(manual:true) }.buttonStyle(.borderedProminent)
                case .checking,.downloading: Button("取消") { update.cancelDownload() }.disabled(!update.canCancel)
                case .available,.ready:
                    Button("稍后") { update.later() }
                    Button(update.phase == .ready ? "重启安装":"立即更新") {
                        if update.phase == .ready { update.installNow() } else { update.download() }
                    }.buttonStyle(.borderedProminent)
                case .verifying,.installing: ProgressView().controlSize(.small)
                }
            }
        }.padding(24).frame(width:440).background(Palette.background).preferredColorScheme(.dark)
    }
}
#endif
