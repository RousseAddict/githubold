import UIKit

private var capturedException = false

/// Crash capture for this ad-hoc, no-Xcode-console pipeline (pattern borrowed from
/// elementold). Records an uncaught NSException, a fatal signal or a wedged main thread,
/// together with a full timestamped breadcrumb trail; AppDelegate shows the whole thing
/// on the next launch, where it can be copied to the pasteboard.
enum CrashLogger {
    private static let lock = NSLock()
    private static let started = Date()

    /// Ring buffer of checkpoints. A signal crash carries no usable symbols on this
    /// toolchain and a hang carries none at all, so the trail is what actually localises
    /// the fault. Capped so a long session cannot grow it without bound.
    private static var trail: [String] = []
    private static let maxTrail = 300

    // MARK: - Files
    //
    // Nothing on the failure path may touch UserDefaults: if the main thread is wedged
    // inside CFPreferences then writing a default from the watchdog would deadlock too.
    // Plain file writes and `_exit` cannot deadlock.

    private static let cachesDir =
        NSSearchPathForDirectoriesInDomains(.cachesDirectory, .userDomainMask, true).first
            ?? NSTemporaryDirectory()

    private static let tracePath = (cachesDir as NSString).appendingPathComponent("trace.txt")
    private static let prevTracePath = (cachesDir as NSString).appendingPathComponent("trace-prev.txt")
    private static let hangPath = (cachesDir as NSString).appendingPathComponent("hang.txt")
    private static let crashPath = (cachesDir as NSString).appendingPathComponent("crash.txt")

    // MARK: - Breadcrumbs

    /// Cheap: an in-memory append only. The trail reaches disk from the watchdog thread
    /// once a second and synchronously from every failure handler, so individual
    /// checkpoints cost no I/O — the earlier one-synchronize-per-crumb version was too
    /// expensive on an A5 to leave breadcrumbs everywhere, which is what is needed here.
    static func breadcrumb(_ s: String) {
        let t = Date().timeIntervalSince(started)
        let line = String(format: "%8.3f %@ %@", t, Thread.isMainThread ? "M" : "B", s)
        lock.lock()
        trail.append(line)
        if trail.count > maxTrail { trail.removeFirst(trail.count - maxTrail) }
        lock.unlock()
    }

    private static func trailText() -> String {
        lock.lock(); let t = trail; lock.unlock()
        return t.joined(separator: "\n")
    }

    private static func write(_ s: String, to path: String) {
        _ = (s.data(using: .utf8) as NSData?)?.write(toFile: path, atomically: true)
    }

    private static func traceDocument() -> String {
        return header() + "\n\n=== trace (newest last) ===\n" + trailText()
    }

    private static func flushTrail() {
        write(traceDocument(), to: tracePath)
    }

    // MARK: - Environment

    private static func machine() -> String {
        var s = utsname()
        uname(&s)
        return withUnsafePointer(to: &s.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
        }
    }

    private static func header() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let info = Bundle.main.infoDictionary ?? [:]
        let version = (info["CFBundleShortVersionString"] as? String) ?? "?"
        let build = (info["CFBundleVersion"] as? String) ?? "?"
        return "=== githubold report ===\n"
            + "started: \(f.string(from: started))\n"
            + "written: \(f.string(from: Date()))\n"
            + "app:     \(version) (\(build))\n"
            + "device:  \(machine())  iOS \(UIDevice.current.systemVersion)"
    }

    // MARK: - Install

    static func install() {
        // Roll the previous run's trace aside before this run starts overwriting it.
        let fm = FileManager.default
        try? fm.removeItem(atPath: prevTracePath)
        try? fm.moveItem(atPath: tracePath, toPath: prevTracePath)

        NSSetUncaughtExceptionHandler { exception in
            let msg = "NSException: \(exception.name.rawValue)\n"
                + (exception.reason ?? "(no reason)")
                + "\n\n" + exception.callStackSymbols.joined(separator: "\n")
            CrashLogger.record(msg)
            capturedException = true
        }
        // Foundation's default handler calls abort() immediately after ours runs, so
        // SIGABRT fires too. `capturedException` stops the signal handler overwriting
        // the far more useful NSException text with a generic "Signal 6".
        for sig in [SIGABRT, SIGILL, SIGSEGV, SIGFPE, SIGBUS, SIGTRAP] {
            signal(sig) { s in
                if !capturedException {
                    CrashLogger.record("Signal \(s) (\(CrashLogger.signalName(s)))\n\n"
                        + "=== backtrace ===\n"
                        + Thread.callStackSymbols.joined(separator: "\n"))
                }
                // MUST be _exit, never exit(). exit() runs the atexit/__cxa_finalize
                // chain, and this binary's static OpenSSL registers OPENSSL_cleanup
                // there — which deadlocks (observed: CONF_modules_unload →
                // ossl_synchronize_rcu → dyld_stub_binder, wedged). That turned every
                // real crash into a bogus "main thread hang" from the watchdog and hid
                // the actual fault completely.
                _exit(128 + s)
            }
        }
    }

    private static func signalName(_ s: Int32) -> String {
        switch s {
        case SIGABRT: return "SIGABRT — abort"
        case SIGILL:  return "SIGILL — illegal instruction"
        case SIGSEGV: return "SIGSEGV — bad memory access"
        case SIGFPE:  return "SIGFPE — arithmetic"
        case SIGBUS:  return "SIGBUS — bad address / alignment"
        case SIGTRAP: return "SIGTRAP — Swift runtime trap or force-unwrap"
        default:      return "unknown"
        }
    }

    /// Everything goes to plain files. A signal handler must not touch CFPreferences:
    /// the heap or the preferences lock may be exactly what is broken.
    private static func record(_ reason: String) {
        let text = traceDocument()
        write(text, to: tracePath)
        write(text, to: prevTracePath)
        write(reason, to: crashPath)
    }

    // MARK: - Reading back the previous run

    private static func contents(_ path: String) -> String? {
        guard let d = FileManager.default.contents(atPath: path) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    /// The full report for the previous run, or nil if it ended cleanly. A crash is
    /// reported in preference to a hang: if both files exist the hang is the watchdog
    /// reacting to a process that was already dying.
    static var lastReport: String? {
        guard let reason = contents(crashPath) ?? contents(hangPath) else { return nil }
        return "reason:\n" + reason + "\n\n" + (contents(prevTracePath) ?? "(no trace captured)")
    }

    static func clearCrash() {
        let fm = FileManager.default
        try? fm.removeItem(atPath: crashPath)
        try? fm.removeItem(atPath: hangPath)
        try? fm.removeItem(atPath: prevTracePath)
    }

    // MARK: - Hang detection

    /// A wedged main thread raises no signal and throws no exception, so none of the
    /// handlers above ever fire — the app just sits there and the user force-quits,
    /// losing all evidence. A background pinger turns that into a readable report.
    private static var tick = 0

    private static var mainThread: pthread_t?
    private static var stackText: String?
    private static var stackReady = false

    /// The stack of the thread that is stuck, which is the one thing breadcrumbs cannot
    /// give. SIGUSR1 is delivered to a specific thread with `pthread_kill`, so the handler
    /// runs on the main thread's own stack even while it is blocked, and
    /// `Thread.callStackSymbols` there unwinds through whatever it is waiting on.
    ///
    /// `backtrace_symbols` mallocs, which is not async-signal-safe — if the main thread is
    /// wedged inside the malloc lock this will hang instead of answering, so it is behind
    /// a timeout. A no-answer is itself a useful result. The process is being killed
    /// either way, so the risk costs nothing.
    private static func captureMainStack() -> String {
        guard let t = mainThread else { return "(main thread handle unknown)" }
        stackText = nil
        stackReady = false
        signal(SIGUSR1) { _ in
            CrashLogger.stackText = Thread.callStackSymbols.joined(separator: "\n")
            CrashLogger.stackReady = true
        }
        guard pthread_kill(t, SIGUSR1) == 0 else { return "(pthread_kill failed)" }
        for _ in 0..<40 {
            if stackReady { return stackText ?? "(empty)" }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return "(main thread did not respond to SIGUSR1 — likely blocked inside malloc)"
    }

    /// `Thread(block:)` is iOS 10+, so the pinger lives on its own serial queue —
    /// which owns one thread for the life of the process, which is the point.
    static func installWatchdog(stallSeconds: Int = 10) {
        mainThread = pthread_self()   // called from didFinishLaunching, i.e. on the main thread
        DispatchQueue(label: "com.githubold.watchdog").async {
            var stalls = 0
            while true {
                lock.lock(); let before = tick; lock.unlock()
                DispatchQueue.main.async { lock.lock(); tick = tick &+ 1; lock.unlock() }
                Thread.sleep(forTimeInterval: 1)
                lock.lock(); let after = tick; lock.unlock()

                stalls = (after == before) ? stalls + 1 : 0
                flushTrail()
                if stalls >= stallSeconds {
                    let stack = captureMainStack()
                    let text = traceDocument()
                    write(text, to: tracePath)
                    write(text, to: prevTracePath)
                    write("Main thread stopped responding for \(stalls)s — deadlock or "
                          + "infinite loop, not a crash.\n\n"
                          + "=== main thread backtrace ===\n" + stack, to: hangPath)
                    _exit(1)
                }
            }
        }
    }
}

/// Shown at launch when the previous run ended badly. Doubles as the escape hatch out of
/// a crash-on-launch loop: dropping the token boots the app back to LoginVC.
final class CrashReportVC: UIViewController {

    private let report: String
    private let onContinue: () -> Void
    private let onSignOut: () -> Void
    private let copyButton = UIButton(type: .roundedRect)

    init(report: String, onContinue: @escaping () -> Void, onSignOut: @escaping () -> Void) {
        self.report = report
        self.onContinue = onContinue
        self.onSignOut = onSignOut
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.white
        let b = view.bounds

        let header = UILabel(frame: CGRect(x: 12, y: 26, width: b.width - 130, height: 22))
        header.autoresizingMask = [.flexibleWidth]
        header.font = UIFont.boldSystemFont(ofSize: 16)
        header.text = "Previous run ended badly"
        view.addSubview(header)

        copyButton.frame = CGRect(x: b.width - 112, y: 22, width: 100, height: 30)
        copyButton.autoresizingMask = [.flexibleLeftMargin]
        copyButton.setTitle("Copy trace", for: .normal)
        copyButton.addTarget(self, action: #selector(copyTapped), for: .touchUpInside)
        view.addSubview(copyButton)

        // Also selectable: the button copies the whole report, manual selection is the
        // fallback for pulling one line out of a long trace.
        let tv = UITextView(frame: CGRect(x: 6, y: 56, width: b.width - 12, height: b.height - 156))
        tv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tv.isEditable = false
        tv.font = UIFont(name: "Courier", size: 10)
        tv.text = report
        view.addSubview(tv)

        let cont = UIButton(type: .roundedRect)
        cont.frame = CGRect(x: 20, y: b.height - 92, width: b.width - 40, height: 36)
        cont.autoresizingMask = [.flexibleWidth, .flexibleTopMargin]
        cont.setTitle("Continue anyway", for: .normal)
        cont.addTarget(self, action: #selector(continueTapped), for: .touchUpInside)
        view.addSubview(cont)

        let out = UIButton(type: .roundedRect)
        out.frame = CGRect(x: 20, y: b.height - 48, width: b.width - 40, height: 36)
        out.autoresizingMask = [.flexibleWidth, .flexibleTopMargin]
        out.setTitleColor(UIColor.red, for: .normal)
        out.setTitle("Sign out and continue", for: .normal)
        out.addTarget(self, action: #selector(signOutTapped), for: .touchUpInside)
        view.addSubview(out)
    }

    @objc private func copyTapped() {
        UIPasteboard.general.string = report
        copyButton.setTitle("Copied", for: .normal)
    }

    @objc private func continueTapped() { onContinue() }
    @objc private func signOutTapped() { onSignOut() }
}
