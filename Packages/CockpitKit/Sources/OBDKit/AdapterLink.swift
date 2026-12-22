import Foundation

/// The wire to an adapter: the real MX+, or the simulated one.
public protocol AdapterLink: Sendable {
    /// Bytes from the adapter. The stream ends when the link is lost or closed.
    var incoming: AsyncStream<Data> { get }
    func open() async throws
    func send(_ command: AdapterCommand)
    func close()
    /// Bytes accepted by `send` that haven't left yet. More than zero after a timeout means that the wire is stuck.
    var unsentBytes: Int { get }
}

extension AdapterLink {
    public var unsentBytes: Int { 0 }
}
