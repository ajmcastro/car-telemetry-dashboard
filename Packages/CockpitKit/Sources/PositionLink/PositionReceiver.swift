import Foundation
import Network

/// The iPad's side: announces itself on the local network and takes positions from the iPhone.
///
/// The iPad listens and the iPhone calls, because iOS shuts down listeners of apps in the background
/// and the iPhone app has to work with the screen locked.
public final class PositionReceiver: @unchecked Sendable {
    public enum Event: Sendable, Equatable {
        case listening(port: UInt16)
        case connected(String)
        case fix(PositionFix)
        case disconnected(String)
        case failed(String)
    }

    public let events: AsyncStream<Event>
    private let output: AsyncStream<Event>.Continuation
    private let queue = DispatchQueue(label: "canopy.position.receiver")
    private let name: String?
    private let port: UInt16
    private let loopbackOnly: Bool
    private let silenceLimit: TimeInterval
    private var listener: NWListener?
    /// Connections that haven't said hello yet, and the one in use.
    private var waiting: [LinkConnection] = []
    private var current: LinkConnection?
    private var running = false

    /// - Parameter name: shown on the network; nil announces nothing (tests).
    public init(name: String?, port: UInt16 = PositionLinkDefaults.port, loopbackOnly: Bool = false,
                silenceLimit: TimeInterval = 6) {
        self.name = name
        self.port = port
        self.loopbackOnly = loopbackOnly
        self.silenceLimit = silenceLimit
        (events, output) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(100))
    }

    public func start() {
        queue.async { [self] in
            guard !running else { return }
            running = true
            listen()
        }
    }

    public func stop() {
        queue.sync {
            running = false
            listener?.cancel()
            listener = nil
            waiting.forEach { $0.close("stopped") }
            current?.close("stopped")
        }
    }

    private func listen() {
        guard running, listener == nil else { return }
        let l: NWListener
        do {
            l = try NWListener(using: linkParameters(loopbackOnly: loopbackOnly), on: NWEndpoint.Port(rawValue: port) ?? .any)
        } catch {
            return retry("\(error)")
        }
        if let name { l.service = .init(name: name, type: PositionLinkDefaults.serviceType) }
        l.stateUpdateHandler = { [weak self, weak l] state in
            guard let self, let l, l === listener else { return }
            switch state {
            case .ready: output.yield(.listening(port: l.port?.rawValue ?? 0))
            case .failed(let e), .waiting(let e):
                l.cancel()
                listener = nil
                retry("\(e)")
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        listener = l
        l.start(queue: queue)
    }

    private func retry(_ reason: String) {
        output.yield(.failed(reason))
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.listen() }
    }

    private func accept(_ nw: NWConnection) {
        guard running, waiting.count < 4 else { return nw.cancel() }
        let c = LinkConnection(nw, queue: queue, silenceLimit: silenceLimit) { [weak self] c, e in self?.handle(c, e) }
        waiting.append(c)
        c.start()
    }

    private func handle(_ c: LinkConnection, _ event: LinkConnection.Event) {
        switch event {
        case .ready: break
        case .message(.hello(let phone, let version)):
            guard version == LinkFraming.version else { return c.close("other version") }
            waiting.removeAll { $0 === c }
            // The newest caller wins: a phone that reconnects may beat our notice of the old link dying.
            let old = current
            current = c
            old?.close("replaced")
            output.yield(.connected(phone))
        case .message(.fix(let fix)):
            if c === current { output.yield(.fix(fix)) }
        case .message(.alive): break
        case .closed(let reason):
            waiting.removeAll { $0 === c }
            if c === current {
                current = nil
                output.yield(.disconnected(reason))
            }
        }
    }
}
