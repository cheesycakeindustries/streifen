// Streifen – macht aus Fisheye-Fotos (z. B. Zenitar 16 mm) Panoramastreifen im XPan-Format.
// Ein privates Bastelprojekt von Cheesycake Industries. MIT-Lizenz.

import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers
import Photos

// MARK: - Einstellungen

enum Projektion: String, Codable, CaseIterable, Identifiable {
    case zylindrisch, normal, panini, fisheye
    var id: String { rawValue }
    var titel: String {
        switch self {
        case .zylindrisch: return "Zylindrisch"
        case .normal: return "Normal"
        case .panini: return "Panini"
        case .fisheye: return "Fisheye"
        }
    }
    var hilfe: String {
        switch self {
        case .zylindrisch: return "Senkrechte stehen gerade, der Streifen wirkt weit und ruhig – der klassische Panorama-Look."
        case .normal: return "Alle geraden Linien bleiben gerade wie bei einem normalen Weitwinkel. Die Ränder werden stark gezogen."
        case .panini: return "Mittelweg: Senkrechte und Linien durch die Mitte gerade, natürliche Proportionen. Gut für Straßen und Architektur."
        case .fisheye: return "Bleibt ein Fisheye, wird nur auf das Format zugeschnitten."
        }
    }
}

/// Abbildung des Objektivs: Zenitar & die meisten Fisheyes sind flächentreu (equisolid)
enum Modell: String, Codable, CaseIterable, Identifiable {
    case flaechentreu, winkeltreu
    var id: String { rawValue }
    var titel: String { self == .flaechentreu ? "Flächentreu (Zenitar)" : "Winkeltreu" }
}

struct Einstellungen: Codable, Equatable {
    var projektion: Projektion = .zylindrisch
    /// 0 = Fisheye bleibt, 1 = ganz entzerrt
    var staerke: Double = 1
    /// waagerechter Bildwinkel des Streifens in Grad
    var bildwinkel: Double = 120
    /// Breite : Höhe
    var format: Double = 65.0 / 24.0
    /// Ausschnitt verschieben, Anteil der Streifenhöhe (+ = tiefer)
    var verschieben: Double = 0
    /// Kamera war nach oben/unten geneigt, Grad (+ = ausgleichen, wenn die Kamera nach unten zeigte)
    var neigung: Double = 0
    /// Horizont drehen, Grad
    var drehen: Double = 0
    var brennweite: Double = 16
    var modell: Modell = .flaechentreu
    /// Breite des Sensors in mm (Kleinbild 36)
    var sensorbreite: Double = 36
    var qualitaet: Double = 0.92
}

struct Preset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var e: Einstellungen
}

struct Format: Identifiable {
    let name: String
    let wert: Double
    var id: Double { wert }
}

let formate: [Format] = [
    Format(name: "65:24 (XPan)", wert: 65.0 / 24.0), Format(name: "3:1", wert: 3), Format(name: "2:1", wert: 2),
    Format(name: "16:9", wert: 16.0 / 9.0), Format(name: "3:2", wert: 1.5)
]

// MARK: - Umrechnung (identisch mit tests/proto.py)

func rMM(_ theta: Double, _ e: Einstellungen) -> Double {
    e.modell == .flaechentreu ? 2 * e.brennweite * sin(theta / 2) : e.brennweite * theta
}

func thetaAusR(_ r: Double, _ e: Einstellungen) -> Double {
    e.modell == .flaechentreu ? 2 * asin(min(max(r / (2 * e.brennweite), -1), 1)) : r / e.brennweite
}

/// größter waagerechter Bildwinkel, den das Foto hergibt (Grad)
func maxBildwinkel(_ e: Einstellungen) -> Double {
    2 * thetaAusR(e.sensorbreite / 2, e) * 180 / .pi
}

/// Ausgabegröße. Maßstab in der Bildmitte = 1 Quellpixel pro Ausgabepixel.
func ausgabeGroesse(w: Int, h: Int, e: Einstellungen) -> (Int, Int) {
    let p = e.sensorbreite / Double(max(w, h))
    let hf = e.bildwinkel * .pi / 180
    let fp = e.brennweite / p
    var wo: Double
    switch e.projektion {
    case .zylindrisch: wo = fp * hf
    case .normal: wo = 2 * fp * tan(hf / 2)
    case .panini: wo = fp * 4 * tan(hf / 4)
    case .fisheye: wo = 2 * rMM(hf / 2, e) / p
    }
    wo = min(wo, 1.6 * Double(max(w, h)))
    let w2 = Int((wo + 0.5).rounded(.down))
    let h2 = Int((Double(w2) / e.format + 0.5).rounded(.down))
    return (max(w2, 1), max(h2, 1))
}

/// Bild als RGBA-Puffer (8 Bit, vormultipliziert)
struct Puffer {
    let w: Int
    let h: Int
    var px: [UInt8]
}

struct Abbildung {
    let e: Einstellungen
    let w: Int, h: Int, wo: Int, ho: Int
    let p: Double, hf: Double
    let cb: Double, sb: Double, ca: Double, sa: Double
    let kFish: Double
    let sc: Double

    init(e: Einstellungen, w: Int, h: Int) {
        self.e = e; self.w = w; self.h = h
        let g = ausgabeGroesse(w: w, h: h, e: e)
        wo = g.0; ho = g.1
        p = e.sensorbreite / Double(max(w, h))
        hf = e.bildwinkel * .pi / 180
        let b = e.neigung * .pi / 180, a = e.drehen * .pi / 180
        cb = cos(b); sb = sin(b); ca = cos(a); sa = sin(a)
        kFish = rMM(hf / 2, e) / p / (Double(wo) / 2)
        switch e.projektion {
        case .zylindrisch: sc = Double(wo) / hf
        case .normal: sc = (Double(wo) / 2) / tan(hf / 2)
        case .panini: sc = (Double(wo) / 2) / (2 * tan(hf / 4))
        case .fisheye: sc = 1
        }
    }

    /// Strahl -> Punkt im Quellbild
    @inline(__always) func quelle(_ x0: Double, _ y0: Double, _ z0: Double) -> (Double, Double) {
        let y1 = y0 * cb - z0 * sb, z1 = y0 * sb + z0 * cb
        let x2 = x0 * ca - y1 * sa, y2 = x0 * sa + y1 * ca
        let n = (x2 * x2 + y2 * y2 + z1 * z1).squareRoot()
        let th = acos(min(max(z1 / n, -1), 1))
        let psi = atan2(y2, x2)
        let r = rMM(th, e) / p
        return (Double(w) / 2 + r * cos(psi), Double(h) / 2 + r * sin(psi))
    }

    /// Ausgabepixel (Mitte) -> Punkt im Quellbild
    @inline(__always) func punkt(_ u: Double, _ v: Double) -> (Double, Double) {
        let du = u - Double(wo) / 2
        let dv = v - Double(ho) / 2 + e.verschieben * Double(ho)
        // Fisheye behalten
        let rr = (du * du + dv * dv).squareRoot() * kFish * p
        let th = thetaAusR(rr, e), ps = atan2(dv, du)
        let (fx, fy) = quelle(sin(th) * cos(ps), sin(th) * sin(ps), cos(th))
        if e.projektion == .fisheye { return (fx, fy) }
        let q: (Double, Double)
        switch e.projektion {
        case .zylindrisch:
            let lon = du / sc
            q = quelle(sin(lon), dv / sc, cos(lon))
        case .normal:
            q = quelle(du / sc, dv / sc, 1)
        default: // Panini
            let lon = 2 * atan((du / sc) / 2)
            let s = 2 / (1 + cos(lon))
            q = quelle(sin(lon), (dv / sc) / s, cos(lon))
        }
        let t = e.staerke
        return (fx + (q.0 - fx) * t, fy + (q.1 - fy) * t)
    }
}

func entzerren(_ q: Puffer, _ e: Einstellungen) -> Puffer {
    let a = Abbildung(e: e, w: q.w, h: q.h)
    var out = [UInt8](repeating: 0, count: a.wo * a.ho * 4)
    let W = q.w, H = q.h
    q.px.withUnsafeBufferPointer { src in
        out.withUnsafeMutableBufferPointer { dst in
            let d = dst.baseAddress!
            DispatchQueue.concurrentPerform(iterations: a.ho) { row in
                let v = Double(row) + 0.5
                for col in 0..<a.wo {
                    let (sx, sy) = a.punkt(Double(col) + 0.5, v)
                    let fx = sx - 0.5, fy = sy - 0.5
                    let x0 = Int(fx.rounded(.down)), y0 = Int(fy.rounded(.down))
                    let o = (row * a.wo + col) * 4
                    guard x0 >= 0, y0 >= 0, x0 + 1 < W, y0 + 1 < H else {
                        d[o] = 0; d[o + 1] = 0; d[o + 2] = 0; d[o + 3] = 255
                        continue
                    }
                    let ax = fx - Double(x0), ay = fy - Double(y0)
                    let i00 = (y0 * W + x0) * 4, i10 = i00 + 4, i01 = i00 + W * 4, i11 = i01 + 4
                    for c in 0..<4 {
                        let top = Double(src[i00 + c]) * (1 - ax) + Double(src[i10 + c]) * ax
                        let bot = Double(src[i01 + c]) * (1 - ax) + Double(src[i11 + c]) * ax
                        d[o + c] = UInt8(min(max((top * (1 - ay) + bot * ay).rounded(), 0), 255))
                    }
                }
            }
        }
    }
    return Puffer(w: a.wo, h: a.ho, px: out)
}

// MARK: - Laden und Speichern

struct Geladen {
    let puffer: Puffer
    let farbraum: CGColorSpace
    let eigenschaften: [CFString: Any]
}

/// Lädt das Bild aufrecht gedreht; maxPixel begrenzt die lange Seite (Vorschau)
func laden(_ url: URL, maxPixel: Int? = nil) -> Geladen? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
          let w = props[kCGImagePropertyPixelWidth] as? Int,
          let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
    let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixel ?? max(w, h)
    ]
    guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
    var cs = img.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
    if cs.model != .rgb { cs = CGColorSpace(name: CGColorSpace.sRGB)! }
    let W = img.width, H = img.height
    var px = [UInt8](repeating: 0, count: W * H * 4)
    let ok = px.withUnsafeMutableBytes { b -> Bool in
        guard let ctx = CGContext(data: b.baseAddress, width: W, height: H, bitsPerComponent: 8,
                                  bytesPerRow: W * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
        return true
    }
    guard ok else { return nil }
    return Geladen(puffer: Puffer(w: W, h: H, px: px), farbraum: cs, eigenschaften: props)
}

func cgBild(_ b: Puffer, _ cs: CGColorSpace) -> CGImage? {
    let data = Data(b.px) as CFData
    guard let prov = CGDataProvider(data: data) else { return nil }
    return CGImage(width: b.w, height: b.h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: b.w * 4,
                   space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
}

/// Speichert als JPEG; EXIF, GPS usw. werden übernommen, Ausrichtung und Größe angepasst
func speichern(_ b: Puffer, farbraum: CGColorSpace, eigenschaften: [CFString: Any], nach url: URL, qualitaet: Double) -> Bool {
    guard let img = cgBild(b, farbraum),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
    var p = eigenschaften
    p.removeValue(forKey: kCGImagePropertyPixelWidth)
    p.removeValue(forKey: kCGImagePropertyPixelHeight)
    p[kCGImagePropertyOrientation] = 1
    if var t = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
        t[kCGImagePropertyTIFFOrientation] = 1
        t[kCGImagePropertyTIFFSoftware] = "Streifen"
        p[kCGImagePropertyTIFFDictionary] = t
    }
    if var x = p[kCGImagePropertyExifDictionary] as? [CFString: Any] {
        x[kCGImagePropertyExifPixelXDimension] = b.w
        x[kCGImagePropertyExifPixelYDimension] = b.h
        p[kCGImagePropertyExifDictionary] = x
    }
    p.removeValue(forKey: kCGImagePropertyPNGDictionary)
    p[kCGImageDestinationLossyCompressionQuality] = qualitaet
    CGImageDestinationAddImage(dest, img, p as CFDictionary)
    return CGImageDestinationFinalize(dest)
}

enum ExportZiel: String, CaseIterable, Identifiable {
    case nebenOriginal, bilder, eigener
    var id: String { rawValue }
    var titel: String {
        switch self {
        case .nebenOriginal: return "Neben das Original"
        case .bilder: return "Bilder › Streifen"
        case .eigener: return "Eigener Ordner"
        }
    }
}

func standardOrdner() -> URL {
    FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("Streifen")
}

/// Ordner, in denen niemand ein Ergebnis sucht: Fotos-Mediathek, Zwischenablagen beim Ziehen aus Apps usw.
func istVersteckterOrt(_ dir: URL) -> Bool {
    let p = dir.resolvingSymlinksInPath().path + "/"
    let versteckt = [".photoslibrary/", "/var/folders/", "/private/tmp/", "/tmp/", "/Library/Containers/", "/Library/Caches/", "/Library/Group Containers/", "/.Trash/"]
    return versteckt.contains { p.contains($0) } || !FileManager.default.isWritableFile(atPath: dir.path)
}

func exportOrdner(fuer url: URL) -> URL {
    let d = UserDefaults.standard
    var dir: URL
    switch ExportZiel(rawValue: d.string(forKey: "exportZiel") ?? "") ?? .nebenOriginal {
    case .nebenOriginal:
        dir = url.deletingLastPathComponent()
        if istVersteckterOrt(dir) { dir = standardOrdner() }
    case .bilder:
        dir = standardOrdner()
    case .eigener:
        if let pfad = d.string(forKey: "exportOrdner") { dir = URL(fileURLWithPath: pfad) } else { dir = standardOrdner() }
    }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

func anzeigePfad(_ u: URL) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let p = u.path
    return p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p
}

/// "Foto.jpg" -> "Foto Streifen.jpg", bei Bedarf "Foto Streifen 2.jpg" (nie überschreiben)
func zielDatei(fuer url: URL) -> URL {
    let dir = exportOrdner(fuer: url)
    let base = url.deletingPathExtension().lastPathComponent + " Streifen"
    var u = dir.appendingPathComponent(base + ".jpg")
    var n = 2
    while FileManager.default.fileExists(atPath: u.path) {
        u = dir.appendingPathComponent("\(base) \(n).jpg"); n += 1
    }
    return u
}

func exportieren(_ url: URL, _ e: Einstellungen) -> (String, URL?) {
    guard let g = laden(url) else { return ("⚠️  \(url.lastPathComponent): konnte nicht gelesen werden", nil) }
    let out = entzerren(g.puffer, e)
    let ziel = zielDatei(fuer: url)
    if speichern(out, farbraum: g.farbraum, eigenschaften: g.eigenschaften, nach: ziel, qualitaet: e.qualitaet) {
        return ("✅  \(ziel.lastPathComponent) (\(out.w) × \(out.h)) in \(anzeigePfad(ziel.deletingLastPathComponent()))", ziel)
    }
    return ("⚠️  \(url.lastPathComponent): konnte nicht in \(anzeigePfad(ziel.deletingLastPathComponent())) gespeichert werden", nil)
}

/// Fügt die fertige Datei der Fotos-App hinzu (nur Hinzufügen, kein Lesen der Mediathek).
/// EXIF und GPS stehen in der Datei, Fotos übernimmt Aufnahmedatum und Ort daraus.
func zuFotos(_ url: URL) async -> String? {
    let status: PHAuthorizationStatus = await withCheckedContinuation { c in
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { c.resume(returning: $0) }
    }
    guard status == .authorized || status == .limited else {
        return "kein Zugriff auf Fotos – Systemeinstellungen › Datenschutz & Sicherheit › Fotos › Streifen erlauben"
    }
    return await withCheckedContinuation { c in
        PHPhotoLibrary.shared().performChanges({
            PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
        }, completionHandler: { ok, err in
            c.resume(returning: ok ? nil : (err?.localizedDescription ?? "unbekannter Fehler"))
        })
    }
}

struct Zeile: Identifiable {
    let id = UUID()
    let text: String
    var url: URL? = nil
}

// MARK: - Presets

let standardPresets: [Preset] = [
    Preset(name: "Landschaft (zylindrisch)", e: Einstellungen()),
    Preset(name: "Straße (Panini)", e: { var e = Einstellungen(); e.projektion = .panini; e.bildwinkel = 110; return e }()),
    Preset(name: "Fisheye-Charakter", e: { var e = Einstellungen(); e.staerke = 0.6; e.bildwinkel = 130; return e }())
]

func ladePresets() -> [Preset] {
    if let d = UserDefaults.standard.data(forKey: "presets"),
       let p = try? JSONDecoder().decode([Preset].self, from: d) { return p }
    return standardPresets
}

func sichernPresets(_ p: [Preset]) {
    if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: "presets") }
}

// MARK: - Modell

@MainActor
final class AppZustand: ObservableObject {
    @Published var dateien: [URL] = []
    @Published var auswahl: URL?
    @Published var e: Einstellungen = {
        if let d = UserDefaults.standard.data(forKey: "zuletzt"),
           let e = try? JSONDecoder().decode(Einstellungen.self, from: d) { return e }
        return Einstellungen()
    }() {
        didSet {
            if let d = try? JSONEncoder().encode(e) { UserDefaults.standard.set(d, forKey: "zuletzt") }
            vorschauNeu()
        }
    }
    @Published var presets: [Preset] = ladePresets() { didSet { sichernPresets(presets) } }
    @Published var vorschau: NSImage?
    @Published var vorschauInfo = ""
    @Published var protokoll: [Zeile] = []
    @Published var inFotos: Bool = UserDefaults.standard.bool(forKey: "inFotos") {
        didSet { UserDefaults.standard.set(inFotos, forKey: "inFotos") }
    }
    @Published var exportZiel: ExportZiel = ExportZiel(rawValue: UserDefaults.standard.string(forKey: "exportZiel") ?? "") ?? .nebenOriginal {
        didSet { UserDefaults.standard.set(exportZiel.rawValue, forKey: "exportZiel") }
    }
    @Published var exportOrdnerPfad: String? = UserDefaults.standard.string(forKey: "exportOrdner") {
        didSet { UserDefaults.standard.set(exportOrdnerPfad, forKey: "exportOrdner") }
    }

    func ordnerWaehlen() {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        p.prompt = "Wählen"
        p.message = "In welchen Ordner sollen die Streifen gespeichert werden?"
        if p.runModal() == .OK, let u = p.url { exportOrdnerPfad = u.path; exportZiel = .eigener }
    }

    var zielBeschreibung: String {
        switch exportZiel {
        case .nebenOriginal: return "Gespeichert wird als JPEG neben das Original („… Streifen.jpg“). Kommt das Bild aus der Fotos-App oder einem Zwischenordner, landet es in Bilder › Streifen. Nichts wird überschrieben."
        case .bilder: return "Gespeichert wird als JPEG in Bilder › Streifen. Nichts wird überschrieben."
        case .eigener: return "Gespeichert wird als JPEG in \(exportOrdnerPfad.map { anzeigePfad(URL(fileURLWithPath: $0)) } ?? "Bilder › Streifen"). Nichts wird überschrieben."
        }
    }
    @Published var laeuft = false

    private var quelle: Geladen?
    private var quelleURL: URL?
    private var renderTask: Task<Void, Never>?

    static let shared = AppZustand()

    func hinzufuegen(_ urls: [URL]) {
        let bilder = urls.filter { u in
            (UTType(filenameExtension: u.pathExtension)?.conforms(to: .image) ?? false)
        }
        for u in bilder where !dateien.contains(u) { dateien.append(u) }
        if auswahl == nil, let f = bilder.first { waehlen(f) }
    }

    func oeffnen() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        p.allowedContentTypes = [.image]
        p.prompt = "Öffnen"
        if p.runModal() == .OK { hinzufuegen(p.urls) }
    }

    func entfernen(_ u: URL) {
        dateien.removeAll { $0 == u }
        if auswahl == u { auswahl = nil; quelle = nil; vorschau = nil; if let f = dateien.first { waehlen(f) } }
    }

    func waehlen(_ u: URL) {
        auswahl = u
        quelle = nil
        vorschau = nil
        quelleURL = u
        Task.detached(priority: .userInitiated) {
            let g = laden(u, maxPixel: 1600)
            await MainActor.run {
                guard self.quelleURL == u else { return }
                self.quelle = g
                self.vorschauNeu()
            }
        }
    }

    func vorschauNeu() {
        guard let q = quelle else { return }
        let e = self.e
        renderTask?.cancel()
        renderTask = Task.detached(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: 60_000_000)
            if Task.isCancelled { return }
            let out = entzerren(q.puffer, e)
            if Task.isCancelled { return }
            let img = cgBild(out, q.farbraum)
            await MainActor.run {
                if let img { self.vorschau = NSImage(cgImage: img, size: NSSize(width: out.w, height: out.h)) }
                let scale = Double(max(q.eigenschaften[kCGImagePropertyPixelWidth] as? Int ?? q.puffer.w,
                                       q.eigenschaften[kCGImagePropertyPixelHeight] as? Int ?? q.puffer.h)) / Double(max(q.puffer.w, q.puffer.h))
                let fw = Int(Double(out.w) * scale), fh = Int(Double(out.h) * scale)
                self.vorschauInfo = "Export ca. \(fw) × \(fh) Pixel (\(String(format: "%.1f", Double(fw * fh) / 1_000_000)) MP)"
            }
        }
    }

    func exportiere(_ urls: [URL]) {
        guard !urls.isEmpty, !laeuft else { return }
        laeuft = true
        let e = self.e
        let fotos = inFotos
        protokoll.append(Zeile(text: "— Export \(urls.count) Bild(er) –"))
        Task.detached(priority: .userInitiated) {
            for u in urls {
                let (text, ziel) = exportieren(u, e)
                await MainActor.run { self.protokoll.append(Zeile(text: text, url: ziel)) }
                if fotos, let ziel {
                    let fehler = await zuFotos(ziel)
                    await MainActor.run {
                        self.protokoll.append(Zeile(text: fehler == nil ? "   📷 in die Fotos-App übernommen" : "⚠️  Fotos: \(fehler!)"))
                    }
                }
            }
            await MainActor.run { self.laeuft = false }
        }
    }

    func presetSichern(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        if let i = presets.firstIndex(where: { $0.name == n }) { presets[i].e = e } else { presets.append(Preset(name: n, e: e)) }
    }
}

// MARK: - Oberfläche

struct Regler: View {
    let titel: String
    @Binding var wert: Double
    let bereich: ClosedRange<Double>
    let text: (Double) -> String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(titel)
                Spacer()
                Text(text(wert)).monospacedDigit().foregroundStyle(.secondary).frame(width: 80, alignment: .trailing)
            }
            Slider(value: $wert, in: bereich)
        }
    }
}

struct Inhalt: View {
    @ObservedObject var m = AppZustand.shared
    @State private var presetName = ""
    @State private var zeigeSichern = false

    var body: some View {
        HStack(spacing: 0) {
          HSplitView {
            dateiliste.frame(minWidth: 180, idealWidth: 210, maxWidth: 300)
            VStack(spacing: 8) {
                ZStack {
                    Rectangle().fill(Color(nsColor: .underPageBackgroundColor))
                    if let v = m.vorschau {
                        Image(nsImage: v).resizable().interpolation(.high).aspectRatio(contentMode: .fit).padding(12)
                    } else {
                        Text(m.dateien.isEmpty ? "Fisheye-Fotos hierher ziehen\noder „Bilder öffnen …“" : "Vorschau wird berechnet …")
                            .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
                .dropDestination(for: URL.self) { urls, _ in m.hinzufuegen(urls); return true }
                HStack {
                    Text(m.vorschauInfo).font(.caption).foregroundStyle(.secondary).lineLimit(1).monospacedDigit()
                    Spacer()
                    Button("Dieses Bild exportieren") { if let a = m.auswahl { m.exportiere([a]) } }
                        .disabled(m.auswahl == nil || m.laeuft)
                    Button("Alle exportieren (\(m.dateien.count))") { m.exportiere(m.dateien) }
                        .disabled(m.dateien.isEmpty || m.laeuft)
                        .keyboardShortcut(.defaultAction)
                }
                Toggle("Auch zur Fotos-App hinzufügen", isOn: $m.inFotos)
                    .toggleStyle(.checkbox).frame(maxWidth: .infinity, alignment: .trailing)
                if !m.protokoll.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(m.protokoll.suffix(200)) { z in
                                HStack(spacing: 8) {
                                    Text(z.text).font(.system(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                                    if let u = z.url {
                                        Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                                            .buttonStyle(.link).font(.caption)
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }.frame(height: 90)
                }
            }
            .padding(10)
            .frame(minWidth: 480)
          }
          Divider()
          // feste Breite: die Reglerspalte darf sich beim Schieben nicht bewegen
          regler.frame(width: 310)
        }
        .frame(minWidth: 1000, minHeight: 600)
        .alert("Preset sichern", isPresented: $zeigeSichern) {
            TextField("Name", text: $presetName)
            Button("Sichern") { m.presetSichern(presetName) }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Unter welchem Namen sollen die aktuellen Einstellungen gespeichert werden?") }
    }

    var dateiliste: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Bilder").font(.headline)
                Spacer()
                Button("Bilder öffnen …") { m.oeffnen() }
            }
            List(selection: Binding(get: { m.auswahl }, set: { if let u = $0 { m.waehlen(u) } })) {
                ForEach(m.dateien, id: \.self) { u in
                    Text(u.lastPathComponent).lineLimit(1).truncationMode(.middle).tag(u)
                        .contextMenu { Button("Aus der Liste entfernen") { m.entfernen(u) } }
                }
            }
            .dropDestination(for: URL.self) { urls, _ in m.hinzufuegen(urls); return true }
            Text(m.zielBeschreibung)
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(10)
    }

    var regler: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Group {
                    Text("Preset").font(.headline)
                    HStack {
                        Menu("Laden") {
                            ForEach(m.presets) { p in Button(p.name) { m.e = p.e } }
                            if !m.presets.isEmpty {
                                Divider()
                                Menu("Löschen") {
                                    ForEach(m.presets) { p in Button(p.name) { m.presets.removeAll { $0.id == p.id } } }
                                }
                            }
                        }
                        Button("Sichern …") { presetName = ""; zeigeSichern = true }
                        Button("Zurücksetzen") { m.e = Einstellungen() }
                    }
                }
                Divider()
                Group {
                    Text("Projektion").font(.headline)
                    Picker("", selection: $m.e.projektion) {
                        ForEach(Projektion.allCases) { Text($0.titel).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden()
                    Text(m.e.projektion.hilfe).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if m.e.projektion != .fisheye {
                        Regler(titel: "Stärke", wert: $m.e.staerke, bereich: 0...1) { "\(Int(($0 * 100).rounded())) %" }
                    }
                    Regler(titel: "Bildwinkel", wert: $m.e.bildwinkel,
                           bereich: 30...max(31, min(maxBildwinkel(m.e), m.e.projektion == .normal ? 150 : 179))) { "\(Int($0.rounded()))°" }
                }
                Divider()
                Group {
                    Text("Format").font(.headline)
                    Picker("", selection: Binding(
                        get: { formate.first(where: { abs($0.wert - m.e.format) < 0.001 })?.wert ?? -1 },
                        set: { m.e.format = $0 < 0 ? m.e.format + 0.01 : $0 })) {
                        ForEach(formate) { Text($0.name).tag($0.wert) }
                        Text("Eigenes").tag(-1.0)
                    }.labelsHidden()
                    if !formate.contains(where: { abs($0.wert - m.e.format) < 0.001 }) {
                        Regler(titel: "Eigenes Format", wert: $m.e.format, bereich: 1.2...4) { String(format: "%.2f : 1", $0) }
                    }
                    Regler(titel: "Ausschnitt höher / tiefer", wert: $m.e.verschieben, bereich: -0.6...0.6) {
                        String(format: "%+.0f %%", $0 * 100)
                    }
                    Regler(titel: "Neigung ausgleichen", wert: $m.e.neigung, bereich: -25...25) { String(format: "%+.1f°", $0) }
                    Text("Minus, wenn die Kamera nach oben zeigte (stürzende Linien), plus, wenn sie nach unten zeigte.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Regler(titel: "Horizont drehen", wert: $m.e.drehen, bereich: -10...10) { String(format: "%+.1f°", $0) }
                }
                Divider()
                DisclosureGroup("Objektiv und Export") {
                    VStack(alignment: .leading, spacing: 10) {
                        Regler(titel: "Brennweite", wert: $m.e.brennweite, bereich: 8...24) { String(format: "%.1f mm", $0) }
                        Picker("Abbildung", selection: $m.e.modell) {
                            ForEach(Modell.allCases) { Text($0.titel).tag($0) }
                        }
                        Picker("Sensor", selection: $m.e.sensorbreite) {
                            Text("Kleinbild (36 mm)").tag(36.0)
                            Text("APS-C (23,5 mm)").tag(23.5)
                        }
                        Regler(titel: "JPEG-Qualität", wert: $m.e.qualitaet, bereich: 0.6...1) { "\(Int(($0 * 100).rounded())) %" }
                        Picker("Speichern", selection: $m.exportZiel) {
                            ForEach(ExportZiel.allCases) { Text($0.titel).tag($0) }
                        }
                        if m.exportZiel == .eigener {
                            HStack {
                                Text(m.exportOrdnerPfad.map { anzeigePfad(URL(fileURLWithPath: $0)) } ?? "Noch kein Ordner gewählt")
                                    .font(.caption).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Button("Ordner wählen …") { m.ordnerWaehlen() }
                            }
                        }
                        Text("Brennweite feinjustieren, bis gerade Linien im Bild wirklich gerade sind.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.top, 6)
                }
            }
            .padding(12)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in AppZustand.shared.hinzufuegen(urls) }
    }
}

// MARK: - Start (mit Befehlszeile für Tests und Stapel)

func einstellungenAus(_ args: ArraySlice<String>) -> Einstellungen {
    var e = Einstellungen()
    for a in args {
        let kv = a.split(separator: "=", maxSplits: 1).map(String.init)
        guard kv.count == 2 else { continue }
        let v = kv[1], d = Double(v) ?? 0
        switch kv[0] {
        case "proj": e.projektion = ["zyl": .zylindrisch, "rect": .normal, "panini": .panini, "fish": .fisheye][v] ?? .zylindrisch
        case "strength": e.staerke = d
        case "hfov": e.bildwinkel = d
        case "aspect": e.format = d
        case "shift": e.verschieben = d
        case "pitch": e.neigung = d
        case "roll": e.drehen = d
        case "f": e.brennweite = d
        case "model": e.modell = v == "equidistant" ? .winkeltreu : .flaechentreu
        case "sensor": e.sensorbreite = d
        default: break
        }
    }
    return e
}

@main
struct StreifenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    init() {
        let a = CommandLine.arguments
        // Streifen --render <ein> <aus> [proj=zyl hfov=120 ...]   (Test, aus = PNG oder JPEG)
        if a.count >= 4, a[1] == "--render" {
            let e = einstellungenAus(a[4...])
            guard let g = laden(URL(fileURLWithPath: a[2])) else { print("kann nicht lesen"); exit(1) }
            let out = entzerren(g.puffer, e)
            let ziel = URL(fileURLWithPath: a[3])
            if ziel.pathExtension.lowercased() == "png" {
                guard let img = cgBild(out, g.farbraum),
                      let d = CGImageDestinationCreateWithURL(ziel as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
                CGImageDestinationAddImage(d, img, nil)
                exit(CGImageDestinationFinalize(d) ? 0 : 1)
            }
            exit(speichern(out, farbraum: g.farbraum, eigenschaften: g.eigenschaften, nach: ziel, qualitaet: 0.92) ? 0 : 1)
        }
        // Streifen --preset "<Name>" <dateien …>   exportiert mit einem gespeicherten Preset
        if a.count >= 4, a[1] == "--preset" {
            guard let p = ladePresets().first(where: { $0.name == a[2] }) else { print("Preset nicht gefunden"); exit(1) }
            for f in a[3...] { print(exportieren(URL(fileURLWithPath: f), p.e).0) }
            exit(0)
        }
    }

    var body: some Scene {
        WindowGroup("Streifen") {
            Inhalt()
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Bilder öffnen …") { AppZustand.shared.oeffnen() }.keyboardShortcut("o")
            }
        }
    }
}
