import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI
import VisionKit

/// Bezorgde pakketten, bewaard op dit toestel.
enum ParcelArchive {
    private static let key = "parcelArchive"
    static func load() -> [PastParcel] { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([PastParcel].self, from: $0) } ?? [] }
    static func save(_ list: [PastParcel]) { if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: key) } }
}
enum OwnParcels { static let key = "ownParcels", postcodeKey = "ownPostcode" }

struct ParcelArchiveView: View {
    @State private var all = ParcelArchive.load()
    @State private var search = ""
    var body: some View {
        let list = search.isEmpty ? all : all.filter { Match.hit(search, [$0.title, $0.carrier, $0.id]) }
        List {
            ForEach(list) { p in
                HStack { VStack(alignment: .leading, spacing: 3) { Text(p.title).fontWeight(.semibold).lineLimit(1); Text("Bezorgd \(p.date.dayAndClock.lowercased())").font(.subheadline).foregroundStyle(Theme.muted) }; Spacer(); Text(p.carrier).font(.subheadline).foregroundStyle(Theme.muted) }
                    .contextMenu { Button("Kopieer code", systemImage: "doc.on.doc") { UIPasteboard.general.string = p.id } }
            }
            .onDelete { gone in let ids = gone.map { list[$0].id }; all.removeAll { ids.contains($0.id) }; ParcelArchive.save(all) }
        }
        .overlay { if list.isEmpty { if search.isEmpty { ContentUnavailableView("Nog niets bezorgd", systemImage: "shippingbox", description: Text("Vanaf nu onthoudt de app elk bezorgd pakket.")) } else { ContentUnavailableView.search(text: search) } } }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Zoek op afzender of code")
        .pageTitle("Bezorgde pakketten").navigationBarTitleDisplayMode(.inline)
    }
}

/// Een pakket met een eigen volgcode, getypt of gescand.
struct AddParcelView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(ServerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(OwnParcels.key) private var saved = ""
    @AppStorage(OwnParcels.postcodeKey) private var postcode = ""
    @State private var code = ""
    @State private var name = ""
    @State private var carrier = ""
    @State private var isScanning = false
    @State private var isBusy = false
    private var chosen: String { carrier.isEmpty ? OwnParcel.guess(code) : carrier }
    private var clean: String { OwnParcel.clean(code) }
    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    TextField("Volgcode", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled().font(.body.monospaced())
                    if CodeScanner.isSupported { Button { Task { if await AVCaptureDevice.requestAccess(for: .video) { isScanning = true } else { store.show("Scannen", ScanDenied()) } } } label: { Image(systemName: "barcode.viewfinder").font(.title2) }.buttonStyle(.borderless).accessibilityLabel("Scan de barcode") }
                }
                PasteButton(payloadType: String.self) { all in let t = all.joined(separator: " "); Task { @MainActor in code = LinkFinder.parcel(t); carrier = "" } }.labelStyle(.titleAndIcon).buttonBorderShape(.capsule)
                TextField("Wat zit erin? (mag leeg)", text: $name)
                Picker("Bezorger", selection: Binding(get: { chosen }, set: { carrier = $0 })) { ForEach(OwnParcel.carriers, id: \.self) { Text($0) } }
                if chosen == "PostNL" { TextField("Je postcode", text: $postcode).textContentType(.postalCode).textInputAutocapitalization(.characters) }
            } footer: { Text(chosen == "Dragonfly" ? "Dragonfly volg je met updates in de app." : "De app bewaart de code met een knop naar de volgpagina van de bezorger. Updates in de app zelf zijn er alleen voor Dragonfly en voor pakketten uit je gekoppelde accounts.") }
            Button { Task { await add() } } label: { HStack { Text("Voeg toe").fontWeight(.semibold); Spacer(); if isBusy { ProgressView() } } }.disabled(clean.count < 6 || isBusy)
        }
        .pageTitle("Pakket toevoegen").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } } }
        .fullScreenCover(isPresented: $isScanning) {
            CodeScanner { code = $0; carrier = ""; isScanning = false }.ignoresSafeArea()
                .overlay(alignment: .top) { Text("Richt op de barcode van het pakket of het kaartje").font(.headline).foregroundStyle(.white).padding(14).background(.black.opacity(0.6), in: Capsule()).padding(.top, 70) }
                .overlay(alignment: .bottom) { Button("Annuleer") { isScanning = false }.buttonStyle(PillButton()).padding(.bottom, 40) }
        }
    }
    private func add() async {
        isBusy = true
        defer { isBusy = false }
        var list = OwnParcel.load(saved).filter { $0.code != clean }
        if chosen == "Dragonfly" {
            do {
                guard let client = services.homeAssistant else { throw ServiceError.unreachable("Home Assistant") }
                try await client.service("dragonfly", "track_parcel", data: ["tracking_code": .string(clean), "contents": .string(name)])
                try? await Task.sleep(for: .seconds(2))
                await status.loadHome(services)
                dismiss()
            } catch { store.show("Pakket volgen", error) }
            return
        }
        list.insert(OwnParcel(code: clean, name: name.trimmingCharacters(in: .whitespaces), carrier: chosen, postcode: chosen == "PostNL" ? postcode : ""), at: 0)
        saved = OwnParcel.save(list)
        dismiss()
    }
}

struct ScanDenied: LocalizedError { var errorDescription: String? { "HomeHub mag de camera niet gebruiken. Zet dat aan bij Instellingen, Apps, HomeHub." } }

/// Leest een barcode of QR-code met de camera.
struct CodeScanner: UIViewControllerRepresentable {
    let found: (String) -> Void
    @MainActor static var isSupported: Bool { DataScannerViewController.isSupported }
    func makeCoordinator() -> Coordinator { Coordinator(found) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode()], qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isGuidanceEnabled: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        // Soms is het scherm er nog net niet, dan start de camera een tel later.
        Task { for _ in 0..<5 where !scanner.isScanning { try? await Task.sleep(for: .milliseconds(400)); try? scanner.startScanning() } }
        return scanner
    }
    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) { if !scanner.isScanning { try? scanner.startScanning() } }
    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) { scanner.stopScanning() }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let found: (String) -> Void
        private var isDone = false
        init(_ found: @escaping (String) -> Void) { self.found = found }
        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) { items.forEach(use) }
        func dataScanner(_ scanner: DataScannerViewController, didTapOn item: RecognizedItem) { use(item) }
        private func use(_ item: RecognizedItem) {
            guard !isDone, case .barcode(let code) = item, var text = code.payloadStringValue else { return }
            // In een QR-code staat vaak een webadres met de volgcode erin.
            if text.hasPrefix("http"), let hit = text.range(of: "(3S[A-Z0-9]{9,}|JVGL[0-9]+|1Z[A-Z0-9]{16}|INTLCM[A-Z0-9]+)", options: .regularExpression) { text = String(text[hit]) }
            guard text.count >= 6, !text.hasPrefix("http") else { return }
            isDone = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            found(text)
        }
    }
}

/// Leest streepjescodes van producten, zoveel als je wilt achter elkaar. De camera blijft aan.
struct SeriesScanner: UIViewControllerRepresentable {
    var isPaused = false
    let found: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(found) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8])], qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isGuidanceEnabled: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        Task { for _ in 0..<5 where !scanner.isScanning { try? await Task.sleep(for: .milliseconds(400)); try? scanner.startScanning() } }
        return scanner
    }
    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) { context.coordinator.found = found; context.coordinator.isPaused = isPaused; if !scanner.isScanning { try? scanner.startScanning() } }
    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) { scanner.stopScanning() }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var found: (String) -> Void
        var isPaused = false
        private var series = ScanSeries()
        init(_ found: @escaping (String) -> Void) { self.found = found }
        private func codes(_ items: [RecognizedItem]) -> [String] {
            items.compactMap { item in
                guard case .barcode(let b) = item, let t = b.payloadStringValue, ScanSeries.isReal(t) else { return nil }
                return t
            }
        }
        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) { for c in codes(items) where !isPaused && series.appeared(c) { found(c) } }
        func dataScanner(_ scanner: DataScannerViewController, didRemove items: [RecognizedItem], allItems: [RecognizedItem]) { codes(items).forEach { series.left($0) } }
        // Zelf aantikken telt altijd. Zo tel je er makkelijk een bij.
        func dataScanner(_ scanner: DataScannerViewController, didTapOn item: RecognizedItem) { codes([item]).forEach(found) }
    }
}

/// De barcode groot in beeld, om bij het afhaalpunt te laten scannen.
struct PickupView: View {
    let parcel: Parcel
    @Environment(\.dismiss) private var dismiss
    @State private var before: CGFloat = 0.5
    var body: some View {
        VStack(spacing: 24) {
            HStack { Spacer(); Button("Gereed") { dismiss() }.font(.headline).foregroundStyle(.blue) }
            Spacer()
            Text(parcel.title).font(.title2.weight(.bold)).multilineTextAlignment(.center)
            if let code = parcel.pickupCode { VStack(spacing: 4) { Text("Afhaalcode"); Text(code).font(.system(size: 54, weight: .bold, design: .monospaced)).minimumScaleFactor(0.5).lineLimit(1) } }
            if let image = Self.barcode(parcel.id) { Image(uiImage: image).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 480, maxHeight: 150) }
            Text(parcel.id).font(.system(.body, design: .monospaced)).textSelection(.enabled)
            if let place = parcel.pickupPoint { Label(place, systemImage: "storefront").multilineTextAlignment(.center) }
            Text("Neem ook een identiteitsbewijs mee. Sommige punten willen de code uit de app van de bezorger zelf.").font(.footnote).foregroundStyle(.gray).multilineTextAlignment(.center)
            Spacer()
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(.black).background(Color.white.ignoresSafeArea()).preferredColorScheme(.light)
        // Een scanner leest de code beter van een helder scherm.
        .onAppear { before = UIScreen.main.brightness; UIScreen.main.brightness = 1 }.onDisappear { UIScreen.main.brightness = before }
    }
    private static func barcode(_ text: String) -> UIImage? {
        guard let data = text.data(using: .ascii) else { return nil }
        let filter = CIFilter.code128BarcodeGenerator()
        filter.message = data; filter.quietSpace = 10; filter.barcodeHeight = 60
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 4, y: 4)), let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}

// MARK: Naam wijzigen en verbergen

struct ParcelName: Identifiable, Equatable { let id: String; var name: String; var isOwn = false }

/// De drie puntjes naast een pakket.
struct ParcelMenu: View {
    let id, title, carrier: String
    var link: URL?
    let rename: (ParcelName) -> Void
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @Environment(\.openURL) private var openURL
    @AppStorage(ParcelNotes.key) private var text = ""
    var body: some View {
        Menu {
            Button("Wijzig naam", systemImage: "pencil") { rename(ParcelName(id: id, name: title)) }
            if let link { Button("Volg op de site", systemImage: "safari") { openURL(link) } }
            Button("Kopieer code", systemImage: "doc.on.doc") { UIPasteboard.general.string = id }
            Button("Niet meer volgen", systemImage: "eye.slash", role: .destructive) { var n = ParcelNotes.read(text); n.hide(id, title, carrier); withAnimation { status.change(n, services) } }
        } label: { Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Theme.muted).frame(width: 36, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel("Meer voor \(title)")
    }
}

extension View {
    func renameParcel(_ target: Binding<ParcelName?>) -> some View { modifier(RenameParcel(target: target)) }
}
private struct RenameParcel: ViewModifier {
    @Binding var target: ParcelName?
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @AppStorage(ParcelNotes.key) private var text = ""
    @AppStorage(OwnParcels.key) private var ownText = ""
    @State private var name = ""
    func body(content: Content) -> some View {
        content
            .onChange(of: target) { _, new in if let new { name = new.name } }
            .alert("Naam van dit pakket", isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }), presenting: target) { t in
                TextField("Bijvoorbeeld: nieuwe lamp", text: $name)
                Button("Bewaar") { save(t) }
                Button("Annuleer", role: .cancel) {}
            } message: { t in Text(t.isOwn ? "Zo zie je meteen wat erin zit." : "Laat het leeg voor de oorspronkelijke naam.") }
    }
    private func save(_ t: ParcelName) {
        if t.isOwn {
            var list = OwnParcel.load(ownText)
            if let i = list.firstIndex(where: { $0.code == t.id }) { list[i].name = name.trimmingCharacters(in: .whitespaces); ownText = OwnParcel.save(list) }
        } else { var n = ParcelNotes.read(text); n.rename(t.id, name); status.change(n, services) }
    }
}

struct HiddenParcelsView: View {
    @Environment(HomeStatus.self) private var status
    @Environment(ServicesStore.self) private var services
    @AppStorage(ParcelNotes.key) private var text = ""
    var body: some View {
        let notes = ParcelNotes.read(text)
        List {
            Section {
                ForEach(notes.hidden) { h in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) { Text(h.title).fontWeight(.semibold).lineLimit(1); Text("\(h.carrier), \(Format.day(h.date).lowercased()) verborgen").font(.subheadline).foregroundStyle(Theme.muted) }
                        Spacer()
                        Button("Zet terug") { var n = notes; n.show(h.id); withAnimation { status.change(n, services) } }.font(.subheadline.weight(.semibold)).buttonStyle(.borderless)
                    }
                }
            } footer: { if !notes.hidden.isEmpty { Text("Verborgen pakketten tellen nergens mee en geven geen melding.") } }
        }
        .overlay { if notes.hidden.isEmpty { ContentUnavailableView("Niets verborgen", systemImage: "eye") } }
        .pageTitle("Verborgen pakketten").navigationBarTitleDisplayMode(.inline)
    }
}
