import SwiftUI

/// Een gekleurde kop boven een groep in een lijst. Tik erop om de groep dicht te klappen. Dat blijft zo.
struct GroupHeader: View {
    static let key = "closedGroups"
    let id, title, icon: String
    let color: Color
    let count: Int
    @AppStorage(GroupHeader.key) private var closed = ""
    static func isOpen(_ id: String, _ closed: String) -> Bool { !closed.components(separatedBy: "|").contains(id) }
    var body: some View {
        let isOpen = Self.isOpen(id, closed)
        Button {
            var list = closed.components(separatedBy: "|").filter { !$0.isEmpty }
            if isOpen { list.append(id) } else { list.removeAll { $0 == id } }
            withAnimation { closed = list.joined(separator: "|") }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold)).frame(width: 30)
                Text(title).font(.system(size: 21, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Text("\(count)").font(.system(size: 16, weight: .bold)).monospacedDigit().padding(.horizontal, 11).padding(.vertical, 3).background(.black.opacity(0.2), in: Capsule())
                Image(systemName: "chevron.down").font(.system(size: 15, weight: .bold)).rotationEffect(.degrees(isOpen ? 0 : -90))
            }
            .foregroundStyle(.white).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).listRowBackground(color).listRowSeparator(.hidden)
        .accessibilityLabel("\(title), \(count)").accessibilityValue(isOpen ? "Open" : "Dicht").accessibilityAddTraits(.isHeader)
    }
}
extension Place {
    static func icon(_ p: String) -> String {
        switch p {
        case "Koelkast": return "refrigerator"
        case "Keukenkast": return "cabinet"
        case "Woonkamerkastjes": return "sofa"
        default: let t = p.lowercased(); return t.contains("vriez") || t.contains("vries") ? "snowflake" : "archivebox"
        }
    }
    static func color(_ p: String) -> Color {
        switch p {
        case "Koelkast": return Color(uiColor: Theme.hex("2569C9"))
        case "Keukenkast": return Color(uiColor: Theme.hex("B84A00"))
        case "Woonkamerkastjes": return Color(uiColor: Theme.hex("7046C4"))
        default: return Color(uiColor: Theme.hex("177560"))
        }
    }
}
extension Mealie.Course {
    var icon: String {
        switch self {
        case .starter: return "leaf"
        case .main: return "fork.knife"
        case .dessert: return "birthday.cake"
        case .other: return "takeoutbag.and.cup.and.straw"
        }
    }
    var color: Color {
        switch self {
        case .starter: return Color(uiColor: Theme.hex("177560"))
        case .main: return Color(uiColor: Theme.hex("B84A00"))
        case .dessert: return Color(uiColor: Theme.hex("B52F66"))
        case .other: return Color(uiColor: Theme.hex("2569C9"))
        }
    }
}
