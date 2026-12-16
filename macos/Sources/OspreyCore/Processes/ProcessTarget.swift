import Darwin
import Foundation

/// Match the sampled process lifetime before sending a user-requested signal.
struct ProcessTarget: Equatable {
    let pid: Int32
    let name: String
    let startTime: UInt64

    var canSignal: Bool { pid > 1 && pid != getpid() && startTime != 0 }

    func terminate(force: Bool) throws {
        guard canSignal else { throw POSIXError(.EPERM) }
        var info = rusage_info_v2()
        let status = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        guard status == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .ESRCH) }
        guard startTime == info.ri_proc_start_abstime else { throw POSIXError(.ESRCH) }
        guard kill(pid, force ? SIGKILL : SIGTERM) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EPERM) }
    }
}
