import Foundation
import AppKit

struct FanInfo { let rpm: Double; let min: Double; let max: Double }

/// Lee el ventilador (no necesita permisos) y habla con el componente de administrador para cambiarlo.
@MainActor
final class FanController: ObservableObject {
    @Published var fans: [FanInfo] = []
    @Published var manual = false
    @Published var busy = false
    @Published var outdated = false         // hay un componente instalado, pero de una versión anterior
    @Published var askInstall = false
    @Published var message: String? = nil
    @Published var target: Double = 0       // rpm elegidas en la barra

    private let smc = SMC()
    private var activity: NSObjectProtocol?
    private var ticks = 0
    private var sending = false
    private var wantsManual = false         // evita volver a manual si se pulsa Automático a la vez

    private nonisolated static let label = "app.centralita.ventilador"
    private nonisolated static let socketPath = "/var/run/\(label).sock"
    private nonisolated static let version = 2
    private nonisolated static let queue = DispatchQueue(label: "ventilador", qos: .utility)
    static var installed: Bool { FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/\(label).plist") }

    var range: ClosedRange<Double> {
        guard let f = fans.first else { return 0...1 }
        return f.min...f.max
    }

    init() {
        read()
        target = fans.first.map { min(max($0.rpm, $0.min), $0.max) } ?? 0
    }

    func read() {
        guard let smc else { return }
        let n = smc.readByte(SMC.fourCC("FNum")).map(Int.init) ?? 0
        fans = (0..<min(n, 4)).compactMap { i in
            guard let rpm = smc.readFloat(SMC.fourCC("F\(i)Ac")),
                  let lo = smc.readFloat(SMC.fourCC("F\(i)Mn")),
                  let hi = smc.readFloat(SMC.fourCC("F\(i)Mx")), hi > lo else { return nil }
            return FanInfo(rpm: rpm, min: lo, max: hi)
        }
    }

    /// Cada 2 s desde Monitor. En automático y con el panel cerrado no hace nada.
    func tick(panelOpen: Bool) {
        if panelOpen { read() }
        guard manual else { return }
        ticks += 1
        // Señal de vida: si deja de llegar, el componente devuelve el ventilador a automático.
        if ticks % 3 == 0, !sending { send("keep") }
    }

    // MARK: Acciones

    func chooseManual() {
        guard !busy, !manual else { return }
        message = nil
        if !Self.installed || outdated { askInstall = true; return }
        target = fans.first.map { min(max($0.rpm, $0.min), $0.max) } ?? target
        apply()
    }

    func chooseAuto() {
        askInstall = false
        message = nil
        wantsManual = false
        guard manual || sending else { return }   // también si el paso a manual está a medias
        send("auto")
    }

    func apply() { wantsManual = true; send("set \(Int(target.rounded()))") }

    func install() {
        askInstall = false
        runScript("install \(getuid())") { [weak self] ok in
            guard let self else { return }
            if ok { self.outdated = false; self.chooseManual() } else { self.message = L("No se ha instalado. El ventilador sigue en automático.") }
        }
    }

    func uninstall() {
        runScript("uninstall") { [weak self] ok in
            guard ok else { return }
            self?.setManual(false)
            self?.message = L("Componente quitado. El ventilador queda en automático.")
        }
    }

    /// Al salir de la app: espera la respuesta para no dejar el ventilador en manual.
    func restoreOnQuit() { if manual { _ = Self.request("auto") } }

    /// Al arrancar: si la app anterior se cerró a la fuerza, empieza en automático.
    func resetOnLaunch() { if Self.installed { send("auto") } }

    // MARK: Interno

    private func setManual(_ on: Bool) {
        if manual != on { manual = on }
        if on, activity == nil {
            // Sin esto macOS podría dormir la app y la señal de vida llegaría tarde.
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Ventilador en manual")
        } else if !on, let a = activity {
            ProcessInfo.processInfo.endActivity(a); activity = nil
        }
    }

    private func send(_ command: String) {
        sending = true
        Self.queue.async {
            // Recién instalado, el componente tarda un momento en estar listo.
            var r = Self.request(command)
            for _ in 0..<(command == "keep" ? 0 : 10) where r == nil { usleep(200_000); r = Self.request(command) }
            let reply = r
            DispatchQueue.main.async { self.sending = false; self.handle(command, reply) }
        }
    }

    private func handle(_ command: String, _ reply: [String]?) {
        guard let reply, reply.count == 4 else {
            if command == "keep" { return }     // un fallo suelto; si sigue, el componente vuelve solo a automático
            setManual(false)
            if command != "auto" { message = L("El componente del ventilador no responde. Comprueba que esté permitido en Ajustes > Ítems de inicio.") }
            return
        }
        let isManual = reply[1] == "manual"
        outdated = reply[0] != "\(Self.version)"
        if outdated, command.hasPrefix("set") { send("auto"); setManual(false); askInstall = true; return }
        if command == "keep", !isManual, reply[3] == "timeout" || reply[3] == "ok" {
            if wantsManual { apply() }          // el Mac ha estado en reposo o el componente se reinició
            return
        }
        setManual(isManual)
        guard command != "auto", !isManual else { return }
        switch reply[3] {
        case "heat": message = L("El chip estaba muy caliente: macOS vuelve a controlar el ventilador.")
        case "sensor": message = L("No se pudo leer la temperatura, así que vuelve a automático.")
        default: message = L("macOS no ha aceptado el cambio. El ventilador sigue en automático.")
        }
    }

    private nonisolated static func request(_ command: String) -> [String]? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var tv = timeval(tv_sec: 8, tv_usec: 0)     // el chip tarda en confirmar el cambio
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: socketPath.utf8.prefix($0.count - 1)) }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { return nil }
        let msg = Array((command + "\n").utf8)
        guard Darwin.send(fd, msg, msg.count, 0) == msg.count else { return nil }
        var buf = [UInt8](repeating: 0, count: 96)
        let n = recv(fd, &buf, buf.count, 0)
        guard n > 0 else { return nil }
        return String(decoding: buf[0..<n], as: UTF8.self).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Ejecuta ventilador.sh como administrador. La contraseña la pide y la guarda macOS, no la app.
    private func runScript(_ args: String, done: @escaping @MainActor (Bool) -> Void) {
        guard !busy, let script = Bundle.main.path(forResource: "ventilador", ofType: "sh") else { return }
        busy = true
        let shell = "/bin/sh '" + script.replacingOccurrences(of: "'", with: "'\\''") + "' " + args
        let quoted = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let prompt = L("Centralita de Actividad necesita permiso para el componente del ventilador.").replacingOccurrences(of: "\"", with: "'")
        let source = "do shell script \"\(quoted)\" with prompt \"\(prompt)\" with administrator privileges"
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", source]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            var ok = false
            do { try p.run(); p.waitUntilExit(); ok = p.terminationStatus == 0 } catch {}
            let result = ok
            DispatchQueue.main.async { self.busy = false; done(result) }
        }
    }
}
