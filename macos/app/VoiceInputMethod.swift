import AppKit

enum VoiceInputMethod:String, CaseIterable, Identifiable {
    case weType="com.tencent.inputmethod.wetype"
    case doubao="com.bytedance.inputmethod.doubaoime"

    var id:String { rawValue }
    var name:String { self == .weType ? "微信输入法" : "豆包输入法" }
    var arguments:[String] { self == .weType ? ["--ShowVoiceInput"] : [] }
    var voiceMode:String { self == .weType ? "按住说话" : "长按模式" }

    func settingsURL(in app:URL)->URL {
        app.appendingPathComponent(self == .weType
            ? "Contents/MacOS/WeTypeSettings.app"
            : "Contents/Applications/DoubaoImeSettings.app")
    }

    static func installed()->[Self:URL] {
        let roots=FileManager.default.urls(for:.libraryDirectory,in:[.userDomainMask,.localDomainMask])
        var found=[Self:URL]()
        for method in allCases {
            let file=method == .weType ? "WeType.app" : "DoubaoIme.app"
            var candidates=roots.map { $0.appendingPathComponent("Input Methods/"+file) }
            if let registered=NSWorkspace.shared.urlForApplication(withBundleIdentifier:method.id) {
                candidates.append(registered)
            }
            found[method]=candidates.first { url in
                FileManager.default.fileExists(atPath:url.path) && Bundle(url:url)?.bundleIdentifier==method.id
            }
        }
        return found
    }
}
