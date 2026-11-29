import SwiftUI

enum ChatTafelLogik {
    enum Punkt: Int { case seneca, arbeitet, fragt, fertig, ruht }

    static func kennung(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "ü", with: "ue").replacingOccurrences(of: "ä", with: "ae").replacingOccurrences(of: "ö", with: "oe")
    }

    static func partner(_ name: String) -> ChatPartner {
        ChatPartner(id: kennung(name), kopfName: name, nominativ: name, dativ: name, platzhalter: "Schreib \(name)")
    }

    static func punkt(_ m: SenecaStand.Mitglied, _ s: SenecaStand) -> Punkt {
        if m.zustand == "arbeitet" || m.zustand == "hängt" { return .arbeitet }
        if TeamLogik.offeneFragen(s).contains(where: { $0.von == m.name }) { return .fragt }
        return m.zustand == "ruht" ? .ruht : .fertig
    }

    static func laeuft(_ s: SenecaStand?, bei partner: ChatPartner) -> String? {
        guard let m = s?.team?.first(where: { $0.zustand == "arbeitet" && (partner.id == Hauptagent.id || kennung($0.name) == partner.id) }), let roh = m.satz else { return nil }
        let satz = roh == "angenommen" ? "hat einen neuen Auftrag angenommen" : HeuteTafelLogik.lesbar(roh, titel: m.titel)
        guard let erst = satz.first else { return nil }
        return "\(m.name) \(erst.lowercased())\(satz.dropFirst())" + (m.rest_min.map { " · noch etwa \(Int($0)) Min" } ?? "")
    }
}

struct ChatPunktView: View {
    var punkt: ChatTafelLogik.Punkt

    var body: some View {
        switch punkt {
        case .seneca: SenecaPunkt().scaleEffect(1.2).frame(width: 12, height: 12)
        case .arbeitet: Circle().fill(TafelFarbe.gruen).frame(width: 7, height: 7)
        case .fragt: Circle().fill(TafelFarbe.bernstein).frame(width: 7, height: 7)
        case .fertig: Circle().strokeBorder(TafelFarbe.himmel, lineWidth: 1.5).frame(width: 7, height: 7)
        case .ruht: Circle().fill(Color.white.opacity(0.2)).frame(width: 7, height: 7)
        }
    }
}

struct ChatKopf: View {
    var stand: SenecaStand?
    var aktiv: ChatPartner
    var zurueck: () -> Void
    var zurueckZiel = "Heute"
    var waehle: (ChatPartner) -> Void
    var suchen: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(action: zurueck) {
                    Text(zurueckZiel == "Heute" ? "Heute ↓" : "‹ \(zurueckZiel)").font(Sundartha.grotesk(15)).foregroundStyle(TafelFarbe.zweit).frame(height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Zurück zu \(zurueckZiel)")
                Spacer()
                Button(action: suchen) { Image(systemName: "magnifyingglass").font(.system(size: 17)).foregroundStyle(TafelFarbe.zweit).frame(width: 44, height: 32) }
                    .buttonStyle(.plain).accessibilityLabel("In allen Gesprächen suchen")
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 2) {
                        chip(.seneca, "Seneca", .seneca)
                        if let s = stand {
                            ForEach((s.team ?? []).filter { $0.id != Hauptagent.id }.map { ($0, ChatTafelLogik.punkt($0, s)) }.sorted { $0.1.rawValue < $1.1.rawValue }, id: \.0.name) { m, p in
                                chip(ChatTafelLogik.partner(m.name), m.name, p)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -24)
                .onAppear { proxy.scrollTo(aktiv.id, anchor: .center) }
                .onChange(of: aktiv.id) { _, id in Bewegung.mit(.wechsel) { proxy.scrollTo(id, anchor: .center) } }
            }
        }
    }

    private func chip(_ p: ChatPartner, _ name: String, _ punkt: ChatTafelLogik.Punkt) -> some View {
        let an = p.id == aktiv.id
        return Button { waehle(p) } label: {
            HStack(spacing: 7) {
                ChatPunktView(punkt: punkt)
                Text(name).font(Sundartha.grotesk(14, .medium))
            }
            .foregroundStyle(an ? .white : TafelFarbe.zweit)
            .padding(.horizontal, 14).frame(height: 44)
            .background(Capsule().fill(an ? Color.white.opacity(0.14) : .clear))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(an ? .isSelected : [])
        .id(p.id)
    }
}

struct ChatMeta: View {
    var name: String
    var zeit: Date?
    var ort: String?

    var body: some View {
        Text(([name] + [zeit.map { HeuteTafelLogik.uhr($0.timeIntervalSince1970 * 1000) }, ort].compactMap { $0 }).joined(separator: " · "))
            .font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise)
    }
}

struct ChatAuftragKarte: View {
    var auftrag: SenecaStand.AuftragNeu
    @Environment(\.wege) private var wege

    var body: some View {
        Button { wege.oeffne(.arbeit(.laeuft)) } label: {
            HStack(spacing: 10) {
                Circle().fill(TafelFarbe.gruen).frame(width: 7, height: 7)
                Text((["Auftrag an \(auftrag.wer)"] + [auftrag.dauer_min.map { "etwa \(Int($0)) Min" }].compactMap { $0 }).joined(separator: " · "))
                    .font(Sundartha.grotesk(14)).zeilenHoehe(19, schrift: 14).foregroundStyle(TafelFarbe.text).frame(maxWidth: .infinity, alignment: .leading)
                Text("›").foregroundStyle(TafelFarbe.leise)
            }
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(LinearGradient(colors: [Color.white.opacity(0.1), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct ChatHinweis: View {
    var satz: String
    var farbe: Color

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(farbe).frame(width: 7, height: 7).padding(.top, 6)
            Text(satz).font(Sundartha.grotesk(14)).zeilenHoehe(20, schrift: 14).foregroundStyle(TafelFarbe.leise).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ChatLaeuftZeile: View {
    var satz: String
    var body: some View {
        HStack(spacing: 9) {
            Circle().fill(TafelFarbe.gruen).frame(width: 7, height: 7)
            Text(satz).font(Sundartha.grotesk(13)).zeilenHoehe(18, schrift: 13).foregroundStyle(TafelFarbe.zweit)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ChatQuittung: View {
    var quittung: SenecaStand.Quittung
    @State private var offen = false

    private var kurz: Bool { quittung.ergebnis.count <= 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { if !kurz { withAnimation(.easeOut(duration: 0.25)) { offen.toggle() } } } label: {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(VerlaufLogik.quittungSaetze(quittung.teile), id: \.self) { satz in
                        HStack(spacing: 7) {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .semibold))
                            Text(satz).font(Sundartha.grotesk(13))
                            if !kurz && !quittung.ergebnis.isEmpty { Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)).rotationEffect(.degrees(offen ? 180 : 0)) }
                        }
                    }
                }
                .foregroundStyle(TafelFarbe.leise).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if kurz || offen {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(quittung.ergebnis, id: \.self) { Text($0).font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.zweit) }
                }
                .padding(.leading, 16)
            }
        }
    }
}

struct ChatFragenStapel<Inhalt: View>: View {
    var anzahl: Int
    var eng = false
    @ViewBuilder var inhalt: Inhalt
    @State private var hoehe: CGFloat = 0

    var body: some View {
        if anzahl == 1 {
            VStack(alignment: .leading, spacing: 18) { inhalt }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(anzahl) offene Fragen").font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.leise).padding(.leading, 17)
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) { inhalt }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hoehe = $0 }
                }
                .scrollIndicators(.visible)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(max(hoehe, 1), eng ? 150 : 330))
            }
        }
    }
}

struct ChatFrageZeile: View {
    var f: SenecaStand.Frage
    var stand: SenecaStand
    var rueckfragen: [String]
    @Binding var offen: Bool
    var antworte: (String) -> Void
    var andereZeit: () -> Void
    var rueckfrage: (String) -> Void

    var body: some View {
        let o = TeamLogik.empfohlen(f)
        VStack(alignment: .leading, spacing: 8) {
            Button { Bewegung.mit(.wechsel) { offen.toggle() } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle().fill(TafelFarbe.bernstein).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                    Text(f.text).font(Sundartha.grotesk(17)).zeilenHoehe(23, schrift: 17).foregroundStyle(.white)
                        .lineLimit(offen ? nil : 3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(offen ? "Details zuklappen" : "Details aufklappen")
            if offen {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(f.von ?? "Seneca") fragt" + (f.seit.map { " · seit \(TeamLogik.seit($0, stand))" } ?? "")).foregroundStyle(TafelFarbe.bernstein)
                    if let w = f.kontext?.worum { Text(w) }
                    if let o, let folge = o.folge { zeile("Dann", folge) }
                    if let n = f.kontext?.wenn_nicht { zeile("Sonst", n) }
                    if let o { zeile("Empfehlung", (o.text ?? "") + ".") }
                    if !rueckfragen.isEmpty {
                        Fliess(abstand: 6) {
                            ForEach(rueckfragen, id: \.self) { t in
                                Button { rueckfrage(t) } label: { Text(t).foregroundStyle(TafelFarbe.himmel).padding(.horizontal, 12).frame(height: 36).overlay(Capsule().strokeBorder(TafelFarbe.himmel.opacity(0.45), lineWidth: 1)) }
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .font(Sundartha.grotesk(13)).foregroundStyle(TafelFarbe.zweit).zeilenHoehe(18, schrift: 13).padding(.leading, 17).frame(maxWidth: .infinity, alignment: .leading).transition(.opacity)
            }
            Fliess(abstand: 2) {
                ForEach(Array(TeamLogik.waehlbar(f).enumerated()), id: \.offset) { i, a in
                    if let w = a.wert {
                        Button { antworte(w) } label: { Text(a.text ?? w).foregroundStyle(i == 0 ? TafelFarbe.aufHimmel : TafelFarbe.himmel).padding(.horizontal, 16).frame(height: 40).background(Capsule().fill(i == 0 ? TafelFarbe.himmel : Color.clear)).overlay(Capsule().strokeBorder(TafelFarbe.himmel.opacity(i == 0 ? 0 : 0.45), lineWidth: 1)) }
                    }
                }
                if !TeamLogik.eigenesSpaeter(f) { Button { antworte("spaeter") } label: { Text("Später").padding(.horizontal, 12).frame(height: 40) } }
                Button(action: andereZeit) { Text("Andere Zeit").padding(.horizontal, 12).frame(height: 40) }
            }
            .font(Sundartha.grotesk(14, .medium)).foregroundStyle(TafelFarbe.zweit).lineLimit(1).padding(.leading, 17)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
    }

    private func zeile(_ titel: String, _ text: String) -> some View {
        (Text(titel + ": ").foregroundColor(TafelFarbe.leise) + Text(text)).fixedSize(horizontal: false, vertical: true)
    }
}

#if DEBUG
struct ChatQuittungDemo: View {
    private static let termine = [
        "Training: Lauf locker 25 min · Mo 30. Nov · 7:30",
        "Training: Lauf locker 20 min · Di 1. Dez · 7:30",
        "Training: Lauf locker 25 min · Mi 2. Dez · 7:30",
        "Training: Lauf locker 20 min · Do 3. Dez · 7:30",
        "Training: Lauf locker 25 min · Fr 4. Dez · 7:30",
        "Training: Lauf locker 20 min · Sa 5. Dez · 8:30",
        "Training: Langer Lauf 40 min · So 6. Dez · 9:00",
        "Training: Kraft Beine + Rumpf · Mo 30. Nov · 18:30",
        "Training: Kraft Oberkörper + Rumpf · Mi 2. Dez · 18:30",
        "Training: Kraft Ganzkörper + Fuß · Fr 4. Dez · 18:30",
        "Training: Fuß und Knöchel 10 min · Di 1. Dez · 8:10",
        "Training: Fuß und Knöchel 10 min · Do 3. Dez · 8:10",
        "Training: Fuß und Knöchel 10 min · Sa 5. Dez · 9:10"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text("Alle 13 Termine stehen im Kalender.").font(Sundartha.grotesk(15)).foregroundStyle(TafelFarbe.text)
            ChatQuittung(quittung: .init(sitzung: "t", von: 0, bis: 0, teile: Array(repeating: "Kalender", count: 13), ergebnis: Self.termine, raus: nil, zuruecklegen: nil))
            ChatQuittung(quittung: .init(sitzung: "t", von: 0, bis: 0, teile: ["Kalender", "Nachricht an Nora"], ergebnis: ["Zahnarzt · Di 1. Dez · 9:30"], raus: nil, zuruecklegen: nil))
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Color(red: 0.05, green: 0.1, blue: 0.2))
    }
}
#endif
