import Foundation

let v = "1.1.3", target = DesktopRoute.package("1.1.3")
func valid(_ version:String = v, _ number:String = "1001003", _ url:String? = target, signed:Bool = true) -> Bool {
    DesktopRoute.eligible(current:"1.1.2",currentBuild:"3",version:version,buildNumber:number,url:url,signed:signed)
}
precondition(valid() && !valid(signed:false))
precondition(!valid("1.1.2","1001002",DesktopRoute.package("1.1.2")))
precondition(!valid("1.1.1","1001001",DesktopRoute.package("1.1.1")))
precondition(!valid(v,"1") && !valid(v,"1001004") && !valid(v,"1001003",nil))
precondition(!valid(v,"1001003",target+"?redirect") && !valid(v,"1001003",DesktopRoute.proxy+target))
for malformed in ["1.01.3","v1.1.3","1.1","1.1.3-beta","1.1.1000","-1.2.3","1.1.3/.."] {
    precondition(DesktopRoute.build(malformed) == nil)
}
precondition(DesktopRoute.build("1.10.0")! > DesktopRoute.build("1.9.999")!)
for route in DesktopRoute.allCases {
    var attempt = DesktopAttempt(route:route)
    precondition(attempt.mirror == (route == .mirror))
    precondition(!attempt.retry(networkFailure:false))
    precondition(attempt.retry(networkFailure:true) == (route == .automatic))
    precondition(attempt.mirror == (route != .github))
    precondition(!attempt.retry(networkFailure:true))
    precondition(attempt.feedURL == (attempt.mirror ? DesktopRoute.proxy : "")+DesktopRoute.feed)
}
var cadence = DesktopSchedule()
let start = Date()
precondition(!cadence.begin(at:start,manual:false,enabled:false,busy:false))
precondition(cadence.begin(at:start,manual:false,enabled:true,busy:false))
precondition(!cadence.begin(at:start.addingTimeInterval(43199),manual:false,enabled:true,busy:false))
precondition(cadence.begin(at:start.addingTimeInterval(43200),manual:false,enabled:true,busy:false))
precondition(!cadence.begin(at:start,manual:true,enabled:true,busy:true))
precondition(cadence.begin(at:start,manual:true,enabled:false,busy:false))
print("Desktop update policy: signed versions, URLs, fallback, cadence PASS")

let suite = "desktop.policy." + UUID().uuidString
let prefs = UserDefaults(suiteName:suite)!
defer { prefs.removePersistentDomain(forName:suite) }
let intent = DesktopRestart(version:v,paused:true,visible:false)
intent.save(defaults:prefs)
precondition(DesktopRestart.consume(version:"1.1.2",defaults:prefs)==nil)
intent.save(defaults:prefs)
let restored = DesktopRestart.consume(version:v,defaults:prefs)!
precondition(restored.paused && !restored.visible)
precondition(DesktopRestart.consume(version:v,defaults:prefs)==nil)
print("Desktop restart: matching version, window and paused connection PASS")
