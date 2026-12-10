import Foundation
import Darwin

enum SubprocessCleanupTests {
    static func run(_ check:(Bool,String)->Void) {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("vibe-process-cleanup-"+UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            defer {try? FileManager.default.removeItem(at:folder)}
            func fixture(_ name:String,_ body:String)throws->URL {
                let file=folder.appendingPathComponent(name)
                try Data(("#!/bin/sh\n"+body).utf8).write(to:file)
                try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:file.path)
                return file
            }
            func pid(_ file:URL,_ suffix:String=".pid")->pid_t? {
                (try? String(contentsOfFile:file.path+suffix,encoding:.utf8)).flatMap(Int32.init)
            }
            func alive(_ value:pid_t)->Bool {Darwin.kill(value,0)==0 || errno != ESRCH}
            func reaped(_ file:URL,_ child:Bool=false)->Bool {
                let pids=[pid(file),child ? pid(file,".child"):nil].compactMap{$0}
                let deadline=ProcessInfo.processInfo.systemUptime+2
                while pids.contains(where:alive) && ProcessInfo.processInfo.systemUptime<deadline {Thread.sleep(forTimeInterval:0.01)}
                let clean = !pids.isEmpty && (!child || pids.count==2) && !pids.contains(where:alive)
                // Clean up a failed fixture before reporting a fatal assertion.
                for value in pids where value>1 && alive(value) {
                    let group=getpgid(value)
                    if group>1 && group != getpgrp() {_=Darwin.kill(-group,SIGKILL)}
                    else {_=Darwin.kill(value,SIGKILL)}
                }
                return clean
            }
            let normal=try fixture("normal","printf '%s' \"$$\" > \"$0.pid\"\nprintf 'quota fixture'\n")
            check(try AntigravityQuota.runCLI(normal,[],timeout:2)==Data("quota fixture".utf8),"normal CLI output is preserved")
            check(reaped(normal),"normal CLI child is reaped")

            let stubborn=try fixture("stubborn","trap '' TERM\nprintf '%s' \"$$\" > \"$0.pid\"\nwhile :; do :; done\n")
            let unrelated=Process();unrelated.executableURL=URL(fileURLWithPath:"/bin/sleep");unrelated.arguments=["30"]
            try unrelated.run();let unrelatedOwner=OwnedSubprocess(unrelated);defer{unrelatedOwner.close()}
            let started=ProcessInfo.processInfo.systemUptime
            var timedOut=false
            do {_=try AntigravityQuota.runCLI(stubborn,[],timeout:0.2)}
            catch AntigravityQuota.Failure.cliUnavailable {timedOut=true}
            catch {check(false,"timeout preserves its expected error")}
            check(reaped(stubborn) && timedOut,"timeout kills and reaps a child that ignores SIGTERM")
            check(ProcessInfo.processInfo.systemUptime-started<3,"timeout cleanup has a short grace period")
            check(unrelated.isRunning,"cleanup does not terminate an unrelated process")

            let cancelled=try fixture("cancelled","trap '' TERM\nprintf '%s' \"$$\" > \"$0.pid\"\nwhile :; do :; done\n")
            let finished=DispatchSemaphore(value:0)
            let task=Task.detached {
                defer{finished.signal()}
                _=try? AntigravityQuota.runCLI(cancelled,[],timeout:10)
            }
            let launchDeadline=ProcessInfo.processInfo.systemUptime+3
            while pid(cancelled)==nil && ProcessInfo.processInfo.systemUptime<launchDeadline {Thread.sleep(forTimeInterval:0.01)}
            let cancelAt=ProcessInfo.processInfo.systemUptime
            task.cancel();task.cancel()
            let stopped=finished.wait(timeout:.now()+3) == .success
            check(reaped(cancelled) && stopped,"cancellation also kills and reaps a stubborn child")
            check(ProcessInfo.processInfo.systemUptime-cancelAt<3,"cancellation does not wait for the query deadline")

            let oversized=try fixture("oversized","trap '' TERM\nprintf '%s' \"$$\" > \"$0.pid\"\nwhile :; do printf '0123456789012345678901234567890123456789012345678901234567890123456789'; done\n")
            var rejected=false
            do {_=try AntigravityQuota.runCLI(oversized,[],timeout:3)}
            catch AntigravityQuota.Failure.badResponse {rejected=true}
            catch {check(false,"oversized output has the expected error")}
            check(reaped(oversized) && rejected,"output limit cleans up the producer before returning")

            let status=try fixture("status","trap '' TERM\nprintf '%s' \"$$\" > \"$0.pid\"\n/bin/sh -c 'trap \"\" TERM; printf %s \"$$\" > \"$0.child\"; while :; do :; done' \"$0\" &\nwait\n")
            AgentQuotaHook.runOriginal(AgentInstaller.quote(status.path),input:Data(repeating:65,count:262144),timeout:0.3)
            check(reaped(status,true),"Claude status timeout stops its shell and descendant without a blocked stdin writer")
            let input=try fixture("input","printf '%s' \"$$\" > \"$0.pid\"\n/bin/cat > \"$0.received\"\n")
            let payload=Data("original status input".utf8)
            AgentQuotaHook.runOriginal(AgentInstaller.quote(input.path),input:payload)
            check(reaped(input) && (try? Data(contentsOf:URL(fileURLWithPath:input.path+".received")))==payload,"Claude original stdin is preserved through EOF")

            func descriptors()->Int {(0..<1024).reduce(0){$0+(fcntl(Int32($1),F_GETFD)>=0 ? 1:0)}}
            let before=descriptors()
            for _ in 0..<4 {
                _=try? AntigravityQuota.runCLI(stubborn,[],timeout:0.1)
                check(reaped(stubborn),"repeated failures leave no owned child")
                _=try? AntigravityQuota.runCLI(folder.appendingPathComponent("missing"),[],timeout:0.1)
            }
            Thread.sleep(forTimeInterval:0.05)
            check(descriptors()<=before+2,"failure/retry and launch failure do not accumulate pipe descriptors")
            print("Owned subprocess cleanup: PASS (normal, timeout, cancellation, output cap, descendant isolation, stdin and repeated failures)")
        } catch {check(false,"subprocess fixtures could not be prepared: "+String(describing:error))}
    }
}
