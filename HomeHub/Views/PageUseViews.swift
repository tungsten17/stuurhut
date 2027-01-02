import SwiftUI

/// Telt op deze iPhone welke pagina's je opent. Zo kan de app voorstellen wat weg mag. De telling gaat nergens heen.
@MainActor @Observable
final class PageUse {
    static let shared = PageUse()
    static let hiddenKey = "hiddenPages", countKey = "pageCounts", sinceKey = "pageCountsSince"
    enum Page: Hashable, Identifiable {
        case extra(Extra), tab(AppTab)
        var id: String { switch self { case .extra(let e): "x:\(e.rawValue)"; case .tab(let t): "t:\(t.rawValue)" } }
        var title: String { switch self { case .extra(let e): e.title; case .tab(let t): t.title } }
        var icon: String { switch self { case .extra(let e): e.icon; case .tab(let t): t.icon } }
    }
    private(set) var counts = UserDefaults.standard.dictionary(forKey: countKey) as? [String: Int] ?? [:]
    private(set) var hidden = Set(UserDefaults.standard.stringArray(forKey: hiddenKey) ?? [])
    let since: Date
    private init() {
        if let d = UserDefaults.standard.object(forKey: Self.sinceKey) as? Date { since = d } else { since = Date(); UserDefaults.standard.set(since, forKey: Self.sinceKey) }
    }
    /// Start en Beheer blijven altijd staan, anders vind je niets meer terug.
    static let all: [Page] = AppTab.allCases.filter { ![.start, .manage].contains($0) }.map { .tab($0) } + Extra.all.filter { !Extra.server.contains($0) }.map { .extra($0) }
    private func add(_ page: Page) { counts[page.id, default: 0] += 1; UserDefaults.standard.set(counts, forKey: Self.countKey) }
    func count(_ e: Extra) { add(.extra(e)) }
    func count(_ t: AppTab) { add(.tab(t)) }
    func isHidden(_ p: Page) -> Bool { hidden.contains(p.id) }
    func isHidden(_ e: Extra) -> Bool { isHidden(.extra(e)) }
    func isHidden(_ t: AppTab) -> Bool { isHidden(.tab(t)) }
    func set(_ p: Page, hidden on: Bool) { if on { hidden.insert(p.id) } else { hidden.remove(p.id) }; UserDefaults.standard.set(hidden.sorted(), forKey: Self.hiddenKey) }
    func reload() { hidden = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? []) }
    var days: Int { Calendar.current.dateComponents([.day], from: since, to: Date()).day ?? 0 }
    static let patience = 14
    /// Wat je in twee weken nooit opende.
    var advice: [Page] { days < Self.patience ? [] : Self.all.filter { counts[$0.id, default: 0] == 0 && !isHidden($0) } }
}
extension Array where Element == Extra {
    @MainActor var shown: [Extra] { filter { !PageUse.shared.isHidden($0) } }
}
struct HiddenPagesView: View {
    private var use: PageUse { .shared }
    var body: some View {
        List {
            Section {
                if use.advice.isEmpty { Text(use.days < PageUse.patience ? "De app telt \(use.days == 0 ? "sinds vandaag" : "sinds \(use.days) \(use.days == 1 ? "dag" : "dagen")") welke pagina's je opent. Na twee weken staan hier voorstellen." : "Je gebruikt alles wat in beeld staat. Indrukwekkend.").foregroundStyle(Theme.muted) }
                ForEach(use.advice) { p in HStack { RowLabel(p.title, systemImage: p.icon); Spacer(); Button("Verberg") { withAnimation { use.set(p, hidden: true) } }.buttonStyle(.bordered).buttonBorderShape(.capsule) } }
                if use.advice.count > 1 { Button("Verberg ze allemaal") { withAnimation { use.advice.forEach { use.set($0, hidden: true) } } } }
            } header: { Text("Nooit geopend") } footer: { Text("Verborgen pagina's staan niet meer in de menu's. Met de zoekbalk vind je ze altijd terug. De telling blijft op deze iPhone.") }
            Section("Alle pagina's") { ForEach(PageUse.all) { p in Toggle(isOn: Binding(get: { !use.isHidden(p) }, set: { use.set(p, hidden: !$0) })) { RowLabel(p.title, systemImage: p.icon) } } }
        }
        .pageTitle("Pagina's verbergen")
    }
}

/// Andere woorden waarmee je een pagina kunt vinden. Een nieuwe pagina zonder woorden bouwt niet, zodat niets wordt vergeten.
extension Extra {
    var words: String {
        switch self {
        case .rooms: "lampen licht kamer woonkamer slaapkamer dimmen"
        case .allOff: "alles uitzetten lampen"
        case .shopping: "picnic winkelwagen boodschap"
        case .announce: "echo alexa omroep zeggen"
        case .ask: "assistent alexa vraag"
        case .broken: "kapot fout werkt niet"
        case .power: "stroom energie kwh meter verbruik"
        case .door: "voordeur deurbel ring bezoek"
        case .folders: "schijf opslag groot map"
        case .charts: "grafiek cpu geheugen"
        case .speed: "speedtest internet snel wifi"
        case .nightly: "update nacht automatisch"
        case .status: "koppeling verbinding sleutel"
        case .askPapers: "paperless ai vraag"
        case .subtitles: "bazarr ondertiteling"
        case .remote: "tv apple tv bediening"
        case .music: "spotify jbl echo geluid"
        case .moods: "sfeer kleur lampen"
        case .roster: "werk dienst agenda vrij"
        case .travel: "trein ns bus reizen vertrek kantoor"
        case .reminders: "herinner todo"
        case .kitchen: "recepten recept weekmenu mealie koken eten"
        case .offers: "albert heijn bonus korting"
        case .alarms: "112 politie brandweer ambulance"
        case .pick: "film kiezen vanavond"
        case .sets: "collectie reeks"
        case .year: "jaaroverzicht terugblik"
        case .samen: "anne partner pincode wachtwoord site"
        case .chores: "huishouden schoonmaken taken"
        case .counting: "vakantie dagen aftellen"
        case .stock: "voorraad kast koelkast houdbaar streepjescode"
        case .journey: "stappen japan lopen"
        case .report: "verslag vandaag"
        case .week: "weekoverzicht"
        case .modes: "vakantie gasten stand"
        case .goodnight: "slapen nacht"
        case .selfRun: "automatisch aan uit"
        case .habits: "gewoonte voorstel automatisering"
        case .box: "esp zelfbouw"
        case .steam: "games aanbieding korting wens"
        case .paper: "ochtend nieuws krant weer"
        case .chill: "kopen geld sparen wachten"
        case .subscriptions: "abonnement geld per maand"
        case .memory: "kwijt zoeken spullen onthouden"
        case .pets: "kat katten dierenarts polis ohra chip"
        case .wake: "alarm opstaan snooze"
        case .tycoon: "spel stad"
        case .diary: "reis locatie kaart"
        case .fridge: "koelkast foto idee gerecht"
        case .install: "certificaat verloopt ipa"
        case .useUp: "restjes over datum opmaken"
        case .receipts: "bon kassabon uitgaven geld winkel"
        case .stockScan: "koelkast foto video camera scannen voorraad"
        case .barcodes: "barcode barcodes scanner voorraad koelkast keukenkast woonkamerkastjes"
        case .list: "todo taken lijstje samen"
        }
    }
}
extension AppTab {
    var words: String {
        switch self {
        case .start: "begin home"
        case .docker: "containers apps herstart"
        case .media: "films series"
        case .documents: "paperless"
        case .home: "home assistant thuis"
        case .dashboard: "home assistant tablet"
        case .parcels: "pakket"
        case .cameras: "beeld"
        case .shop: "appwinkel"
        case .messages: "meldingen"
        case .manage: "instellingen beheer"
        case .samen: "anne"
        case .games: "spelletjes spelen yahtzee"
        case .food: "eten recepten weekmenu koken mealie"
        case .drone: "vliegen dji neo wind no fly zone weer"
        }
    }
}
