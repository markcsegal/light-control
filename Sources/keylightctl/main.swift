import Foundation
import KeyLightKit

// keylightctl: control Elgato Key Lights on the local network from the shell.

let usage = """
usage: keylightctl [--host ADDRESS] <command>

  list                  find lights on the network (Bonjour)
  status                show on/off, brightness and colour temperature
  on | off | toggle     switch the light
  brightness N          set brightness, 3–100 (or +N / -N to step)
  kelvin N              set colour temperature, 2900–7000 K (or +N / -N)
  info                  show the light's accessory info

Without --host, commands go to every light found on the network.
"""

var args = Array(CommandLine.arguments.dropFirst())
var manual: LightEndpoint?
if let i = args.firstIndex(of: "--host"), i + 1 < args.count {
    manual = LightEndpoint(address: args[i + 1])
    args.removeSubrange(i...(i + 1))
}
guard let command = args.first else { print(usage); exit(2) }
let value = args.count > 1 ? args[1] : nil

/// Spin the main run loop until `done` is set or the timeout passes.
func wait(timeout: TimeInterval, until done: () -> Bool) {
    let end = Date().addingTimeInterval(timeout)
    while !done() && Date() < end {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
}

func discover(timeout: TimeInterval = 3) -> [LightEndpoint] {
    let browser = KeyLightBrowser()
    browser.start()
    // Return as soon as something resolves, plus a short grace period for more lights.
    var firstSeen: Date?
    wait(timeout: timeout) {
        if firstSeen == nil, !browser.lights.isEmpty { firstSeen = Date() }
        return firstSeen.map { Date().timeIntervalSince($0) > 0.6 } ?? false
    }
    return browser.lights
}

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    exit(1)
}

func call<T>(_ body: (@escaping (Result<T, Error>) -> Void) -> Void) -> Result<T, Error> {
    var result: Result<T, Error>?
    body { result = $0 }
    wait(timeout: 6) { result != nil }
    return result ?? .failure(URLError(.timedOut))
}

func describe(_ s: LightState) -> String {
    "\(s.on ? "on " : "off") \(s.brightness)%  \(s.kelvin)K (\(s.temperature))"
}

if command == "list" {
    let lights = discover()
    if lights.isEmpty { fail("No lights found. Is the light on the same network as this Mac?") }
    for l in lights { print("\(l.name)\t\(l.host):\(l.port)") }
    exit(0)
}

let targets = manual.map { [$0] } ?? discover()
if targets.isEmpty { fail("No lights found. Try --host <ip-address>.") }

func step(_ v: String?, current: Int) -> Int? {
    guard let v else { return nil }
    if v.hasPrefix("+") || v.hasPrefix("-") { return Int(v).map { current + $0 } }
    return Int(v)
}

var exitCode: Int32 = 0
for light in targets {
    let client = KeyLightClient(light)
    let prefix = targets.count > 1 ? "\(light.name): " : ""
    if command == "info" {
        switch call({ client.getJSON("accessory-info", $0) }) {
        case .success(let obj):
            let data = try! JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
            print(prefix + String(data: data, encoding: .utf8)!)
        case .failure(let e): print("\(prefix)error: \(e)"); exitCode = 1
        }
        continue
    }
    guard case .success(var s) = call({ client.get($0) }) else {
        print("\(prefix)error: can't reach \(light.host):\(light.port)"); exitCode = 1; continue
    }
    switch command {
    case "status": print(prefix + describe(s)); continue
    case "on": s.on = true
    case "off": s.on = false
    case "toggle": s.on.toggle()
    case "brightness":
        guard let b = step(value, current: s.brightness) else { fail(usage) }
        s.brightness = b
    case "kelvin":
        guard let k = step(value, current: s.kelvin) else { fail(usage) }
        s.temperature = KeyLight.mired(fromKelvin: k)
    default: fail(usage)
    }
    s.clamp()
    switch call({ client.put(s, $0) }) {
    case .success(let new): print(prefix + describe(new))
    case .failure(let e): print("\(prefix)error: \(e)"); exitCode = 1
    }
}
exit(exitCode)
