import Foundation
import Network

/// The iPhone's side: finds the iPad, sends positions, and reconnects for as long as it runs.
public final class PositionSender: @unchecked Sendable {
    public enum Target: Sendable, Equatable {
        case automatic
        /// Typed by hand, for networks where the iPad can't be found by itself.
        case address(String, port: UInt16)
    }

    public enum Event: Sendable, Equatable {
        case searching
        case connected(String)
        case disconnected(String)
        case searchFailed(String)
    }

    public let events: AsyncStream<Event>
    private let output: AsyncStream<Event>.Continuation
    private let queue = DispatchQueue(label: "canopy.position.sender")
    private let name: String
    private let target: Target
    private let loopbackOnly: Bool
    private let silenceLimit: TimeInterval
    private var browser: NWBrowser?
    private var found: [NWEndpoint] = []
    private var connection: LinkConnection?
    private var peer = ""
    private var isReady = false
    private var retryScheduled = false
    private var running = false

    public init(name: String, target: Target = .automatic, loopbackOnly: Bool = false, silenceLimit: TimeInterval = 6) {
        self.name = name
        self.target = target
        self.loopbackOnly = loopbackOnly
        self.silenceLimit = silenceLimit
        (events, output) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(100))
    }

    public func start() {
        queue.async { [self] in
            guard !running else { return }
            running = true
            output.yield(.searching)
            if target == .automatic { browse() }
            connect()
        }
    }

    public func stop() {
        queue.sync {
            running = false
            browser?.cancel()
            browser = nil
            connection?.close("stopped")
        }
    }

    /// Sends a position if the iPad is connected; otherwise drops it.
    public func send(_ fix: PositionFix) {
        queue.async { [self] in if isReady { connection?.send(.fix(fix)) } }
    }

    private func browse() {
        guard running, browser == nil else { return }
        let b = NWBrowser(for: .bonjour(type: PositionLinkDefaults.serviceType, domain: nil),
                          using: linkParameters(loopbackOnly: false))
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            found = results.map(\.endpoint).sorted { "\($0)" < "\($1)" }
            connect()
        }
        b.stateUpdateHandler = { [weak self, weak b] state in
            guard let self, let b, b === browser else { return }
            switch state {
            // Waiting is what a refused local network permission looks like.
            case .waiting(let e): output.yield(.searchFailed("\(e)"))
            case .failed(let e):
                output.yield(.searchFailed("\(e)"))
                b.cancel()
                browser = nil
                queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.browse() }
            default: break
            }
        }
        browser = b
        b.start(queue: queue)
    }

    private func connect() {
        guard running, connection == nil else { return }
        let endpoint: NWEndpoint
        switch target {
        case .automatic:
            guard let first = found.first else { return }
            endpoint = first
        case .address(let host, let port):
            endpoint = .hostPort(host: .init(host), port: .init(rawValue: port) ?? .any)
        }
        if case .service(let name, _, _, _) = endpoint { peer = name } else { peer = "\(endpoint)" }
        let nw = NWConnection(to: endpoint, using: linkParameters(loopbackOnly: loopbackOnly))
        let c = LinkConnection(nw, queue: queue, silenceLimit: silenceLimit) { [weak self] c, e in self?.handle(c, e) }
        connection = c
        c.start()
    }

    private func handle(_ c: LinkConnection, _ event: LinkConnection.Event) {
        guard c === connection else { return }
        switch event {
        case .ready:
            isReady = true
            c.send(.hello(name: name, version: LinkFraming.version))
            output.yield(.connected(peer))
        case .message: break
        case .closed(let reason):
            connection = nil
            // Only report a loss of something that was there; failed attempts repeat every second.
            if isReady { output.yield(.disconnected(reason)) }
            isReady = false
            guard running, !retryScheduled else { return }
            retryScheduled = true
            queue.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.retryScheduled = false
                self?.connect()
            }
        }
    }
}
