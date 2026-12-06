// Zoom Auto Admit
// App de barra de menus para macOS que admite sozinho quem está na sala de espera do
// Zoom (botões "Admit all" / "Admit") enquanto estiver LIGADO. Sempre abre DESLIGADO.
//
// Como funciona: usa a API de Acessibilidade do macOS para achar o painel de
// Participantes do Zoom e pressionar os botões da sala de espera. Não mexe no mouse
// nem no teclado, e funciona com o Zoom em segundo plano.

import AppKit
import ApplicationServices
import Carbon.HIToolbox

let zoomBundleID = "us.zoom.xos"

// MARK: - Preferências

enum Prefs {
    private static let d = UserDefaults.standard

    /// Desliga sozinho quando a reunião termina e só liga durante uma reunião (padrão: sim).
    /// De propósito não aparece no menu, para ninguém desativar sem querer. Ajuste avançado:
    ///   defaults write app.zoomautoadmit autoOff -bool false
    static var autoOff: Bool { d.object(forKey: "autoOff") as? Bool ?? true }
    /// Enquanto LIGADO, abre/restaura o painel de Participantes se ele sumir (padrão: sim).
    static var keepPanelOpen: Bool {
        get { d.object(forKey: "keepPanelOpen") as? Bool ?? true }
        set { d.set(newValue, forKey: "keepPanelOpen") }
    }
    /// Intervalo entre varreduras, em segundos, enquanto LIGADO.
    static var interval: Double {
        max(0.3, d.object(forKey: "interval") as? Double ?? 1.0)
    }
}

// MARK: - Log

final class Log {
    static let shared = Log()
    let dir: URL
    let file: URL
    private let queue = DispatchQueue(label: "zoomautoadmit.log")
    private let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    private init() {
        dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/ZoomAutoAdmit")
        file = dir.appendingPathComponent("zoomautoadmit.log")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func write(_ msg: String) {
        let now = Date()
        queue.async {
            let line = "\(self.fmt.string(from: now)) \(msg)\n"
            let fm = FileManager.default
            if let size = (try? fm.attributesOfItem(atPath: self.file.path))?[.size] as? Int,
               size > 2_000_000 {
                let old = self.file.appendingPathExtension("old")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: self.file, to: old)
            }
            guard let data = line.data(using: .utf8) else { return }
            if let h = try? FileHandle(forWritingTo: self.file) {
                h.seekToEndOfFile()
                h.write(data)
                try? h.close()
            } else {
                try? data.write(to: self.file)
            }
        }
    }
}

func log(_ msg: String) { Log.shared.write(msg) }

// MARK: - Textos do Zoom (em todos os idiomas)

func norm(_ s: String?) -> String {
    guard let s = s else { return "" }
    return s.lowercased()
        .components(separatedBy: .whitespacesAndNewlines)
        .filter { !$0.isEmpty }
        .joined(separator: " ")
}

/// Rótulos que o Zoom usa na interface. Há uma lista embutida (Zoom 7.x) e, ao abrir,
/// o app também lê as traduções direto do Zoom instalado, para acompanhar mudanças.
final class ZoomLabels {
    struct Snapshot {
        var all: Set<String> = []          // "Admit all"
        var one: Set<String> = []          // "Admit"
        var menu: Set<String> = []         // menu "Meeting" (só existe durante a reunião)
        var window: Set<String> = []       // título da janela "Zoom Meeting"
        var showPanel: Set<String> = []    // item de menu "Show participants"
        var exitMinimal: Set<String> = []  // item de menu "Exit minimal view"
    }

    private var s = Snapshot()
    private let lock = NSLock()

    init() {
        s.all = Set([
            "Admit all", "Admitir todos", "Admitir todo", "Alle zulassen", "Admettre tout",
            "Izinkan masuk semua", "Ammetti tutto", "全員の入室を許可", "모두 수락",
            "Iedereen toelaten", "Przyznaj wszystkim", "Принять все", "Släpp in alla",
            "Tümünü kabul et", "Chấp nhận tất cả", "允许所有人入会", "准許所有人進入",
            // Descrições de acessibilidade do mesmo botão
            "Press admit all button", "Pressione o botão admitir todos",
            "Pulse el botón admitir todo",
        ].map(norm))
        s.one = Set([
            "Admit", "Admitir", "Eintreten lassen", "Admettre", "Izinkan Masuk", "Ammetti",
            "許可", "수락", "Toelaten", "Przyjmij", "Принять", "Släpp in", "Kabul et",
            "Chấp nhận", "准入",
        ].map(norm))
        s.menu = Set(["Meeting", "Reunião", "Reunión", "Réunion", "Riunione"].map(norm))
        s.window = Set([
            "Zoom Meeting", "Zoom Webinar", "Reunião Zoom", "Reunión de Zoom", "Réunion Zoom",
            "Riunione Zoom",
        ].map(norm))
        s.showPanel = Set(["Show participants", "Mostrar participantes"].map(norm))
        s.exitMinimal = Set(["Exit minimal view", "Sair da visualização mínima",
                             "Salir de vista mínima"].map(norm))
    }

    func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return s
    }

    /// Lê os Localizable.strings do Zoom instalado e soma os rótulos encontrados.
    func loadFromZoom() {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: zoomBundleID)
        else { return }
        let res = appURL.appendingPathComponent("Contents/Resources")
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: res, includingPropertiesForKeys: nil) else { return }
        var add = Snapshot()
        var files = 0
        for lproj in items where lproj.pathExtension == "lproj" {
            autoreleasepool {
                let url = lproj.appendingPathComponent("Localizable.strings")
                guard let dict = NSDictionary(contentsOf: url) as? [String: Any] else { return }
                files += 1
                for (key, value) in dict {
                    guard let v = value as? String, !v.isEmpty, v.count < 60 else { continue }
                    if key.hasPrefix("LN_Waiting_Admit_All") || key.contains("Press_Admit_All") {
                        add.all.insert(norm(v))
                    } else if key == "Admit" {
                        add.one.insert(norm(v))
                    } else if key == "Meeting" {
                        add.menu.insert(norm(v))
                    } else if key == "Zoom Meeting" || key.hasPrefix("LN_Webinar_Title") {
                        add.window.insert(norm(v))
                    } else if key.hasPrefix("LN_Show_Plist") {
                        add.showPanel.insert(norm(v))
                    } else if key == "Exit Minimal View" {
                        add.exitMinimal.insert(norm(v))
                    }
                }
            }
        }
        lock.lock()
        s.all.formUnion(add.all)
        s.one.formUnion(add.one)
        s.menu.formUnion(add.menu)
        s.window.formUnion(add.window)
        s.showPanel.formUnion(add.showPanel)
        s.exitMinimal.formUnion(add.exitMinimal)
        let c = s
        lock.unlock()
        log("Traduções do Zoom lidas de \(files) idiomas: admitAll=\(c.all.count) "
            + "admit=\(c.one.count) menuReunião=\(c.menu.count) mostrarPainel=\(c.showPanel.count) "
            + "sairVisãoMínima=\(c.exitMinimal.count)")
    }
}

// MARK: - Acessibilidade (AX)

extension AXUIElement {
    func attr(_ name: String) -> AnyObject? {
        var value: AnyObject?
        let err = AXUIElementCopyAttributeValue(self, name as CFString, &value)
        return err == .success ? value : nil
    }

    func string(_ name: String) -> String? { attr(name) as? String }

    func element(_ name: String) -> AXUIElement? {
        guard let v = attr(name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    /// Busca vários atributos numa única chamada (bem mais rápido que um por um).
    /// Devolve nil se a chamada inteira falhar (elemento inválido, Zoom ocupado…).
    func multi(_ names: [String]) -> [AnyObject?]? {
        var values: CFArray?
        let err = AXUIElementCopyMultipleAttributeValues(
            self, names as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &values)
        guard err == .success, let arr = values as? [AnyObject], arr.count == names.count else {
            return nil
        }
        return arr.map { v -> AnyObject? in
            if v is NSNull { return nil }
            if CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .axError {
                return nil
            }
            return v
        }
    }

    var actions: [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(self, &names) == .success else { return [] }
        return (names as? [String]) ?? []
    }

    var frame: CGRect? {
        guard let p = attr(kAXPositionAttribute), let s = attr(kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID()
        else { return nil }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &pt)
        AXValueGetValue(s as! AXValue, .cgSize, &sz)
        return CGRect(origin: pt, size: sz)
    }
}

func axChildren(_ value: AnyObject?) -> [AXUIElement] {
    guard let arr = value as? [AnyObject] else { return [] }
    return arr.filter { CFGetTypeID($0) == AXUIElementGetTypeID() }.map { $0 as! AXUIElement }
}

/// Janelas que estão em outro Space (ou em tela cheia) não aparecem na lista normal de
/// janelas da Acessibilidade. Esta função as encontra pelo identificador interno, a mesma
/// técnica usada por apps como o AltTab. Se a função privada não existir, devolve vazio.
private typealias CreateWithRemoteToken = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
private let createWithRemoteToken: CreateWithRemoteToken? = {
    guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementCreateWithRemoteToken")
    else { return nil }
    return unsafeBitCast(sym, to: CreateWithRemoteToken.self)
}()

func bruteForceWindows(pid: pid_t, maxID: UInt64, deadline: Date) -> [AXUIElement] {
    guard let create = createWithRemoteToken else { return [] }
    var out: [AXUIElement] = []
    var token = Data(count: 20)
    withUnsafeBytes(of: pid) { token.replaceSubrange(0..<4, with: $0) }
    withUnsafeBytes(of: Int32(0)) { token.replaceSubrange(4..<8, with: $0) }
    withUnsafeBytes(of: Int32(0x636f_636f)) { token.replaceSubrange(8..<12, with: $0) }
    var id: UInt64 = 0
    while id < maxID {
        if id % 64 == 0, Date() > deadline { break }
        withUnsafeBytes(of: id) { token.replaceSubrange(12..<20, with: $0) }
        if let el = create(token as CFData)?.takeRetainedValue(),
           el.string(kAXRoleAttribute) == (kAXWindowRole as String) {
            out.append(el)
        }
        id += 1
    }
    return out
}

// MARK: - Varredura do Zoom

/// Identificadores internos do painel de Participantes do Zoom (iguais em qualquer idioma).
let cellPrefix = "ZMHCTableItemType_"
let waitingPrefix = "ZMHCTableItemType_WAITINGLIST"
let joinedPrefix = "ZMHCTableItemType_PANELIST"
let mainWindowID = "zm.meeting.window.main"

struct Match {
    let element: AXUIElement
    let label: String
    let isAll: Bool
}

struct ScanResult {
    var zoomRunning = false
    /// true/false quando deu para saber; nil quando o Zoom não respondeu.
    var inMeeting: Bool?
    var panelFound = false
    var foundAll = false
    var waiting = 0
    var clicks = 0
    var clickError = ""
    var warning = ""
    var nodes = 0
    var ms = 0.0
}

final class Scanner {
    let labels = ZoomLabels()

    private let buttonRoles: Set<String> = ["AXButton", "AXLink"]

    private var panel: AXUIElement?            // lista de participantes (em cache)
    private var extraWindowCache: [AXUIElement] = []
    private var lastBruteForce = Date.distantPast
    private var lastHeal = Date.distantPast
    private var healAttempts = 0
    /// Já reconhecemos o painel pelos identificadores nesta versão do Zoom?
    private var idsWorked = false
    private var lastExpand = Date.distantPast
    private var expandAttempts = 0

    func zoomPID() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: zoomBundleID)
            .first(where: { !$0.isTerminated })?.processIdentifier
    }

    func reset() {
        panel = nil
        healAttempts = 0
        lastHeal = .distantPast
        expandAttempts = 0
        lastExpand = .distantPast
    }

    // MARK: Reunião em andamento?

    private func menuBarItems(_ app: AXUIElement) -> [AXUIElement]? {
        guard let mb = app.element(kAXMenuBarAttribute) else { return nil }
        let items = axChildren(mb.attr(kAXChildrenAttribute))
        return items.isEmpty ? nil : items
    }

    /// O Zoom só mostra o menu "Meeting" na barra de menus durante uma reunião.
    private func detectMeeting(app: AXUIElement, l: ZoomLabels.Snapshot) -> Bool? {
        guard let items = menuBarItems(app) else { return nil }
        for item in items where l.menu.contains(norm(item.string(kAXTitleAttribute))) {
            return true
        }
        for w in axChildren(app.attr(kAXWindowsAttribute))
        where l.window.contains(norm(w.string(kAXTitleAttribute))) {
            return true
        }
        return false
    }

    private func pressMenuItem(app: AXUIElement, titled: Set<String>) -> Bool {
        guard let items = menuBarItems(app) else { return false }
        for top in items.dropFirst() {
            for menu in axChildren(top.attr(kAXChildrenAttribute)) {
                for item in axChildren(menu.attr(kAXChildrenAttribute))
                where titled.contains(norm(item.string(kAXTitleAttribute))) {
                    return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                }
            }
        }
        return false
    }

    // MARK: Painel de Participantes

    /// É a lista de participantes? (as células têm identificadores ZMHCTableItemType_…)
    private func isParticipantsList(_ el: AXUIElement, role: String?) -> Bool {
        guard role == "AXOutline" || role == "AXTable" else { return false }
        for row in axChildren(el.attr(kAXChildrenAttribute)).prefix(4) {
            for cell in axChildren(row.attr(kAXChildrenAttribute)).prefix(2) {
                if (cell.string(kAXIdentifierAttribute) ?? "").hasPrefix(cellPrefix) { return true }
            }
        }
        return false
    }

    /// Janelas do Zoom: as normais + as que estão em outro Space / tela cheia.
    private func allWindows(app: AXUIElement, pid: pid_t) -> [AXUIElement] {
        let std = axChildren(app.attr(kAXWindowsAttribute))
        if Date().timeIntervalSince(lastBruteForce) > 4 {
            lastBruteForce = Date()
            extraWindowCache = bruteForceWindows(pid: pid, maxID: 5000,
                                                 deadline: Date().addingTimeInterval(0.25))
        }
        let extra = extraWindowCache.filter { w in !std.contains(where: { CFEqual($0, w) }) }
        for w in std + extra { AXUIElementSetMessagingTimeout(w, 1.5) }
        return std + extra
    }

    /// Procura a lista de participantes nas janelas do Zoom.
    private func findPanel(windows: [AXUIElement], deadline: Date, res: inout ScanResult)
        -> AXUIElement? {
        let names = [kAXRoleAttribute, kAXChildrenAttribute] as [String]
        for w in windows {
            var stack: [(AXUIElement, Int)] = [(w, 0)]
            while let (el, depth) = stack.popLast() {
                if res.nodes >= 5000 || Date() > deadline { return nil }
                res.nodes += 1
                guard let v = el.multi(names) else { continue }
                let role = v[0] as? String
                if isParticipantsList(el, role: role) { return el }
                // Não desce em listas/áreas web: o painel nunca está dentro delas.
                if role == "AXOutline" || role == "AXTable" || role == "AXWebArea"
                    || role == "AXColumn" || depth >= 25 { continue }
                for k in axChildren(v[1]).prefix(60).reversed() { stack.append((k, depth + 1)) }
            }
        }
        return nil
    }

    /// Plano B, caso uma versão futura do Zoom mude os identificadores do painel:
    /// procura botões "Admit all" / "Admit" pelo texto, em qualquer janela do Zoom.
    private func buttonsByLabel(windows: [AXUIElement], deadline: Date, l: ZoomLabels.Snapshot,
                                res: inout ScanResult) -> [Match] {
        var out: [Match] = []
        let names = [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
                     kAXChildrenAttribute] as [String]
        for w in windows {
            var stack: [(AXUIElement, Int)] = [(w, 0)]
            while let (el, depth) = stack.popLast() {
                if res.nodes >= 5000 || Date() > deadline { return out }
                res.nodes += 1
                guard let v = el.multi(names) else { continue }
                let role = v[0] as? String ?? ""
                if role == "AXWebArea" || role == "AXColumn" { continue }
                if buttonRoles.contains(role) {
                    let title = norm(v[1] as? String)
                    let desc = norm(v[2] as? String)
                    let label = title.isEmpty ? desc : title
                    if l.all.contains(title) || l.all.contains(desc) {
                        return [Match(element: el, label: label, isAll: true)]
                    }
                    if l.one.contains(title) || l.one.contains(desc) {
                        out.append(Match(element: el, label: label, isAll: false))
                    }
                    continue
                }
                guard depth < 30 else { continue }
                for k in axChildren(v[3]).prefix(80).reversed() { stack.append((k, depth + 1)) }
            }
        }
        return out
    }

    /// O que a sala de espera mostra no painel neste momento.
    struct Waiting {
        var matches: [Match] = []
        var header: AXUIElement?   // célula "Waiting room (N)"
        var people = 0             // linhas de pessoas visíveis abaixo do cabeçalho
    }

    /// Botões dentro de uma célula (olha até dois níveis, caso o Zoom os agrupe).
    private func buttons(in els: [AXUIElement], depth: Int = 0)
        -> [(el: AXUIElement, title: String, desc: String)] {
        var out: [(el: AXUIElement, title: String, desc: String)] = []
        for e in els {
            guard let v = e.multi([kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
                                   kAXChildrenAttribute]) else { continue }
            let role = v[0] as? String ?? ""
            if buttonRoles.contains(role) {
                out.append((e, norm(v[1] as? String), norm(v[2] as? String)))
            } else if role == "AXGroup", depth < 2 {
                out += buttons(in: axChildren(v[3]), depth: depth + 1)
            }
        }
        return out
    }

    /// Lê só a sala de espera (que fica no topo da lista) e devolve os botões de admitir.
    private func waitingButtons(in list: AXUIElement, l: ZoomLabels.Snapshot,
                                res: inout ScanResult) -> Waiting? {
        guard let lv = list.multi([kAXRoleAttribute, kAXChildrenAttribute]),
              isParticipantsList(list, role: lv[0] as? String) else { return nil }
        var w = Waiting()
        var rows = 0
        for row in axChildren(lv[1]) {
            guard let rv = row.multi([kAXRoleAttribute, kAXChildrenAttribute]),
                  (rv[0] as? String) == "AXRow" else { continue }
            rows += 1
            res.nodes += 1
            for cell in axChildren(rv[1]) {
                guard let cv = cell.multi([kAXIdentifierAttribute, kAXChildrenAttribute])
                else { continue }
                let id = cv[0] as? String ?? ""
                if id.hasPrefix(joinedPrefix) {
                    // Chegou em "Joined": a sala de espera (se houver) já ficou para trás.
                    if w.header != nil || w.people > 0 { return w }
                    continue
                }
                guard id.hasPrefix(waitingPrefix) else { continue }
                if id.hasSuffix("_Group") { w.header = cell } else { w.people += 1 }
                for b in buttons(in: axChildren(cv[1])) {
                    let label = b.title.isEmpty ? b.desc : b.title
                    if l.all.contains(b.title) || l.all.contains(b.desc) {
                        w.matches = [Match(element: b.el, label: label, isAll: true)]
                        return w
                    }
                    if l.one.contains(b.title) || l.one.contains(b.desc) {
                        w.matches.append(Match(element: b.el, label: label, isAll: false))
                    }
                }
            }
            // Sem sala de espera no topo, não há por que ler centenas de participantes.
            if w.header == nil && w.people == 0 && rows >= 40 { break }
            if rows >= 300 { break }
        }
        return w
    }

    // MARK: Varredura

    /// `active` = app LIGADO (procura e clica). Com `active` falso só confere o estado.
    /// `shouldClick` é consultado imediatamente antes de cada clique, para que desligar
    /// o app valha na hora.
    func scan(active: Bool, keepPanelOpen: Bool, shouldClick: () -> Bool) -> ScanResult {
        var res = ScanResult()
        let start = Date()
        defer { res.ms = Date().timeIntervalSince(start) * 1000 }

        guard let pid = zoomPID() else {
            reset()
            res.inMeeting = false
            return res
        }
        res.zoomRunning = true
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.5)
        let l = labels.snapshot()

        res.inMeeting = detectMeeting(app: app, l: l)
        guard res.inMeeting == true else {
            if res.inMeeting == false { reset() }
            return res
        }
        guard active else { return res }

        // 1) Lista de participantes: usa a que está em cache; se sumiu, procura de novo.
        var waiting: Waiting?
        if let cached = panel { waiting = waitingButtons(in: cached, l: l, res: &res) }
        if waiting == nil {
            let deadline = start.addingTimeInterval(0.9)
            let wins = allWindows(app: app, pid: pid)
            panel = findPanel(windows: wins, deadline: deadline, res: &res)
            if let list = panel { waiting = waitingButtons(in: list, l: l, res: &res) }
            if waiting == nil {
                panel = nil
                let byLabel = buttonsByLabel(windows: wins, deadline: deadline, l: l, res: &res)
                if !byLabel.isEmpty { waiting = Waiting(matches: byLabel) }
            }
        }

        // 2) Painel fechado ou minimizado: tenta consertar sozinho.
        guard let w = waiting else {
            if keepPanelOpen { heal(app: app, l: l, res: &res) }
            else { res.warning = "Abra o painel de Participantes do Zoom" }
            return res
        }
        let found = w.matches
        res.panelFound = true
        if let list = panel {
            idsWorked = true
            if let win = list.element(kAXWindowAttribute),
               (win.attr(kAXMinimizedAttribute) as? Bool) == true {
                // Com a janela minimizada o Zoom aceita o clique mas não admite ninguém.
                if keepPanelOpen { restore(window: win, app: app, l: l, res: &res) }
                else { res.warning = "A janela de Participantes está minimizada" }
                return res
            }
        }
        healAttempts = 0

        // Sala de espera recolhida (só o cabeçalho "Waiting room (N)", sem as pessoas e
        // sem "Admit all"): expande, senão não há botão para pressionar.
        if found.isEmpty, let header = w.header, w.people == 0 {
            if expandAttempts >= 2 {
                res.warning = "Sala de espera recolhida — clique em “Waiting room” no painel"
            } else if keepPanelOpen, Date().timeIntervalSince(lastExpand) >= 2 {
                lastExpand = Date()
                expandAttempts += 1
                let err = AXUIElementPerformAction(header, kAXPressAction as CFString)
                log("Sala de espera recolhida — expandi (resultado \(err.rawValue))")
            } else if !keepPanelOpen {
                res.warning = "Sala de espera recolhida — clique em “Waiting room” no painel"
            }
            return res
        }
        if !found.isEmpty || w.header == nil { expandAttempts = 0 }

        // 3) Admite.
        res.foundAll = found.first?.isAll ?? false
        res.waiting = found.count
        for m in found.prefix(40) {
            guard shouldClick() else { break }
            let err = AXUIElementPerformAction(m.element, kAXPressAction as CFString)
            if err == .success {
                res.clicks += 1
            } else {
                res.clickError = "o Zoom recusou o clique (erro \(err.rawValue))"
            }
        }
        if res.clicks > 0 {
            log("ADMITIU: \(res.foundAll ? "botão “\(found[0].label)” (todos)" : "\(res.clicks) pessoa(s), botão “\(found[0].label)”")")
        }
        if !res.clickError.isEmpty { log("FALHA: \(res.clickError)") }
        return res
    }

    /// Painel não encontrado: sai da visão mínima ou abre o painel pelo menu do Zoom.
    private func heal(app: AXUIElement, l: ZoomLabels.Snapshot, res: inout ScanResult) {
        if healAttempts >= 2 || (!idsWorked && healAttempts >= 1) {
            res.warning = "Não achei o painel de Participantes — abra-o no Zoom"
        }
        // Se o painel nunca foi reconhecido nesta versão do Zoom, só tenta abrir uma vez
        // (para não ficar abrindo e fechando um painel que o app não sabe enxergar).
        if !idsWorked && healAttempts >= 1 { return }
        let wait: TimeInterval = healAttempts < 3 ? 3 : 20
        guard Date().timeIntervalSince(lastHeal) >= wait else { return }
        lastHeal = Date()
        healAttempts += 1
        if pressMenuItem(app: app, titled: l.exitMinimal) {
            log("Zoom estava na visão mínima — restaurei a janela da reunião")
        } else if pressMenuItem(app: app, titled: l.showPanel) {
            log("Painel de Participantes fechado — abri pelo menu do Zoom")
        } else {
            log("Painel de Participantes não encontrado e não achei o item de menu para abrir")
        }
    }

    /// Janela de Participantes minimizada: restaura.
    private func restore(window: AXUIElement, app: AXUIElement, l: ZoomLabels.Snapshot,
                         res: inout ScanResult) {
        if healAttempts >= 2 {
            res.warning = "Zoom minimizado — restaure a janela da reunião"
        }
        let wait: TimeInterval = healAttempts < 3 ? 2 : 20
        guard Date().timeIntervalSince(lastHeal) >= wait else { return }
        lastHeal = Date()
        healAttempts += 1
        if pressMenuItem(app: app, titled: l.exitMinimal) {
            log("Zoom estava na visão mínima — restaurei a janela da reunião")
        }
        let err = AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString,
                                               kCFBooleanFalse)
        log("Janela de Participantes minimizada — restaurei (resultado \(err.rawValue))")
    }

    /// Salva a árvore de acessibilidade do Zoom num arquivo, para diagnóstico.
    func dump() -> URL? {
        guard let pid = zoomPID() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 3)
        let std = axChildren(app.attr(kAXWindowsAttribute))
        let brute = bruteForceWindows(pid: pid, maxID: 6000, deadline: Date().addingTimeInterval(2))
        let extra = brute.filter { w in !std.contains(where: { CFEqual($0, w) }) }
        var out = "Zoom Auto Admit — diagnóstico \(Date())\n"
        out += "pid=\(pid) janelas=\(std.count) janelasForaDoSpace=\(extra.count)\n"
        if let items = menuBarItems(app) {
            out += "menus=\(items.map { $0.string(kAXTitleAttribute) ?? "?" })\n"
        }
        var count = 0
        let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute,
                     kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute,
                     kAXIdentifierAttribute, kAXChildrenAttribute] as [String]
        func walk(_ el: AXUIElement, _ depth: Int) {
            guard count < 30000, depth < 70 else { return }
            count += 1
            let v = el.multi(names) ?? Array(repeating: nil, count: names.count)
            func s(_ i: Int) -> String {
                guard let x = v[i] else { return "" }
                return String(String(describing: x).prefix(90)).replacingOccurrences(of: "\n", with: " ")
            }
            var line = String(repeating: "  ", count: depth) + s(0)
            if !s(1).isEmpty { line += "/" + s(1) }
            if !s(2).isEmpty { line += " title=\"\(s(2))\"" }
            if !s(3).isEmpty { line += " desc=\"\(s(3))\"" }
            if let val = v[4], CFGetTypeID(val) != AXUIElementGetTypeID() {
                line += " value=\"\(s(4))\""
            }
            if !s(5).isEmpty { line += " help=\"\(s(5))\"" }
            if !s(6).isEmpty { line += " id=\"\(s(6))\"" }
            let acts = el.actions
            if !acts.isEmpty { line += " actions=\(acts)" }
            if let f = el.frame {
                line += " frame=(\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)))"
            }
            if depth == 0, (el.attr(kAXMinimizedAttribute) as? Bool) == true { line += " MINIMIZADA" }
            out += line + "\n"
            for k in axChildren(v[7]) { walk(k, depth + 1) }
        }
        for w in std {
            out += "\n===== JANELA =====\n"
            walk(w, 0)
        }
        for w in extra {
            out += "\n===== JANELA (fora do Space atual) =====\n"
            walk(w, 0)
        }
        out += "\nelementos=\(count)\n"
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let url = Log.shared.dir.appendingPathComponent("zoom-ax-\(f.string(from: Date())).txt")
        do {
            try out.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}

// MARK: - Aviso na tela (HUD)

final class HUD {
    private static var panel: NSPanel?
    private static var generation = 0

    static func show(_ text: String, color: NSColor) {
        generation += 1
        let gen = generation
        panel?.orderOut(nil)

        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 20, weight: .semibold)
        label.textColor = .white
        label.alignment = .center
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 56, height: 56)

        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let bg = NSView(frame: NSRect(origin: .zero, size: size))
        bg.wantsLayer = true
        bg.layer?.backgroundColor = color.withAlphaComponent(0.94).cgColor
        bg.layer?.cornerRadius = 14
        label.frame = NSRect(x: 0, y: (size.height - label.frame.height) / 2,
                             width: size.width, height: label.frame.height)
        bg.addSubview(label)
        p.contentView = bg

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let v = screen.visibleFrame
            p.setFrameOrigin(NSPoint(x: v.midX - size.width / 2, y: v.maxY - size.height - 60))
        }
        p.alphaValue = 1
        p.orderFrontRegardless()
        panel = p

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard gen == generation else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.35
                p.animator().alphaValue = 0
            }, completionHandler: {
                if gen == generation { p.orderOut(nil) }
            })
        }
    }
}

// MARK: - App

final class Flag {
    private var value = false
    private let lock = NSLock()
    func set(_ v: Bool) { lock.lock(); value = v; lock.unlock() }
    func get() -> Bool { lock.lock(); defer { lock.unlock() }; return value }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static var shared: AppDelegate!

    private var statusItem: NSStatusItem!
    private let scanner = Scanner()
    private let scanQueue = DispatchQueue(label: "zoomautoadmit.scan", qos: .userInitiated)
    private let clickFlag = Flag()
    private var timer: Timer?
    private var hotKeyRef: EventHotKeyRef?
    private var previousApp: NSRunningApplication?

    private var enabled = false
    private var trusted = false
    private var scanning = false
    private var lastScan = Date.distantPast
    private var zoomRunning = false
    private var inMeeting = false
    private var notInMeetingScans = 0
    private var clicks = 0
    private var lastClick: Date?
    private var warning = ""
    private var lastClickError = ""
    private var slowScans = 0

    func applicationDidFinishLaunching(_ note: Notification) {
        AppDelegate.shared = self
        log("===== Zoom Auto Admit iniciado (sempre começa DESLIGADO) =====")

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURL(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        registerHotKey()

        // Lembra qual app estava na frente, para devolver o foco depois de um comando por URL.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            self?.previousApp = app
        }

        trusted = AXIsProcessTrusted()
        if !trusted {
            log("Sem permissão de Acessibilidade — pedindo ao usuário")
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
            _ = AXIsProcessTrustedWithOptions(opts as CFDictionary)
        }
        scanQueue.async { self.scanner.labels.loadFromZoom() }

        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        updateStatusItem()
    }

    // MARK: Liga / desliga

    @objc func toggle() { setEnabled(!enabled, source: "menu") }

    func setEnabled(_ on: Bool, source: String) {
        if on == enabled { return }
        if on {
            trusted = AXIsProcessTrusted()
            guard trusted else {
                log("Tentativa de ligar (\(source)) sem permissão de Acessibilidade")
                HUD.show("Falta a permissão de Acessibilidade", color: .systemOrange)
                requestAccessibility()
                return
            }
            // Confere na hora se há reunião em andamento.
            let status = scanQueue.sync {
                scanner.scan(active: false, keepPanelOpen: false, shouldClick: { false })
            }
            zoomRunning = status.zoomRunning
            inMeeting = status.inMeeting == true
            if Prefs.autoOff && !inMeeting {
                log("Tentativa de ligar (\(source)) fora de reunião — ignorada")
                HUD.show(zoomRunning ? "Entre na reunião do Zoom antes de ligar"
                                     : "O Zoom não está aberto", color: .systemOrange)
                updateStatusItem()
                return
            }
            enabled = true
            clickFlag.set(true)
            clicks = 0
            lastClick = nil
            warning = ""
            lastClickError = ""
            notInMeetingScans = 0
            lastScan = .distantPast
            scanQueue.async { self.scanner.reset() }
            log(">>> LIGADO (\(source))")
            HUD.show("Autoadmissão LIGADA", color: .systemGreen)
        } else {
            enabled = false
            clickFlag.set(false)
            warning = ""
            log("<<< DESLIGADO (\(source)) — \(clicks) admissão(ões) nesta sessão")
            HUD.show(source == "fim da reunião" ? "Reunião encerrada — autoadmissão DESLIGADA"
                                                : "Autoadmissão DESLIGADA", color: .darkGray)
        }
        updateStatusItem()
    }

    // MARK: Laço principal

    private func tick() {
        let nowTrusted = AXIsProcessTrusted()
        if nowTrusted != trusted {
            trusted = nowTrusted
            log("Permissão de Acessibilidade: \(trusted ? "concedida" : "ausente")")
            if !trusted, enabled { setEnabled(false, source: "sem permissão") }
            updateStatusItem()
        }
        guard trusted, !scanning else { return }
        let due = enabled ? Prefs.interval : 2.0
        guard Date().timeIntervalSince(lastScan) >= due else { return }
        scanning = true
        lastScan = Date()
        let active = enabled
        let keep = Prefs.keepPanelOpen
        scanQueue.async {
            let r = self.scanner.scan(active: active, keepPanelOpen: keep,
                                      shouldClick: { self.clickFlag.get() })
            DispatchQueue.main.async {
                self.scanning = false
                self.handle(r, wasActive: active)
            }
        }
    }

    private func handle(_ r: ScanResult, wasActive: Bool) {
        var changed = false
        if r.zoomRunning != zoomRunning {
            zoomRunning = r.zoomRunning
            changed = true
        }
        if let m = r.inMeeting {
            notInMeetingScans = m ? 0 : notInMeetingScans + 1
            if m != inMeeting {
                inMeeting = m
                changed = true
            }
        }
        if changed { log("Zoom: aberto=\(zoomRunning) emReunião=\(inMeeting)") }

        if enabled, wasActive {
            if r.clicks > 0 {
                clicks += r.clicks
                lastClick = Date()
                changed = true
            }
            if r.clickError != lastClickError {
                lastClickError = r.clickError
                changed = true
            }
            if r.warning != warning {
                warning = r.warning
                changed = true
                if warning.isEmpty {
                    log("Aviso resolvido")
                } else {
                    log("AVISO: \(warning)")
                    HUD.show("⚠︎ \(warning)", color: .systemOrange)
                }
            }
            if r.ms > 700 {
                slowScans += 1
                if slowScans % 10 == 1 {
                    log("Varredura lenta: \(Int(r.ms)) ms, \(r.nodes) elementos")
                }
            }
        }

        if enabled, Prefs.autoOff {
            // Duas leituras seguidas "sem reunião" (≈2 s) desligam. Leituras sem resposta
            // do Zoom (ocupado) não contam: nesse estado o app também não clica em nada.
            if notInMeetingScans >= 2 { setEnabled(false, source: "fim da reunião") }
        }
        if changed { updateStatusItem() }
    }

    // MARK: Barra de menus

    private func updateStatusItem() {
        guard let b = statusItem.button else { return }
        let warn = enabled && !warning.isEmpty
        let color: NSColor = warn ? .systemOrange : .systemGreen
        let name = enabled ? "door.left.hand.open" : "door.left.hand.closed"
        var img = NSImage(systemSymbolName: name, accessibilityDescription: "Zoom Auto Admit")
        if enabled {
            img = img?.withSymbolConfiguration(.init(paletteColors: [color]))
            img?.isTemplate = false
        } else {
            img?.isTemplate = true
        }
        b.image = img
        b.imagePosition = .imageLeading
        let text: String
        var attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: enabled ? .bold : .regular)
        ]
        if !trusted {
            text = " ⚠︎"
        } else if enabled {
            text = warn ? " ON ⚠︎" : (clicks > 0 ? " ON·\(clicks)" : " ON")
            attrs[.foregroundColor] = color
        } else {
            text = " OFF"
        }
        b.attributedTitle = NSAttributedString(string: text, attributes: attrs)
        b.toolTip = enabled ? "Autoadmissão LIGADA — admitindo quem chega na sala de espera"
                            : "Autoadmissão desligada"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func info(_ title: String) {
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            i.isEnabled = false
            menu.addItem(i)
        }
        func action(_ title: String, _ sel: Selector, checked: Bool = false) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = self
            i.state = checked ? .on : .off
            menu.addItem(i)
            return i
        }

        info(enabled ? "🟢 Autoadmissão LIGADA" : "⚪️ Autoadmissão DESLIGADA")
        let t = action(enabled ? "Desligar autoadmissão" : "Ligar autoadmissão", #selector(toggle))
        t.keyEquivalent = "a"
        t.keyEquivalentModifierMask = [.control, .option, .command]
        menu.addItem(.separator())

        if !trusted {
            _ = action("⚠︎ Conceder permissão de Acessibilidade…", #selector(requestAccessibility))
        } else if !zoomRunning {
            info("Zoom: fechado")
        } else {
            info(inMeeting ? "Zoom: em reunião" : "Zoom: fora de reunião")
        }
        if enabled {
            let f = DateFormatter()
            f.dateFormat = "HH:mm:ss"
            if let lc = lastClick {
                info("Admissões: \(clicks) (última às \(f.string(from: lc)))")
            } else {
                info("Admissões: 0 — ninguém na sala de espera ainda")
            }
            if !warning.isEmpty { info("⚠︎ \(warning)") }
            if !lastClickError.isEmpty { info("⚠︎ \(lastClickError)") }
        }
        menu.addItem(.separator())

        if !Prefs.autoOff { info("⚠︎ Desligamento automático desativado (ajuste avançado)") }
        _ = action("Manter o painel de Participantes aberto", #selector(toggleKeepPanel),
                   checked: Prefs.keepPanelOpen)
        menu.addItem(.separator())
        _ = action("Salvar diagnóstico do Zoom", #selector(saveDump))
        _ = action("Abrir pasta de logs", #selector(openLogs))
        menu.addItem(.separator())
        _ = action("Sair", #selector(quit))
    }

    @objc func toggleKeepPanel() {
        Prefs.keepPanelOpen.toggle()
        log("Opção keepPanelOpen=\(Prefs.keepPanelOpen)")
    }

    @objc func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(opts as CFDictionary)
        if let url = URL(string:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func saveDump() { runDump(reveal: true) }

    private func runDump(reveal: Bool) {
        guard AXIsProcessTrusted() else { requestAccessibility(); return }
        scanQueue.async {
            let url = self.scanner.dump()
            log("Diagnóstico salvo: \(url?.path ?? "falhou (Zoom fechado?)")")
            guard reveal, let url = url else { return }
            DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
    }

    @objc func openLogs() { NSWorkspace.shared.open(Log.shared.dir) }

    @objc func quit() {
        log("Encerrando")
        NSApp.terminate(nil)
    }

    // MARK: Atalho global ⌃⌥⌘A e URLs (zoomautoadmit://on | off | toggle)

    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ -> OSStatus in
            DispatchQueue.main.async {
                let d = AppDelegate.shared!
                d.setEnabled(!d.enabled, source: "atalho")
            }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x5A41_444D), id: 1)   // 'ZADM'
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_A),
                                         UInt32(controlKey | optionKey | cmdKey),
                                         id, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr { log("Não foi possível registrar o atalho ⌃⌥⌘A (erro \(status))") }
    }

    @objc func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: s) else { return }
        switch (url.host ?? "").lowercased() {
        case "on": setEnabled(true, source: "url")
        case "off": setEnabled(false, source: "url")
        case "toggle": setEnabled(!enabled, source: "url")
        case "dump": runDump(reveal: false)
        default: log("URL desconhecida: \(s)")
        }
        // Abrir uma URL traz este app para a frente; devolve o foco a quem estava antes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            if NSApp.isActive, let prev = self.previousApp, !prev.isTerminated {
                prev.activate(options: [])
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
