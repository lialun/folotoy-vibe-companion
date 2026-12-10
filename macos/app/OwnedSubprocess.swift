import Foundation
import Darwin

// Create only after Process.run() succeeds. The launching worker owns close();
// no main-thread wait, process-name search or signal to the caller's group.
final class OwnedSubprocess {
    private let process:Process
    private let group:pid_t?
    private var closed=false

    init(_ process:Process) {
        self.process=process
        let pid=process.processIdentifier,pgid=getpgid(process.processIdentifier)
        group=pid>1 && pgid==pid && pgid != getpgrp() ? pgid:nil
    }

    func close(grace:TimeInterval=0.25) {
        guard !closed else{return};closed=true
        let pid=process.processIdentifier
        if let group { _=Darwin.kill(-group,SIGTERM) }
        else if process.isRunning { process.terminate() }
        let deadline=ProcessInfo.processInfo.systemUptime+grace
        while ProcessInfo.processInfo.systemUptime<deadline {
            let descendants=group.map{Darwin.kill(-$0,0)==0} ?? false
            if !process.isRunning && !descendants {break}
            Thread.sleep(forTimeInterval:0.01)
        }
        // Foundation gives launched tasks a separate group on macOS. Check
        // ownership rather than assuming that on every supported runtime.
        if let group,Darwin.kill(-group,0)==0 { _=Darwin.kill(-group,SIGKILL) }
        if process.isRunning,pid>1 { _=Darwin.kill(pid,SIGKILL) }
        process.waitUntilExit()
    }
}
