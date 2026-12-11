import Foundation
import Darwin

// Native configuration only. Never installs a log watcher or a background daemon.
enum AgentNativeIntegration {
    static let kimiPluginID="vibe-companion"
    static var kimiHome:URL {AgentInstaller.home("KIMI_CODE_HOME",".kimi-code")}
    static var kimiBundle:URL {PairingStore.directory.appendingPathComponent("agents/vibe-companion-kimi")}
    static let kimiEvents=["Stop","PermissionRequest","StopFailure"]

    static func configurationSignature(files:[URL]?=nil)->String {
        let files=files ?? [AgentInstaller.config(.cursor),kimiHome.appendingPathComponent("plugins/installed.json")]
        return AgentEvent.digest(files.map {file in
            let path=file.resolvingSymlinksInPath().path;var info=stat()
            guard lstat(path,&info)==0 else{return path+":missing"}
            return "\(path):\(info.st_ino):\(info.st_size):\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec)"
        }.joined(separator:"|"))
    }
    static func cursorMerged(_ original:[String:Any],install:Bool,helper:URL=AgentInstaller.helper)throws->[String:Any] {
        var root=original
        if let version=root["version"],AgentQuotaSample.number(version) != 1 {throw AgentInstallError(text:"Cursor hooks 版本不兼容，原配置未修改")}
        var hooks=try AgentInstaller.dictionary(root["hooks"],"Cursor hooks")
        for event in Set(hooks.keys).union(["stop"]) {
            guard hooks[event]==nil || hooks[event] is [[String:Any]] else {throw AgentInstallError(text:"Cursor Hook 格式异常，原配置未修改")}
            var rows=hooks[event] as? [[String:Any]] ?? []
            rows.removeAll {
                guard let command=$0["command"] as? String else{return false}
                let prefix=AgentInstaller.quote(helper.path)+" "+AgentInstaller.marker+" cursor "
                guard command.hasPrefix(prefix) else{return false}
                return String(command.dropFirst(prefix.count)).range(of:#"^[A-Za-z][A-Za-z0-9]*$"#,options:.regularExpression) != nil
            }
            if install && event=="stop" {rows.append(["command":AgentInstaller.quote(helper.path)+" "+AgentInstaller.marker+" cursor stop"])}
            hooks[event]=rows.isEmpty ? nil:rows
        }
        if install {root["version"]=1};root["hooks"]=hooks;return root
    }
    static func cursorInstalled(_ root:[String:Any],helper:URL=AgentInstaller.helper)->Bool {
        guard AgentQuotaSample.number(root["version"])==1,let hooks=root["hooks"] as? [String:Any],let rows=hooks["stop"] as? [[String:Any]] else{return false}
        return rows.contains{($0["command"] as? String)==AgentInstaller.quote(helper.path)+" "+AgentInstaller.marker+" cursor stop"}
    }
    static func kimiManifest(helper:URL=AgentInstaller.helper)->[String:Any] {
        ["name":kimiPluginID,"version":"1.0.0","description":"Vibe Companion task notifications","license":"MIT",
         "hooks":kimiEvents.map{["event":$0,"command":AgentInstaller.quote(helper.path)+" "+AgentInstaller.marker+" kimi "+$0,"timeout":2] as [String:Any]}]
    }
    static var kimiInstallCommand:String {"/plugins install "+kimiBundle.path}
    static func prepareKimi(at directory:URL=kimiBundle,helper:URL=AgentInstaller.helper)throws {
        let bytes=try JSONSerialization.data(withJSONObject:kimiManifest(helper:helper),options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
        try AgentInstaller.privateWrite(bytes,to:directory.appendingPathComponent("kimi.plugin.json"),backup:false)
    }
    static func kimiInstallation(home:URL=kimiHome,helper:URL=AgentInstaller.helper)->(installed:Bool,issue:String) {
        let registry=home.appendingPathComponent("plugins/installed.json"),fm=FileManager.default
        guard fm.fileExists(atPath:registry.path) else{return(false,"")}
        do {
            guard let data=try NativeQuotaFile.read(registry,limit:1<<20,privateOnly:false),
                  let root=try JSONSerialization.jsonObject(with:data) as? [String:Any],
                  AgentQuotaSample.number(root["version"])==1,let plugins=root["plugins"] as? [[String:Any]],plugins.count<=512 else {throw AgentInstallError(text:"")}
            guard let row=plugins.first(where:{$0["id"] as? String==kimiPluginID}) else{return(false,"")}
            guard row["enabled"] as? Bool==true else{return(false,"Kimi Code 中的 Vibe 伴侣插件已禁用")}
            if let caps=row["capabilities"] as? [String:Any],caps["hooks"] as? Bool==false {return(false,"Kimi Code 插件的 Hooks 已禁用")}
            guard let path=row["root"] as? String,path.hasPrefix("/"),
                  URL(fileURLWithPath:path).resolvingSymlinksInPath().path.hasPrefix(home.appendingPathComponent("plugins/managed").resolvingSymlinksInPath().path+"/"),
                  let bytes=try NativeQuotaFile.read(URL(fileURLWithPath:path).appendingPathComponent("kimi.plugin.json"),limit:65536,privateOnly:false),
                  let manifest=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],manifest["name"] as? String==kimiPluginID,
                  let hooks=manifest["hooks"] as? [[String:Any]],hooks.count==kimiEvents.count,
                  kimiEvents.allSatisfy({event in hooks.contains{
                      ($0["event"] as? String)==event && ($0["command"] as? String)==AgentInstaller.quote(helper.path)+" "+AgentInstaller.marker+" kimi "+event &&
                      Set($0.keys).isSubset(of:["event","matcher","command","timeout"]) &&
                      ($0["matcher"]==nil || $0["matcher"] as? String=="") &&
                      ($0["timeout"]==nil || AgentQuotaSample.number($0["timeout"]).map{(1...600).contains($0) && $0.rounded()==$0}==true)
                  }}) else {return(false,"Kimi Code 插件文件不完整，请重新安装本地插件")}
            return(true,"")
        } catch {return(false,"无法读取 Kimi Code 插件登记，请在 /plugins 中检查")}
    }
}
