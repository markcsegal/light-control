import Foundation
import Network
import dnssd

/// Finds Elgato lights on the local network via Bonjour (`_elg._tcp`) and
/// resolves each to its `.local` hostname. Keeps browsing, so lights that join
/// later show up. Callbacks run on `queue`.
public final class KeyLightBrowser {
    public var onChange: (([LightEndpoint]) -> Void)?
    public private(set) var lights: [LightEndpoint] = []

    private let queue: DispatchQueue
    private var browser: NWBrowser?
    private var seen: [String: NWEndpoint] = [:]       // service name -> endpoint
    private var resolved: [String: LightEndpoint] = [:]
    private var resolving: [String: Resolver] = [:]

    public init(queue: DispatchQueue = .main) {
        self.queue = queue
    }

    public func start() {
        guard browser == nil else { return }
        let b = NWBrowser(for: .bonjour(type: KeyLight.serviceType, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in self?.update(results) }
        b.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                self?.browser?.cancel()
                self?.browser = nil
                self?.queue.asyncAfter(deadline: .now() + 5) { self?.start() }
            }
        }
        b.start(queue: queue)
        browser = b
    }

    /// Forget a light's address (e.g. after a request failed) and look it up again.
    public func invalidate(_ name: String) {
        guard resolved[name] != nil else { return }
        resolved[name] = nil
        if let ep = seen[name] { resolve(name, ep) }
        publish()
    }

    private func update(_ results: Set<NWBrowser.Result>) {
        var current: [String: NWEndpoint] = [:]
        for r in results {
            if case let .service(name, _, _, _) = r.endpoint { current[name] = r.endpoint }
        }
        for name in seen.keys where current[name] == nil {
            resolved[name] = nil
            resolving.removeValue(forKey: name)?.cancel()
        }
        seen = current
        for (name, ep) in current where resolved[name] == nil && resolving[name] == nil {
            resolve(name, ep)
        }
        publish()
    }

    /// Resolve via DNS-SD to the light's `.local` hostname and port. Using the
    /// hostname (not an IP) keeps working if the light's DHCP address changes.
    private func resolve(_ name: String, _ ep: NWEndpoint) {
        guard case let .service(service, type, domain, _) = ep else { return }
        resolving.removeValue(forKey: name)?.cancel()
        let r = Resolver(queue: queue) { [weak self] host, port in
            guard let self else { return }
            self.resolving[name] = nil
            if let host {
                self.resolved[name] = LightEndpoint(name: name, host: host, port: port)
                self.publish()
            } else {
                // Retry later if the light is still advertised.
                self.queue.asyncAfter(deadline: .now() + 5) { [weak self] in
                    guard let self, self.resolved[name] == nil, self.resolving[name] == nil,
                          let ep = self.seen[name] else { return }
                    self.resolve(name, ep)
                }
            }
        }
        resolving[name] = r
        r.start(service: service, type: type, domain: domain.isEmpty ? "local." : domain)
    }

    private func publish() {
        let now = resolved.values.sorted { $0.name < $1.name }
        guard now != lights else { return }
        lights = now
        onChange?(now)
    }
}

/// One-shot DNSServiceResolve on a dispatch queue. Calls `done` once, with the
/// host (no trailing dot) and port, or a nil host after a timeout or error.
private final class Resolver {
    private let queue: DispatchQueue
    private var ref: DNSServiceRef?
    private var done: ((String?, Int) -> Void)?

    init(queue: DispatchQueue, done: @escaping (String?, Int) -> Void) {
        self.queue = queue
        self.done = done
    }

    func start(service: String, type: String, domain: String) {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let err = DNSServiceResolve(&ref, 0, 0, service, type, domain, { _, _, _, code, _, host, port, _, _, ctx in
            guard let ctx else { return }
            let me = Unmanaged<Resolver>.fromOpaque(ctx).takeUnretainedValue()
            if code == kDNSServiceErr_NoError, let host {
                var h = String(cString: host)
                if h.hasSuffix(".") { h.removeLast() }
                me.finish(h, Int(UInt16(bigEndian: port)))
            } else {
                me.finish(nil, 0)
            }
        }, ctx)
        guard err == kDNSServiceErr_NoError, let ref else {
            queue.async { self.finish(nil, 0) }
            return
        }
        DNSServiceSetDispatchQueue(ref, queue)
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in self?.finish(nil, 0) }
    }

    private func finish(_ host: String?, _ port: Int) {
        guard let done else { return }
        cancel()
        done(host, port)
    }

    func cancel() {
        if let ref { DNSServiceRefDeallocate(ref) }
        ref = nil
        done = nil
    }
}
