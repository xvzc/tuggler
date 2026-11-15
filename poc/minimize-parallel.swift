// PoC: 여러 앱의 창을 동시에(병렬) 최소화/복원할 수 있는지, 걸리는 시간을 측정한다.
// 사용법:
//   minimize-parallel list
//   minimize-parallel minimize seq|par <wid> <wid> ...
//   minimize-parallel restore  seq|par <wid> <wid> ...
import AppKit
import ApplicationServices

// 비공개(HIServices) — AXUIElement → CGWindowID. AeroSpace 등에서도 사용.
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ el: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError

struct Win { let pid: pid_t; let app: String; let wid: CGWindowID; let title: String; let el: AXUIElement }

func attr<T>(_ el: AXUIElement, _ name: String) -> T? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success else { return nil }
    return v as? T
}

func allWindows() -> [Win] {
    var out: [Win] = []
    for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        guard let wins: [AXUIElement] = attr(ax, kAXWindowsAttribute) else { continue }
        for w in wins {
            var wid: CGWindowID = 0
            guard _AXUIElementGetWindow(w, &wid) == .success else { continue }
            out.append(Win(pid: app.processIdentifier, app: app.localizedName ?? "?", wid: wid,
                           title: attr(w, kAXTitleAttribute) ?? "", el: w))
        }
    }
    return out
}

func onscreen(_ wid: CGWindowID) -> Bool {
    guard let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], wid) as? [[String: Any]],
          let d = info.first else { return false }
    return (d[kCGWindowIsOnscreen as String] as? Bool) ?? false
}

func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }

let args = CommandLine.arguments
print("AXIsProcessTrusted =", AXIsProcessTrusted())
guard AXIsProcessTrusted() else {
    print("손쉬운 사용 권한 없음: 이 바이너리를 실행하는 터미널 앱에 권한을 주세요."); exit(1)
}

if args.count < 2 || args[1] == "list" {
    for w in allWindows() {
        let m: Bool = attr(w.el, kAXMinimizedAttribute) ?? false
        print("wid=\(w.wid)\tpid=\(w.pid)\tmin=\(m)\tonscreen=\(onscreen(w.wid))\t\(w.app) — \(w.title)")
    }
    exit(0)
}

let minimize = args[1] == "minimize"
let parallel = args[2] == "par"
let ids = Set(args.dropFirst(3).compactMap { CGWindowID($0) })
let targets = allWindows().filter { ids.contains($0.wid) }
guard !targets.isEmpty else { print("대상 창 없음"); exit(1) }
print("\(minimize ? "minimize" : "restore") \(parallel ? "PARALLEL" : "SEQUENTIAL"): \(targets.map { "\($0.app)#\($0.wid)" })")

let t0 = now()
var callEnd = [CGWindowID: Double]()
let lock = NSLock()
func apply(_ w: Win) {
    let s = now()
    let err = AXUIElementSetAttributeValue(w.el, kAXMinimizedAttribute as CFString, minimize as CFBoolean)
    let e = now()
    lock.lock(); callEnd[w.wid] = e - t0; lock.unlock()
    print(String(format: "  call %@#%u: start=%.1fms end=%.1fms (%.1fms) err=%d", w.app, w.wid, s - t0, e - t0, e - s, err.rawValue))
}
if parallel {
    DispatchQueue.concurrentPerform(iterations: targets.count) { apply(targets[$0]) }
} else {
    targets.forEach(apply)
}

// 창이 실제로 화면에서 사라지는/나타나는 시점(애니메이션 종료 근사)을 폴링
var done = [CGWindowID: Double]()
while done.count < targets.count && now() - t0 < 5000 {
    for w in targets where done[w.wid] == nil && onscreen(w.wid) != minimize { done[w.wid] = now() - t0 }
    usleep(5000)
}
for w in targets {
    print(String(format: "  %@#%u: onscreen 상태 변경 @ %@", w.app, w.wid,
                 done[w.wid].map { String(format: "%.0fms", $0) } ?? "timeout"))
}
print(String(format: "total: %.0fms", now() - t0))
