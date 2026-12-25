import Foundation
import Network

public enum PositionLinkDefaults {
    public static let serviceType = "_canopy-link._tcp"
    /// Fixed, so that the iPad can also be reached by typing its address.
    public static let port: UInt16 = 52770
}

/// - Parameter tls: nil only for looking around on the network, never for a connection.
func linkParameters(loopbackOnly: Bool, tls: NWProtocolTLS.Options?) -> NWParameters {
    let tcp = NWProtocolTCP.Options()
    tcp.noDelay = true
    tcp.connectionTimeout = 4
    let p = NWParameters(tls: tls, tcp: tcp)
    p.includePeerToPeer = true
    p.allowLocalEndpointReuse = true
    if loopbackOnly { p.requiredInterfaceType = .loopback }
    return p
}

/// One open connection: whole messages in and out, and a heartbeat that closes it when the other side
/// goes quiet.
///
/// Swift note: Network.framework calls back on a queue. Everything here runs on that queue only, which
/// the compiler can't check, hence `@unchecked Sendable`.
final class LinkConnection: @unchecked Sendable {
    enum Event { case ready, message(LinkMessage), refused, closed(String) }

    private let connection: NWConnection
    private let queue: DispatchQueue
    private let silenceLimit: TimeInterval
    private let handler: (LinkConnection, Event) -> Void
    private var framing = LinkFraming()
    private var heard = DispatchTime.now()
    private var ready = false
    private var closed = false
    private var unsent = 0
    private var timer: DispatchSourceTimer?

    init(_ connection: NWConnection, queue: DispatchQueue, silenceLimit: TimeInterval,
         handler: @escaping (LinkConnection, Event) -> Void) {
        self.connection = connection
        self.queue = queue
        self.silenceLimit = silenceLimit
        self.handler = handler
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                ready = true
                heard = .now()
                handler(self, .ready)
                receive()
            case .waiting(let e), .failed(let e):
                // The other side has another code, or none.
                if case .tls = e, !ready { handler(self, .refused) }
                close("no connection: \(e)")
            default: break
            }
        }
        let t = DispatchSource.makeTimerSource(queue: queue)
        let beat = silenceLimit / 3
        t.schedule(deadline: .now() + beat, repeating: beat)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            let quiet = Double(DispatchTime.now().uptimeNanoseconds - heard.uptimeNanoseconds) / 1e9
            if quiet > silenceLimit { close("silent for \(Int(quiet.rounded())) s") } else if ready { send(.alive(time: Date().timeIntervalSince1970)) }
        }
        t.resume()
        timer = t
        connection.start(queue: queue)
    }

    func send(_ message: LinkMessage) {
        // A position that can't leave now is worthless later: skip it rather than queue it.
        guard !closed, ready, unsent < 4096, let data = try? LinkFraming.encode(message) else { return }
        unsent += data.count
        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            unsent -= data.count
            if let error { close("send: \(error)") }
        })
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 << 10) { [weak self] data, _, done, error in
            guard let self, !closed else { return }
            if let data, !data.isEmpty {
                heard = .now()
                do { for m in try framing.append(data) { handler(self, .message(m)) } }
                catch { return close("unreadable data") }
            }
            if done { close("closed by the other side") } else if let error { close("receive: \(error)") } else { receive() }
        }
    }

    func close(_ reason: String) {
        guard !closed else { return }
        closed = true
        timer?.cancel()
        connection.stateUpdateHandler = nil
        connection.cancel()
        handler(self, .closed(reason))
    }
}
