import Foundation
import Network

/// Hands text to the Mobile Dive keyboard, which can enter any language. Key
/// presses can't: what they mean depends on the keyboard in use. It listens
/// only during a call and only inside this phone.
///
/// The idea of a keyboard on a loopback connection, and how to switch to it,
/// follow cell-use by Raynan Wuyep and contributors (Apache License 2.0).
final class KeyboardBridge: @unchecked Sendable {
    enum Outcome { case typed, uncertain, absent }
    static let shared = KeyboardBridge()
    private static let port: NWEndpoint.Port = 47892

    private struct Link { let wire: NWConnection; var data = Data(); var seen = 0.0; var greeted = false }
    // All of this belongs to `queue`.
    private let queue = DispatchQueue(label: "mobiledive.keyboard")
    private var listener: NWListener?
    private var wanted = false
    private var links = [UUID: Link]()
    private var current: UUID?
    private var ever = false
    private var failedAt = -1000.0
    private var waits = [String: CheckedContinuation<Bool, Never>]()
    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// The owner added the keyboard in Settings, or it answered before.
    static var installed: Bool {
        if shared.queue.sync(execute: { shared.ever }) { return true }
        let list = UserDefaults.standard.stringArray(forKey: "AppleKeyboards") ?? []
        let own = (Bundle.main.bundleIdentifier ?? "io.github.zkzlakfn.mobiledive") + "."
        return list.contains { $0.hasPrefix(own) || $0.lowercased().contains("mobiledive") }
    }

    func start() {
        queue.async { [self] in
            wanted = true
            listen()
        }
    }
    func stop() {
        queue.async { [self] in
            wanted = false
            listener?.cancel()
            listener = nil
            for link in links.values { link.wire.cancel() }
            links = [:]
            current = nil
            for wait in waits.values { wait.resume(returning: false) }
            waits = [:]
        }
    }

    /// `next` presses the keys that go `n` keyboards further.
    func enter(_ text: String, next: (Int) async -> Void) async -> Outcome {
        start()
        let known = queue.sync { ever }
        // A field that was just tapped may still be bringing it up.
        var ready = await wait(known ? 0.9 : 0.5)
        if !ready, Self.now - queue.sync(execute: { failedAt }) > 15 {
            for steps in [1, 1, 2, 3] {
                guard !Task.isCancelled else { return .absent }
                await next(steps)
                ready = await wait(1.4)
                if ready { break }
            }
            let at = ready ? -1000.0 : Self.now
            queue.sync { failedAt = at }
        }
        guard ready else { return .absent }
        return await send(text) ? .typed : .uncertain
    }

    private var connected: Bool {
        queue.sync {
            guard let current, let link = links[current] else { return false }
            return Self.now - link.seen < 5
        }
    }
    private func wait(_ seconds: Double) async -> Bool {
        let end = Self.now + seconds
        while !connected {
            guard Self.now < end, !Task.isCancelled else { return false }
            try? await Task.sleep(for: .milliseconds(40))
        }
        return true
    }
    private func send(_ text: String) async -> Bool {
        let id = UUID().uuidString
        guard var line = try? JSONSerialization.data(withJSONObject: ["id": id, "text": text]) else { return false }
        line.append(10)
        let message = line
        return await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            queue.async { [self] in
                guard let current, let link = links[current] else { done.resume(returning: false); return }
                waits[id] = done
                link.wire.send(content: message, completion: .contentProcessed { _ in })
                queue.asyncAfter(deadline: .now() + 2) { [self] in
                    guard let wait = waits.removeValue(forKey: id) else { return }
                    drop(current)
                    wait.resume(returning: false)
                }
            }
        }
    }

    // MARK: On the queue

    private func listen() {
        guard wanted, listener == nil else { return }
        let settings = NWParameters.tcp
        settings.allowLocalEndpointReuse = true
        settings.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: Self.port)
        guard let made = try? NWListener(using: settings) else { again(); return }
        listener = made
        made.stateUpdateHandler = { [weak self, weak made] state in
            guard let self, let made, listener === made else { return }
            if case .failed = state {
                made.cancel()
                listener = nil
                again()
            }
        }
        made.newConnectionHandler = { [weak self] wire in
            guard let self else { wire.cancel(); return }
            accept(wire)
        }
        made.start(queue: queue)
    }
    private func again() {
        queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.listen() }
    }
    private func accept(_ wire: NWConnection) {
        let id = UUID()
        links[id] = Link(wire: wire)
        wire.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.drop(id)
            default: break
            }
        }
        wire.start(queue: queue)
        read(id)
    }
    private func drop(_ id: UUID) {
        links.removeValue(forKey: id)?.wire.cancel()
        if current == id { current = links.first { $0.value.greeted }?.key }
    }
    private func read(_ id: UUID) {
        links[id]?.wire.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, ended, error in
            guard let self, var link = links[id] else { return }
            link.data.append(data ?? Data())
            link.seen = Self.now
            while let end = link.data.firstIndex(of: 10) {
                let line = Data(link.data[link.data.startIndex..<end])
                link.data = Data(link.data[link.data.index(after: end)...])
                guard let body = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
                if let done = body["done"] as? String {
                    waits.removeValue(forKey: done)?.resume(returning: true)
                } else if body["hello"] != nil {
                    link.greeted = true
                    current = id
                    ever = true
                }
            }
            links[id] = link
            if ended || error != nil || link.data.count > 8192 { drop(id) } else { read(id) }
        }
    }
}
