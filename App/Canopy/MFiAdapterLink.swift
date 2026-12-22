import ExternalAccessory
import Foundation
import OBDKit
import os

/// The real MX+, through Apple's ExternalAccessory framework. The only code that knows about it.
///
/// Swift note: the framework hands over two byte streams that report to a "run loop", a thread that waits
/// for events. This class gives them a thread of their own. `session` and `outgoing` are used only on that
/// thread and the rest is behind a lock, which the compiler can't check, hence `@unchecked Sendable`.
final class MFiAdapterLink: NSObject, AdapterLink, StreamDelegate, @unchecked Sendable {
    static let protocolName = "com.obdlink"

    enum Failure: Error { case noAdapter, sessionRefused }

    let incoming: AsyncStream<Data>
    private let output: AsyncStream<Data>.Continuation
    private let loop = OSAllocatedUnfairLock<CFRunLoop?>(uncheckedState: nil)
    private let closed = OSAllocatedUnfairLock(initialState: false)
    private var session: EASession?
    private var outgoing = Data()
    private let unsent = OSAllocatedUnfairLock(initialState: 0)
    var unsentBytes: Int { unsent.withLock { $0 } }

    override init() {
        (incoming, output) = AsyncStream.makeStream()
        super.init()
    }

    static func connectedAdapter() -> EAAccessory? {
        EAAccessoryManager.shared().connectedAccessories.first { $0.protocolStrings.contains(protocolName) }
    }

    func open() async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
            let thread = Thread { [self] in run(c) }
            thread.name = "canopy.adapter"
            thread.qualityOfService = .userInitiated
            thread.start()
        }
    }

    private func run(_ started: CheckedContinuation<Void, any Error>) {
        guard let accessory = Self.connectedAdapter() else { return started.resume(throwing: Failure.noAdapter) }
        guard let s = EASession(accessory: accessory, forProtocol: Self.protocolName),
              let input = s.inputStream, let out = s.outputStream else {
            return started.resume(throwing: Failure.sessionRefused)
        }
        session = s
        for stream in [input, out] as [Stream] {
            stream.delegate = self
            stream.schedule(in: .current, forMode: .default)
            stream.open()
        }
        loop.withLockUnchecked { $0 = CFRunLoopGetCurrent() }
        started.resume()
        while !closed.withLock({ $0 }) { RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 1)) }
        for stream in [input, out] as [Stream] {
            stream.close()
            stream.remove(from: .current, forMode: .default)
            stream.delegate = nil
        }
        session = nil
        loop.withLockUnchecked { $0 = nil }
    }

    func send(_ command: AdapterCommand) {
        onThread { [self] in
            outgoing.append(command.bytes)
            flush()
        }
    }

    func close() {
        closed.withLock { $0 = true }
        output.finish()
        onThread {}
    }

    private func onThread(_ work: @escaping () -> Void) {
        loop.withLockUnchecked { l in
            guard let l else { return }
            CFRunLoopPerformBlock(l, CFRunLoopMode.defaultMode.rawValue, work)
            CFRunLoopWakeUp(l)
        }
    }

    private func flush() {
        defer { let left = outgoing.count; unsent.withLock { $0 = left } }
        guard let out = session?.outputStream else { return }
        while !outgoing.isEmpty, out.hasSpaceAvailable {
            let n = outgoing.withUnsafeBytes { out.write($0.bindMemory(to: UInt8.self).baseAddress!, maxLength: $0.count) }
            guard n > 0 else { return }
            outgoing.removeFirst(n)
        }
    }

    func stream(_ stream: Stream, handle event: Stream.Event) {
        switch event {
        case .hasBytesAvailable:
            guard let input = stream as? InputStream else { return }
            var chunk = [UInt8](repeating: 0, count: 1024)
            while input.hasBytesAvailable {
                let n = input.read(&chunk, maxLength: chunk.count)
                guard n > 0 else { break }
                output.yield(Data(chunk[..<n]))
            }
        case .hasSpaceAvailable: flush()
        case .endEncountered, .errorOccurred: close()
        default: break
        }
    }
}
