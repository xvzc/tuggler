import ApplicationServices
import Dispatch
import Foundation
import Synchronization
import TileCore
import os

private let logger = Logger(subsystem: "io.github.xvzc.tile", category: "EventTap")

/// Owns a session event tap on a dedicated thread so a busy main thread cannot cause
/// `tapDisabledByTimeout`. The callback only does an O(1) keymap lookup under a mutex and hands
/// matched commands to the main thread.
@MainActor
public final class EventTapService: KeymapSink, ClickGuardSink {
    /// Called on the main actor for every matched keybinding.
    public var onCommand: (@MainActor (Command) -> Void)?

    private let context: TapContext
    private var thread: Thread?
    private var retryTimer: Timer?

    public init() {
        context = TapContext()
        context.deliver = { [weak self] command in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.onCommand?(command) }
            }
        }
    }

    public func update(keymap: Keymap?, enabled: Bool) {
        context.state.withLock {
            $0.keymap = keymap
            $0.enabled = enabled && keymap != nil
        }
    }

    public func update(guardedRects: [Rect]) {
        context.state.withLock { $0.clickGuard.rects = guardedRects }
    }

    public var isRunning: Bool { thread != nil }

    /// Creates the tap if it does not exist yet. When creation fails (Input Monitoring or
    /// Accessibility missing), requests Input Monitoring access and retries every 2 seconds.
    /// `onNeedsInputMonitoring` is called with `true` while waiting and `false` once running.
    public func start(onNeedsInputMonitoring: @escaping @MainActor (Bool) -> Void) {
        guard !isRunning else { return }
        if startTap() {
            onNeedsInputMonitoring(false)
            return
        }
        logger.error("Event tap creation failed; requesting Input Monitoring access")
        _ = CGRequestListenEventAccess()
        onNeedsInputMonitoring(true)
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.startTap() {
                    self.retryTimer?.invalidate()
                    self.retryTimer = nil
                    onNeedsInputMonitoring(false)
                } else {
                    _ = CGRequestListenEventAccess()
                }
            }
        }
    }

    public func stop() {
        retryTimer?.invalidate()
        retryTimer = nil
        guard thread != nil else { return }
        thread = nil
        context.stopRunLoop()
    }

    private func startTap() -> Bool {
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
            | mouseEventTypes.reduce(0) { $0 | (1 << $1.rawValue) }
        let refcon = Unmanaged.passUnretained(context).toOpaque()
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: mask, callback: tapCallback, userInfo: refcon)
        else { return false }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            logger.error("Could not create run loop source for event tap")
            CFMachPortInvalidate(tap)
            return false
        }
        context.tap = tap
        let context = self.context
        let box = RunLoopSourceBox(source: source, tap: tap)
        let runLoopPublished = DispatchSemaphore(value: 0)
        let thread = Thread {
            let runLoop = CFRunLoopGetCurrent()
            context.runLoop = runLoop
            CFRunLoopAddSource(runLoop, box.source, .commonModes)
            CGEvent.tapEnable(tap: box.tap, enable: true)
            runLoopPublished.signal()
            CFRunLoopRun()
            CFRunLoopRemoveSource(runLoop, box.source, .commonModes)
            CGEvent.tapEnable(tap: box.tap, enable: false)
            CFMachPortInvalidate(box.tap)
        }
        thread.name = "tile.eventtap"
        thread.qualityOfService = Foundation.QualityOfService.userInteractive
        thread.start()
        // `stop()` needs the run loop, so do not return before the tap thread has published it.
        runLoopPublished.wait()
        self.thread = thread
        logger.info("Event tap started")
        return true
    }
}

private let mouseEventTypes: [CGEventType] = [
    .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged,
    .otherMouseDown, .otherMouseUp, .otherMouseDragged,
]

private struct RunLoopSourceBox: @unchecked Sendable {
    let source: CFRunLoopSource
    let tap: CFMachPort
}

private struct TapState {
    var keymap: Keymap?
    var enabled = false
    /// Key codes whose keyDown was swallowed; their keyUp is swallowed too.
    var swallowedKeyUps: Set<UInt16> = []
    /// Not gated by `enabled`: the rects are empty whenever the guard should not act.
    var clickGuard = ClickGuard()
}

private struct TapHolder: @unchecked Sendable {
    var tap: CFMachPort?
}

private struct RunLoopHolder: @unchecked Sendable {
    var runLoop: CFRunLoop?
}

/// Shared between the main actor and the tap thread; every mutable field is lock-protected or
/// written before the tap thread can observe it.
private final class TapContext: @unchecked Sendable {
    let state = Mutex(TapState())
    private let tapHolder = Mutex(TapHolder())
    nonisolated(unsafe) var deliver: (@Sendable (Command) -> Void)?
    private let runLoopHolder = Mutex(RunLoopHolder())

    var tap: CFMachPort? {
        get { tapHolder.withLock { $0.tap } }
        set { tapHolder.withLock { $0.tap = newValue } }
    }

    var runLoop: CFRunLoop? {
        get { runLoopHolder.withLock { $0.runLoop } }
        set { runLoopHolder.withLock { $0.runLoop = newValue } }
    }

    func clearSwallowedKeyUps() {
        state.withLock {
            $0.swallowedKeyUps.removeAll()
            $0.clickGuard.reset()
        }
    }

    /// Cleared here rather than by the exiting thread so a later tap thread's run loop is never
    /// overwritten.
    func stopRunLoop() {
        runLoopHolder.withLock {
            if let runLoop = $0.runLoop {
                // Queued rather than a direct `CFRunLoopStop`: a stop issued before the thread
                // enters `CFRunLoopRun()` would be reset on entry and lost.
                CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
                    CFRunLoopStop(CFRunLoopGetCurrent())
                }
                CFRunLoopWakeUp(runLoop)
            }
            $0.runLoop = nil
        }
    }

    func handle(type: CGEventType, event: CGEvent) -> Bool {
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        switch type {
        case .keyDown:
            let modifiers = FlagMapping.modifiers(fromCGEventFlagsRawValue: event.flags.rawValue)
            let command: Command? = state.withLock { state in
                guard state.enabled, let command = state.keymap?.match(keyCode: keyCode, modifiers: modifiers)
                else {
                    // A passed-through keyDown owns its keyUp.
                    state.swallowedKeyUps.remove(keyCode)
                    return nil
                }
                state.swallowedKeyUps.insert(keyCode)
                return command
            }
            guard let command else { return false }
            // Autorepeat keyDowns re-run the command by design.
            deliver?(command)
            return true
        case .keyUp:
            return state.withLock { $0.swallowedKeyUps.remove(keyCode) != nil }
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp,
            .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            return handleMouse(type: type, location: event.location)
        default:
            return false
        }
    }

    private func handleMouse(type: CGEventType, location: CGPoint) -> Bool {
        let phase: MousePhase
        let button: MouseButton
        switch type {
        case .leftMouseDown: (phase, button) = (.down, .left)
        case .leftMouseDragged: (phase, button) = (.dragged, .left)
        case .leftMouseUp: (phase, button) = (.up, .left)
        case .rightMouseDown: (phase, button) = (.down, .right)
        case .rightMouseDragged: (phase, button) = (.dragged, .right)
        case .rightMouseUp: (phase, button) = (.up, .right)
        case .otherMouseDown: (phase, button) = (.down, .other)
        case .otherMouseDragged: (phase, button) = (.dragged, .other)
        default: (phase, button) = (.up, .other)
        }
        let swallow = state.withLock {
            $0.clickGuard.shouldSwallow(phase, button: button, at: Point(x: location.x, y: location.y))
        }
        if swallow && phase == .down { logger.info("Swallowed a click on a parked window") }
        return swallow
    }
}

private func tapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let context = Unmanaged<TapContext>.fromOpaque(refcon).takeUnretainedValue()
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        logger.error("Event tap disabled by system (\(type.rawValue)); re-enabling")
        // Key releases may have been lost while disabled, so stale entries must not swallow later keyUps.
        context.clearSwallowedKeyUps()
        if let tap = context.tap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    default:
        return context.handle(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
    }
}
