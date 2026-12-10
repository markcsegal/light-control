import CoreGraphics
import Foundation
import KeyLightKit

// Key Light Control — Stream Deck plugin (native; speaks the Stream Deck
// WebSocket protocol directly, no SDK or Node runtime). Talks to Elgato Key
// Lights over their local HTTP API; no Elgato Control Center needed.
//
// Launch modes:
//   (by Stream Deck)  -port N -pluginUUID X -registerEvent E -info JSON
//   --render-icons <dir>   write the static manifest PNGs and exit
//   --preview <dir>        write sample live key images (dev aid)

let pluginID = "io.github.markcsegal.keylight-control.streamdeck"

// MARK: static icon export

let argv = CommandLine.arguments
if let i = argv.firstIndex(of: "--render-icons"), i + 1 < argv.count {
    let dir = URL(fileURLWithPath: argv[i + 1])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    func write(_ name: String, _ glyph: Glyph, _ size: Int, bg: CGColor?) {
        try! Icons.png(glyph, size: size, background: bg).write(to: dir.appendingPathComponent(name + ".png"))
        try! Icons.png(glyph, size: size * 2, background: bg).write(to: dir.appendingPathComponent(name + "@2x.png"))
    }
    write("plugin", .keyLight, 256, bg: Icons.keyBackground)
    write("category", .keyLight, 28, bg: nil)
    let actions: [(String, Glyph)] = [
        ("power", .power), ("brightness-up", .brightUp), ("brightness-down", .brightDown),
        ("warmer", .warmer), ("cooler", .cooler),
    ]
    for (name, glyph) in actions {
        write("action-\(name)", glyph, 20, bg: nil)               // action list
        write("key-\(name)", glyph, 72, bg: Icons.keyBackground)  // default key image
    }
    print("icons written to \(dir.path)")
    exit(0)
}

if let i = argv.firstIndex(of: "--preview"), i + 1 < argv.count {
    let dir = URL(fileURLWithPath: argv[i + 1])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let samples: [(String, Glyph, CGColor, CGColor, String)] = [
        ("power-on-warm", .power, Icons.lightOn(kelvin: 3350), Icons.dark, "On 89%"),
        ("power-on-cool", .power, Icons.lightOn(kelvin: 6500), Icons.dark, "On 40%"),
        ("power-off", .power, Icons.keyBackground, Icons.dim, "Off"),
        ("power-missing", .power, Icons.keyBackground, Icons.dim, "No light"),
        ("bright-up", .brightUp, Icons.keyBackground, Icons.white, "89%"),
        ("bright-down", .brightDown, Icons.keyBackground, Icons.white, "89%"),
        ("warmer", .warmer, Icons.keyBackground, Icons.white, "3350K"),
        ("cooler", .cooler, Icons.keyBackground, Icons.white, "3350K"),
        ("warmer-limit", .warmer, Icons.keyBackground, Icons.dim, "2900K"),
        ("bright-up-limit", .brightUp, Icons.keyBackground, Icons.dim, "100%"),
    ]
    for (n, g, bg, fg, l) in samples {
        try! Icons.png(g, size: 144, background: bg, foreground: fg, label: l).write(to: dir.appendingPathComponent("\(n).png"))
    }
    try! Icons.png(.keyLight, size: 256, background: Icons.keyBackground).write(to: dir.appendingPathComponent("plugin.png"))
    exit(0)
}

// MARK: Stream Deck connection

func arg(_ name: String) -> String? {
    guard let i = argv.firstIndex(of: name), i + 1 < argv.count else { return nil }
    return argv[i + 1]
}

guard let port = arg("-port"), let uuid = arg("-pluginUUID"), let registerEvent = arg("-registerEvent") else {
    FileHandle.standardError.write("Run by Stream Deck, or with --render-icons <dir>\n".data(using: .utf8)!)
    exit(2)
}

final class Plugin {
    private let socket: URLSessionWebSocketTask
    private let pluginUUID: String
    private var contexts: [String: String] = [:] // context -> action short name
    private var piContext: (ctx: String, action: String)?

    // Lights
    private let browser = KeyLightBrowser()
    private var manualAddress: String = ""
    private var targets: [LightEndpoint] {
        if let m = LightEndpoint(address: manualAddress) { return [m] }
        return browser.lights
    }

    // State: what the keys show. Taken from the first light; changes are sent to all.
    private var state: LightState?
    private var lastError: String?
    private var lastLocalChange = Date.distantPast
    private var inFlight = false
    private var dirty = false
    private var lastRendered: [String: String] = [:] // ctx -> render key, to skip identical images

    private var repeaters: [String: Timer] = [:]
    private var poller: Timer?

    init(port: String, uuid: String) {
        pluginUUID = uuid
        socket = URLSession.shared.webSocketTask(with: URL(string: "ws://127.0.0.1:\(port)")!)
    }

    func start(registerEvent: String) {
        socket.resume()
        send(["event": registerEvent, "uuid": pluginUUID])
        send(["event": "getGlobalSettings", "context": pluginUUID])
        receive()
        browser.onChange = { [weak self] _ in self?.poll(force: true); self?.updatePI() }
        browser.start()
        poller = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in self?.poll() }
    }

    // MARK: socket

    private func send(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let text = String(data: data, encoding: .utf8) else { return }
        socket.send(.string(text)) { _ in }
    }

    private func receive() {
        socket.receive { [weak self] result in
            switch result {
            case .success(let message):
                var data: Data?
                switch message {
                case .string(let s): data = s.data(using: .utf8)
                case .data(let d): data = d
                @unknown default: break
                }
                if let d = data, let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    DispatchQueue.main.async { self?.handle(obj) }
                }
                self?.receive()
            case .failure:
                exit(0) // Stream Deck went away
            }
        }
    }

    // MARK: events

    private func short(_ action: String) -> String {
        action.hasPrefix(pluginID + ".") ? String(action.dropFirst(pluginID.count + 1)) : action
    }

    private func handle(_ msg: [String: Any]) {
        guard let event = msg["event"] as? String else { return }
        let ctx = msg["context"] as? String ?? ""
        let action = short(msg["action"] as? String ?? "")
        switch event {
        case "willAppear":
            contexts[ctx] = action
            lastRendered[ctx] = nil
            render(ctx, action)
            poll(force: true)
        case "willDisappear":
            contexts[ctx] = nil
            lastRendered[ctx] = nil
            stopRepeat(ctx)
        case "keyDown": keyDown(ctx, action)
        case "keyUp": stopRepeat(ctx)
        case "didReceiveGlobalSettings":
            let settings = (msg["payload"] as? [String: Any])?["settings"] as? [String: Any]
            let address = settings?["address"] as? String ?? ""
            if address != manualAddress {
                manualAddress = address
                state = nil
                poll(force: true)
            }
            updatePI()
        case "propertyInspectorDidAppear":
            piContext = (ctx, msg["action"] as? String ?? "")
            updatePI()
        case "propertyInspectorDidDisappear":
            piContext = nil
        case "sendToPlugin":
            if (msg["payload"] as? [String: Any])?["refresh"] != nil { poll(force: true); updatePI() }
        default: break
        }
    }

    private func keyDown(_ ctx: String, _ action: String) {
        switch action {
        case "power":
            adjust(ctx) { $0.on.toggle() }
        case "brightness-up": repeating(ctx) { $0.brightness += 5 }
        case "brightness-down": repeating(ctx) { $0.brightness -= 5 }
        // temperature is in mireds: higher = warmer. 10 mireds ≈ 85 K at the warm
        // end and ≈ 500 K at the cool end, which looks evenly spaced to the eye.
        case "warmer": repeating(ctx) { $0.temperature += 10 }
        case "cooler": repeating(ctx) { $0.temperature -= 10 }
        default: break
        }
    }

    /// Apply a change to the shown state, redraw at once, and send it to the lights.
    private func adjust(_ ctx: String, _ change: (inout LightState) -> Void) {
        guard var s = state, !targets.isEmpty else {
            alert(ctx)
            poll(force: true)
            return
        }
        change(&s)
        s.clamp()
        guard s != state else { return }
        state = s
        lastLocalChange = Date()
        renderAll()
        push()
    }

    /// Fire once now, then repeat while the key is held.
    private func repeating(_ ctx: String, _ change: @escaping (inout LightState) -> Void) {
        stopRepeat(ctx)
        adjust(ctx, change)
        let start = Timer(timeInterval: 0.35, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.repeaters[ctx] = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                self?.adjust(ctx, change)
            }
        }
        RunLoop.main.add(start, forMode: .common)
        repeaters[ctx] = start
    }

    private func stopRepeat(_ ctx: String) {
        repeaters.removeValue(forKey: ctx)?.invalidate()
    }

    private func alert(_ ctx: String) { send(["event": "showAlert", "context": ctx]) }

    // MARK: talking to the lights

    /// Send the current state to every light. Requests never overlap: while one
    /// is out, further changes coalesce into a single follow-up with the latest state.
    private func push() {
        guard let s = state else { return }
        if inFlight { dirty = true; return }
        inFlight = true
        dirty = false
        let lights = targets
        var pending = lights.count
        var failed: [LightEndpoint] = []
        for light in lights {
            KeyLightClient(light).put(s) { [weak self] result in
                guard let self else { return }
                if case .failure(let e) = result { failed.append(light); self.lastError = "\(e.localizedDescription)" }
                pending -= 1
                guard pending == 0 else { return }
                self.inFlight = false
                if !failed.isEmpty {
                    failed.forEach { self.browser.invalidate($0.name) }
                    for (ctx, _) in self.contexts { self.alert(ctx) }
                }
                if self.dirty { self.push() }
            }
        }
        if lights.isEmpty { inFlight = false }
    }

    private var polling = false

    /// Read the first light's state. Skipped right after a local change so a
    /// slow read can't make the keys jump back.
    private func poll(force: Bool = false) {
        guard !contexts.isEmpty, !polling, !inFlight else { return }
        guard force || Date().timeIntervalSince(lastLocalChange) > 1.5 else { return }
        guard let light = targets.first else {
            if state != nil { state = nil }
            renderAll()
            return
        }
        polling = true
        KeyLightClient(light).get { [weak self] result in
            guard let self else { return }
            self.polling = false
            if self.inFlight || Date().timeIntervalSince(self.lastLocalChange) < 1.5 { return }
            switch result {
            case .success(let s):
                self.state = s
                self.lastError = nil
            case .failure(let e):
                self.state = nil
                self.lastError = e.localizedDescription
                if LightEndpoint(address: self.manualAddress) == nil { self.browser.invalidate(light.name) }
            }
            self.renderAll()
        }
    }

    // MARK: property inspector

    /// Tell an open property inspector what we can see, so the user knows
    /// whether discovery worked.
    private func updatePI() {
        guard let pi = piContext else { return }
        let found = browser.lights.map { ["name": $0.name, "host": "\($0.host):\($0.port)"] }
        var status: String
        if let s = state {
            status = "Connected: \(s.on ? "on" : "off"), \(s.brightness)%, \(s.kelvin)K"
        } else if targets.isEmpty {
            status = "Looking for lights on the network…"
        } else {
            status = "Can't reach the light" + (lastError.map { " (\($0))" } ?? "")
        }
        send(["event": "sendToPropertyInspector", "context": pi.ctx, "action": pi.action,
              "payload": ["lights": found, "address": manualAddress, "status": status]])
    }

    // MARK: key images

    private func renderAll() {
        for (ctx, action) in contexts { render(ctx, action) }
        updatePI()
    }

    /// True when pressing this key can't change anything (already at the end of the range).
    private func atLimit(_ action: String) -> Bool {
        guard let s = state else { return false }
        switch action {
        case "brightness-up": return s.brightness >= LightState.brightnessRange.upperBound
        case "brightness-down": return s.brightness <= LightState.brightnessRange.lowerBound
        case "warmer": return s.temperature >= LightState.temperatureRange.upperBound
        case "cooler": return s.temperature <= LightState.temperatureRange.lowerBound
        default: return false
        }
    }

    private func render(_ ctx: String, _ action: String) {
        let bg = Icons.keyBackground
        let glyph: Glyph
        var background = bg
        var foreground = Icons.white
        var label: String
        switch action {
        case "power":
            glyph = .power
            if let s = state {
                if s.on {
                    background = Icons.lightOn(kelvin: s.kelvin)
                    foreground = Icons.dark
                    label = "On \(s.brightness)%"
                } else {
                    foreground = Icons.dim
                    label = "Off"
                }
            } else {
                foreground = Icons.dim
                label = targets.isEmpty ? "Searching" : "No light"
            }
        case "brightness-up", "brightness-down":
            glyph = action == "brightness-up" ? .brightUp : .brightDown
            label = state.map { "\($0.brightness)%" } ?? "–"
            if state?.on == false || atLimit(action) { foreground = Icons.dim }
        case "warmer", "cooler":
            glyph = action == "warmer" ? .warmer : .cooler
            label = state.map { "\($0.kelvin)K" } ?? "–"
            if state?.on == false || atLimit(action) { foreground = Icons.dim }
        default:
            return
        }
        let key = "\(action)|\(label)|\(background)|\(foreground)"
        guard lastRendered[ctx] != key else { return }
        lastRendered[ctx] = key
        let png = Icons.png(glyph, size: 144, background: background, foreground: foreground, label: label)
        send(["event": "setImage", "context": ctx, "payload": ["image": Icons.dataURL(png), "target": 0]])
        send(["event": "setTitle", "context": ctx, "payload": ["title": "", "target": 0]])
    }
}

let plugin = Plugin(port: port, uuid: uuid)
plugin.start(registerEvent: registerEvent)
RunLoop.main.run()
