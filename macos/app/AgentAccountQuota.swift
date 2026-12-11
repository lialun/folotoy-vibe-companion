// Quota/auth parsing and OSCrypt primitives adapted from steipete/CodexBar
// d4cbf1187d37fa947095c7ae920ceca71081dca0 and fdtorres1/AgentMeter
// 34688430cc1fa430607246357fa7c175f5440f99 (MIT; retained in third-party notices).
import Foundation
import Darwin
import SQLite3
import Security
import CommonCrypto

struct NativeQuotaFailure:LocalizedError {
    enum Reason {case unavailable,login,expired,changed,authorization,invalid,oversize,permissions}
    let reason:Reason
    var retryAfter:TimeInterval=0
    var errorDescription:String? {
        switch reason {
        case .login:return "请先在 Agent 中登录；未读取到可用的原有账户"
        case .expired:return "Agent 登录已过期，请在 Agent 中更新登录后刷新额度"
        case .changed:return "查询期间账号已变化，本次结果已丢弃"
        case .authorization:return "读取 Cursor 登录需要系统授权，请手动刷新额度并确认系统提示"
        case .permissions:return "Agent 凭据文件权限或归属不符合要求"
        default:return "暂时无法读取额度，保留未过期数据并稍后重试"
        }
    }
}
enum NativeQuotaFile {
    static func read(_ file:URL,limit:Int,privateOnly:Bool=true)throws->Data? {
        let fd=open(file.path,O_RDONLY|O_NONBLOCK|O_NOFOLLOW)
        if fd<0 {if errno==ENOENT{return nil};throw NativeQuotaFailure(reason:.permissions)}
        defer{Darwin.close(fd)}
        var info=stat()
        guard fstat(fd,&info)==0,info.st_mode&S_IFMT==S_IFREG,info.st_uid==getuid(),
              !privateOnly || info.st_mode&0o077==0 else {throw NativeQuotaFailure(reason:.permissions)}
        guard info.st_size<=limit else {throw NativeQuotaFailure(reason:.oversize)}
        var result=Data(),buffer=[UInt8](repeating:0,count:min(8192,limit+1))
        while result.count<=limit {
            let n=Darwin.read(fd,&buffer,min(buffer.count,limit+1-result.count))
            if n==0{return result};if n<0{throw NativeQuotaFailure(reason:.unavailable)}
            result.append(contentsOf:buffer.prefix(n))
        }
        throw NativeQuotaFailure(reason:.oversize)
    }
}
struct NativeQuotaCredential {
    let endpoint:URL,headers:[String:String],owner:String,fingerprint:String
    var recheck:(()throws->String)?=nil
}
enum NativeQuotaCredentials {
    static let keychainLock=NSLock()
    static func keychainPassword(account:String,interactive:Bool)throws->String? {
        keychainLock.lock();defer{keychainLock.unlock()}
        var previous=DarwinBoolean(false);SecKeychainGetUserInteractionAllowed(&previous)
        if !interactive {SecKeychainSetUserInteractionAllowed(false)}
        defer{if !interactive {SecKeychainSetUserInteractionAllowed(previous.boolValue)}}
        var query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"Cursor Safe Storage",kSecAttrAccount as String:account,kSecReturnData as String:true,kSecMatchLimit as String:kSecMatchLimitOne]
        query[kSecUseAuthenticationUI as String]=interactive ? kSecUseAuthenticationUIAllow:kSecUseAuthenticationUIFail
        var result:CFTypeRef?;let status=SecItemCopyMatching(query as CFDictionary,&result)
        if status==errSecItemNotFound {return nil}
        guard status==errSecSuccess,let bytes=result as? Data,bytes.count<=8192 else{throw NativeQuotaFailure(reason:.authorization)}
        return String(data:bytes,encoding:.utf8)
    }
    static func deriveKey(_ password:String)->Data {
        let salt=Data("saltysalt".utf8);var key=Data(count:kCCKeySizeAES128);let length=key.count
        _=key.withUnsafeMutableBytes{out in password.utf8CString.withUnsafeBytes{pass in salt.withUnsafeBytes{salt in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),pass.bindMemory(to:Int8.self).baseAddress,pass.count-1,salt.bindMemory(to:UInt8.self).baseAddress,salt.count,CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),1003,out.bindMemory(to:UInt8.self).baseAddress,length)
        }}}
        return key
    }
    static func decryptCursor(_ encrypted:Data,password:String)throws->String {
        guard encrypted.starts(with:Data("v10".utf8)),encrypted.count>3,(encrypted.count-3)%16==0 else{throw NativeQuotaFailure(reason:.invalid)}
        let payload=Data(encrypted.dropFirst(3)),key=deriveKey(password),iv=Data(repeating:0x20,count:kCCBlockSizeAES128)
        var out=Data(count:payload.count+kCCBlockSizeAES128),length=0;let capacity=out.count
        let status=out.withUnsafeMutableBytes{o in payload.withUnsafeBytes{p in key.withUnsafeBytes{k in iv.withUnsafeBytes{i in
            CCCrypt(CCOperation(kCCDecrypt),CCAlgorithm(kCCAlgorithmAES),CCOptions(kCCOptionPKCS7Padding),k.baseAddress,key.count,i.baseAddress,p.baseAddress,payload.count,o.baseAddress,capacity,&length)
        }}}}
        guard status==kCCSuccess else{throw NativeQuotaFailure(reason:.invalid)};out.count=length
        guard let value=String(data:out,encoding:.utf8) else{throw NativeQuotaFailure(reason:.invalid)};return value
    }
    static func token(_ value:String)->Bool {!value.isEmpty && value.utf8.count<=8192 && value.utf8.allSatisfy{(33...126).contains($0)}}
    static func jwt(_ value:String,now:Date)throws->String {
        let parts=value.split(separator:".");guard parts.count==3,token(value) else{throw NativeQuotaFailure(reason:.invalid)}
        var encoded=String(parts[1]).replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/");encoded+=String(repeating:"=",count:(4-encoded.count%4)%4)
        guard let data=Data(base64Encoded:encoded),let body=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let subject=body["sub"] as? String,AgentQuotaSample.ascii(subject,200) else {throw NativeQuotaFailure(reason:.invalid)}
        if let raw=body["exp"] {guard let expiry=AgentQuotaSample.number(raw),expiry>now.timeIntervalSince1970+30 else{throw NativeQuotaFailure(reason:.expired)}}
        return subject
    }
    static func cursorStored(database:URL)throws->String {
        var info=stat();guard lstat(database.path,&info)==0 else{throw NativeQuotaFailure(reason:.login)}
        guard info.st_mode&S_IFMT==S_IFREG,info.st_uid==getuid() else{throw NativeQuotaFailure(reason:.permissions)}
        var db:OpaquePointer?;guard sqlite3_open_v2(database.path,&db,SQLITE_OPEN_READONLY|SQLITE_OPEN_FULLMUTEX,nil)==SQLITE_OK else{sqlite3_close(db);throw NativeQuotaFailure(reason:.unavailable)}
        defer{sqlite3_close(db)};sqlite3_busy_timeout(db,500);sqlite3_limit(db,SQLITE_LIMIT_LENGTH,16384)
        var statement:OpaquePointer?;guard sqlite3_prepare_v2(db,"SELECT value FROM ItemTable WHERE key = 'cursorAuth/accessToken' LIMIT 1",-1,&statement,nil)==SQLITE_OK else{throw NativeQuotaFailure(reason:.login)}
        defer{sqlite3_finalize(statement)}
        let step=sqlite3_step(statement)
        if step==SQLITE_BUSY || step==SQLITE_LOCKED {throw NativeQuotaFailure(reason:.unavailable)}
        guard step==SQLITE_ROW,sqlite3_column_bytes(statement,0)<=12288,let bytes=sqlite3_column_text(statement,0) else{throw NativeQuotaFailure(reason:.login)}
        var value=String(cString:bytes).trimmingCharacters(in:.whitespacesAndNewlines)
        if let decoded=try? JSONSerialization.jsonObject(with:Data(value.utf8),options:.fragmentsAllowed) as? String {value=decoded}
        return value
    }
    static func cursor(database:URL,interactive:Bool,now:Date=Date(),password:(String,Bool)throws->String?=keychainPassword)throws->NativeQuotaCredential {
        var value=try cursorStored(database:database)
        let storedFingerprint=AgentEvent.digest(value)
        if value.hasPrefix("cursor-safe-storage:v1:") {
            guard let encrypted=Data(base64Encoded:String(value.dropFirst("cursor-safe-storage:v1:".count))),encrypted.starts(with:Data("v10".utf8)),encrypted.count>3,(encrypted.count-3)%16==0 else{throw NativeQuotaFailure(reason:.invalid)}
            var plain:String?
            for account in ["Cursor Key","Cursor"] {
                if let key=try password(account,interactive),let decoded=try? decryptCursor(encrypted,password:key) {plain=decoded;break}
            }
            guard let decoded=plain else{throw NativeQuotaFailure(reason:.authorization)};value=decoded
        } else if value.hasPrefix("cursor-safe-storage:") {throw NativeQuotaFailure(reason:.invalid)}
        let subject=try jwt(value,now:now)
        guard let encoded=(subject+"::"+value).addingPercentEncoding(withAllowedCharacters:.alphanumerics) else{throw NativeQuotaFailure(reason:.invalid)}
        return NativeQuotaCredential(endpoint:URL(string:"https://cursor.com/api/usage-summary")!,headers:["Cookie":"WorkosCursorSessionToken="+encoded],owner:AgentEvent.digest("cursor|"+subject),fingerprint:storedFingerprint,recheck:{AgentEvent.digest(try cursorStored(database:database))})
    }
    static func kimi(home:URL,environment:[String:String],now:Date=Date())throws->NativeQuotaCredential {
        let overrides=["KIMI_CODE_BASE_URL","KIMI_CODE_OAUTH_HOST","KIMI_OAUTH_HOST"].contains{environment[$0]?.isEmpty==false}
        // CLI credentials have no issuing-host metadata. Never send them to an override or another region.
        let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.0.0"
        let os=ProcessInfo.processInfo.operatingSystemVersion,osText="\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        var headers=["X-Msh-Platform":"kimi_code_cli","X-Msh-Version":version,"User-Agent":AppMetadata.userAgent,
                     "X-Msh-Device-Name":"Vibe Companion","X-Msh-Device-Model":"macOS "+osText,"X-Msh-Os-Version":osText]
        let key=environment["KIMI_CODE_API_KEY"]?.trimmingCharacters(in:.whitespacesAndNewlines)
        let credential:String,identity:String
        var endpoint=URL(string:"https://api.kimi.com/coding/v1/usages")!
        if let key,!key.isEmpty {
            guard token(key) else{throw NativeQuotaFailure(reason:.invalid)}
            if let base=environment["KIMI_CODE_BASE_URL"],!base.isEmpty {
                guard ["https://api.kimi.com/coding/v1","https://api.kimi.com/coding/v1/","https://api.kimi.ai/coding/v1","https://api.kimi.ai/coding/v1/"].contains(base) else{throw NativeQuotaFailure(reason:.invalid)}
                endpoint=URL(string:base.trimmingCharacters(in:CharacterSet(charactersIn:"/"))+"/usages")!
            }
            credential=key;identity=AgentEvent.digest("key|"+key)
        } else {
            guard !overrides,let data=try NativeQuotaFile.read(home.appendingPathComponent("credentials/kimi-code.json"),limit:32768),
                  let body=try JSONSerialization.jsonObject(with:data) as? [String:Any],let access=body["access_token"] as? String,token(access) else{throw NativeQuotaFailure(reason:.login)}
            let raw=body["expires_at"],expires=AgentQuotaSample.number(raw) ?? (raw as? String).flatMap(Double.init)
            guard let expires,expires.isFinite,expires>now.timeIntervalSince1970+60 else{throw NativeQuotaFailure(reason:.expired)}
            credential=access;identity=AgentEvent.digest(data.base64EncodedString())
        }
        if let data=try NativeQuotaFile.read(home.appendingPathComponent("device_id"),limit:256,privateOnly:false),let device=String(data:data,encoding:.utf8)?.trimmingCharacters(in:.whitespacesAndNewlines),token(device) {headers["X-Msh-Device-Id"]=device}
        headers["Authorization"]="Bearer "+credential
        return NativeQuotaCredential(endpoint:endpoint,headers:headers,owner:AgentEvent.digest("kimi|"+identity),fingerprint:AgentEvent.digest(endpoint.absoluteString+"|"+identity),recheck:{try kimi(home:home,environment:environment).fingerprint})
    }
    static func live(_ agent:AgentID,interactive:Bool)throws->NativeQuotaCredential {
        if agent == .cursor {return try cursor(database:FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb"),interactive:interactive)}
        return try kimi(home:AgentNativeIntegration.kimiHome,environment:ProcessInfo.processInfo.environment)
    }
}

private final class NativeQuotaRedirectPolicy:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void) {completionHandler(nil)}
}
enum AgentAccountQuota {
    static let agents:[AgentID]=[.cursor,.kimi]
    static func fetch(_ request:URLRequest,configuration:URLSessionConfiguration = .ephemeral,timeout:TimeInterval=15) async throws->Data {
        configuration.httpCookieStorage=nil;configuration.httpShouldSetCookies=false;configuration.urlCredentialStorage=nil;configuration.urlCache=nil
        configuration.timeoutIntervalForRequest=min(12,timeout);configuration.timeoutIntervalForResource=timeout
        let session=URLSession(configuration:configuration,delegate:NativeQuotaRedirectPolicy(),delegateQueue:nil);defer{session.invalidateAndCancel()}
        var boundedRequest=request;boundedRequest.timeoutInterval=min(request.timeoutInterval,timeout)
        let (bytes,response)=try await session.bytes(for:boundedRequest)
        guard let http=response as? HTTPURLResponse else{throw NativeQuotaFailure(reason:.invalid)}
        if http.statusCode==401 || http.statusCode==403 {throw NativeQuotaFailure(reason:.login)}
        guard http.statusCode==200 else {
            throw NativeQuotaFailure(reason:.unavailable,retryAfter:retryDelay(http.value(forHTTPHeaderField:"Retry-After")))
        }
        guard response.expectedContentLength<=131072 else{throw NativeQuotaFailure(reason:.oversize)}
        var data=Data();for try await byte in bytes {if data.count%1024==0 {try Task.checkCancellation()};guard data.count<131072 else{throw NativeQuotaFailure(reason:.oversize)};data.append(byte)}
        return data
    }
    static func retryDelay(_ value:String?,now:Date=Date())->TimeInterval {
        guard let value else{return 0}
        if let seconds=Double(value),seconds.isFinite {return min(max(seconds,0),86400)}
        let format=DateFormatter();format.locale=Locale(identifier:"en_US_POSIX");format.timeZone=TimeZone(secondsFromGMT:0);format.dateFormat="EEE, dd MMM yyyy HH:mm:ss zzz"
        return format.date(from:value).map{min(max($0.timeIntervalSince(now),0),86400)} ?? 0
    }
    static func read(agent:AgentID,interactive:Bool=false,credential:((Bool)throws->NativeQuotaCredential)?=nil,transport:(URLRequest) async throws->Data = {try await fetch($0)},now:Date?=nil) async throws->AgentQuotaSample {
        guard agents.contains(agent) else{throw NativeQuotaFailure(reason:.invalid)}
        let load=credential ?? {try NativeQuotaCredentials.live(agent,interactive:$0)}
        try Task.checkCancellation()
        let before:NativeQuotaCredential
        do {before=try load(interactive)} catch let error as NativeQuotaFailure {
            if error.reason == .invalid {throw NativeQuotaFailure(reason:.login)};throw error
        } catch {throw NativeQuotaFailure(reason:.login)}
        guard ["https://cursor.com/api/usage-summary","https://api.kimi.com/coding/v1/usages","https://api.kimi.ai/coding/v1/usages"].contains(before.endpoint.absoluteString),
              (agent == .cursor)==(before.endpoint.host=="cursor.com") else{throw NativeQuotaFailure(reason:.invalid)}
        var request=URLRequest(url:before.endpoint);request.httpMethod="GET";request.timeoutInterval=12;request.setValue("application/json",forHTTPHeaderField:"Accept")
        for (key,value) in before.headers {request.setValue(value,forHTTPHeaderField:key)}
        let data=try await transport(request);try Task.checkCancellation()
        if let recheck=before.recheck {
            guard let fingerprint=try? recheck(),fingerprint==before.fingerprint else{throw NativeQuotaFailure(reason:.changed)}
        } else {
            let after=try load(false)
            guard before.fingerprint==after.fingerprint,before.owner==after.owner else{throw NativeQuotaFailure(reason:.changed)}
        }
        return try parse(agent:agent,data:data,owner:before.owner,now:now ?? Date())
    }
    static func date(_ raw:Any?)->TimeInterval? {
        guard let text=raw as? String else{return nil};let parser=ISO8601DateFormatter();parser.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        return (parser.date(from:text) ?? ISO8601DateFormatter().date(from:text))?.timeIntervalSince1970
    }
    static func parse(agent:AgentID,data:Data,owner:String,now:Date=Date())throws->AgentQuotaSample {
        guard data.count<=131072,let root=try JSONSerialization.jsonObject(with:data) as? [String:Any] else{throw NativeQuotaFailure(reason:.invalid)}
        var metrics=[AgentQuotaMetric]()
        func add(_ label:String,_ used:Double?,minutes:Int=0,reset:Any?=nil) {
            guard let used,used.isFinite,used>=0,used<=100 else{return}
            let deadline=date(reset);if reset != nil && (deadline==nil || deadline!<=now.timeIntervalSince1970) {return}
            metrics.append(AgentQuotaMetric(label:label,remaining:max(0,100-used),minutes:minutes,resetsAt:deadline))
        }
        if agent == .cursor {
            let individual=root["individualUsage"] as? [String:Any],plan=individual?["plan"] as? [String:Any],end=root["billingCycleEnd"]
            func pool(_ p:[String:Any]?)->Double? {guard let used=AgentQuotaSample.number(p?["used"]),let limit=AgentQuotaSample.number(p?["limit"]),used>=0,limit>0 else{return nil};return min(100,used/limit*100)}
            add("Included",AgentQuotaSample.number(plan?["totalPercentUsed"]) ?? pool(plan),reset:end)
            add("Auto",AgentQuotaSample.number(plan?["autoPercentUsed"]),reset:end)
            add("API",AgentQuotaSample.number(plan?["apiPercentUsed"]),reset:end)
            if metrics.isEmpty {add("Personal cap",pool(individual?["overall"] as? [String:Any]),reset:end)}
            if metrics.isEmpty {add("Team pool",pool((root["teamUsage"] as? [String:Any])?["pooled"] as? [String:Any]),reset:end)}
        } else if agent == .kimi {
            let pools=root["usages"] as? [String:Any]
            for (key,label,minutes) in [("limit_5h","5h",300),("limit_7d","Weekly",10080),("limit_month_total","Monthly",43200)] {
                guard let pool=pools?[key] as? [String:Any] else{continue}
                let ratio=AgentQuotaSample.number(pool["used_ratio"] ?? pool["usedRatio"])
                add(label,ratio.map{min($0,1)*100},minutes:minutes,reset:pool["reset_time"] ?? pool["resetTime"])
            }
            func numeric(_ raw:Any?)->Double? {
                if let n=AgentQuotaSample.number(raw) {return n}
                guard let s=raw as? String,s.range(of:#"^[0-9]+(?:\.[0-9]+)?$"#,options:.regularExpression) != nil,let n=Double(s),n.isFinite else{return nil};return n
            }
            func countWindow(_ detail:[String:Any])->Double? {
                guard let limit=numeric(detail["limit"]),limit>0 else{return nil}
                if let used=numeric(detail["used"]),used>=0 {return min(100,used/limit*100)}
                guard let remaining=numeric(detail["remaining"]),remaining>=0,remaining<=limit else{return nil};return (1-remaining/limit)*100
            }
            func legacy(_ detail:[String:Any],label:String,minutes:Int) {
                guard let used=countWindow(detail) else{return}
                let reset=detail["resetTime"] ?? detail["reset_time"] ?? detail["resetAt"] ?? detail["reset_at"]
                if let i=metrics.firstIndex(where:{$0.minutes==minutes}) {
                    // The upstream API can report zero ratios while its explicit
                    // counts report exhaustion. Compare only the same window.
                    if let a=metrics[i].resetsAt,let b=date(reset),abs(a-b)<=2 {metrics[i].remaining=min(metrics[i].remaining,max(0,100-used))}
                } else {add(label,used,minutes:minutes,reset:reset)}
            }
            if let weekly=root["usage"] as? [String:Any] {legacy(weekly,label:"Weekly",minutes:10080)}
            if let limits=root["limits"] as? [[String:Any]] {
                for limit in limits.prefix(16) {
                    let window=limit["window"] as? [String:Any]
                    guard let duration=AgentQuotaSample.number(window?["duration"]),duration.rounded()==duration,duration>0,
                          let unit=window?["timeUnit"] as? String,let multiple=["TIME_UNIT_MINUTE":1,"TIME_UNIT_HOUR":60,"TIME_UNIT_DAY":1440][unit],
                          duration*Double(multiple)<=527040,let detail=limit["detail"] as? [String:Any] else{continue}
                    let minutes=Int(duration)*multiple
                    legacy(detail,label:minutes==300 ? "5h":"Rate \(minutes)m",minutes:minutes)
                }
            }
            metrics.sort{$0.minutes<$1.minutes}
        }
        guard !metrics.isEmpty else{throw NativeQuotaFailure(reason:.invalid)}
        let sample=AgentQuotaSample(agent:agent,owner:owner,captured:now,items:metrics)
        guard sample.valid(at:now) else{throw NativeQuotaFailure(reason:.invalid)};return sample
    }
}
