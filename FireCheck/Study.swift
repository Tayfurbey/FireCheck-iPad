import AudioToolbox
import SwiftUI
import UniformTypeIdentifiers

struct StudyCard: Codable, Identifiable, Hashable {
    var id = UUID()
    var front: String
    var back: String
    var due = Date()
    /// Gün
    var interval = 0.0
    var ease = 2.5
    var reps = 0

    enum Grade: Int, CaseIterable { case again, hard, good, easy
        var title: String { ["Tekrar", "Zor", "İyi", "Kolay"][rawValue] }
        var color: Color { [.red, .orange, .green, .blue][rawValue] }
    }

    /// SM-2'ye dayalı aralıklı tekrar
    func graded(_ g: Grade, now: Date = Date()) -> StudyCard {
        var c = self
        switch g {
        case .again: c.reps = 0; c.interval = 0; c.ease = max(1.3, ease - 0.2)
        case .hard: c.interval = max(1, interval * 1.2); c.ease = max(1.3, ease - 0.15); c.reps += 1
        case .good: c.interval = reps == 0 ? 1 : reps == 1 ? max(3, interval * ease) : interval * ease; c.reps += 1
        case .easy: c.interval = reps == 0 ? 4 : max(1, interval) * ease * 1.3; c.ease = min(3, ease + 0.15); c.reps += 1
        }
        c.due = now.addingTimeInterval(g == .again ? 60 : c.interval * 86400)
        return c
    }
    func wait(_ g: Grade) -> String {
        let d = graded(g).interval
        return g == .again ? "1 dk" : d < 30 ? "\(Int(d.rounded())) gün" : "\(Int((d / 30).rounded())) ay"
    }
}

struct Deck: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var cards: [StudyCard] = []
    var due: [StudyCard] { cards.filter { $0.due <= Date() }.sorted { $0.due < $1.due } }

    /// Her satır "ön;arka" (sekme, noktalı virgül ya da virgülle ayrılmış; tırnaklı CSV olur)
    static func parse(_ text: String) -> [StudyCard] {
        text.components(separatedBy: .newlines).compactMap { raw in
            let l = raw.trimmingCharacters(in: .whitespaces)
            guard !l.isEmpty, !l.hasPrefix("#"), !l.hasPrefix("```") else { return nil }
            guard let sep = ["\t", ";", ","].first(where: { l.contains($0) }) else { return nil }
            var parts: [String] = [""], quoted = false
            for ch in l {
                if ch == "\"" { quoted.toggle() } else if String(ch) == sep, !quoted, parts.count < 2 { parts.append("") } else { parts[parts.count - 1].append(ch) }
            }
            let p = parts.map { $0.trimmingCharacters(in: .whitespaces) }
            guard p.count == 2, !p[0].isEmpty, !p[1].isEmpty else { return nil }
            return StudyCard(front: p[0], back: p[1])
        }
    }

    static func prompt(_ text: String) -> String {
        """
        Aşağıdaki ders notumdan çalışma kartları hazırla. En önemli kavram, formül ve tanımları seç; 10-25 kart olsun.
        Yanıtın yalnızca kartlardan oluşsun. Her satıra bir kart yaz ve soru ile cevabı noktalı virgülle ayır: soru;cevap
        Soru ve cevabın içinde noktalı virgül kullanma.

        NOT:
        \(text.prefix(30000))
        """
    }
}

/// Kart desteleri: tekrar, test ve ekleme
struct DecksView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var naming = false
    @State private var name = ""
    @State private var remove: Deck?

    var body: some View {
        NavigationStack {
            List {
                ForEach($store.decks) { $d in
                    NavigationLink { DeckView(deck: $d) } label: {
                        HStack {
                            Label(d.name, systemImage: "rectangle.on.rectangle.angled")
                            Spacer()
                            if !d.due.isEmpty { Text("\(d.due.count) tekrar").font(.caption.bold()).padding(6).background(accent.opacity(0.15), in: Capsule()) }
                            Text("\(d.cards.count)").foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions { Button("Sil") { remove = d }.tint(.red) }
                }
            }
            .overlay { if store.decks.isEmpty { Text("Henüz deste yok.\nBir notun ⋯ menüsünden “Kart hazırla”yı dene ya da + ile boş deste aç.").multilineTextAlignment(.center).foregroundStyle(.secondary) } }
            .navigationTitle("Çalışma kartları").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button { name = ""; naming = true } label: { Image(systemName: "plus") }.accessibilityLabel("Yeni deste").accessibilityIdentifier("newDeck") }
            }
            .alert("“\(remove?.name ?? "")” silinsin mi?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } })) {
                Button("Sil", role: .destructive) { [remove] in store.decks.removeAll { $0.id == remove?.id } }
                Button("Vazgeç", role: .cancel) {}
            } message: { Text("\(remove?.cards.count ?? 0) kart ve tekrar geçmişi kalıcı olarak silinir.") }
            .alert("Yeni deste", isPresented: $naming) {
                TextField("Ad", text: $name)
                Button("Oluştur") { if !name.isEmpty { store.decks.append(Deck(name: name)) } }
                Button("Vazgeç", role: .cancel) {}
            }
        }
        .tint(accent)
    }
}

struct DeckView: View {
    @Binding var deck: Deck
    @State private var adding = false
    @State private var study = false
    @State private var quiz = false

    var body: some View {
        List {
            Section {
                Button { study = true } label: { Label(deck.due.isEmpty ? "Bugünlük tekrar yok" : "Tekrar et (\(deck.due.count))", systemImage: "play.fill") }
                    .disabled(deck.due.isEmpty).accessibilityIdentifier("study")
                Button { quiz = true } label: { Label("Çoktan seçmeli test", systemImage: "checklist") }
                    .disabled(Set(deck.cards.map(\.back)).count < 4)
            } footer: { if Set(deck.cards.map(\.back)).count < 4 { Text("Test için en az 4 farklı cevap gerekir.") } }
            Section("Kartlar") {
                ForEach($deck.cards) { $c in
                    VStack(alignment: .leading) {
                        TextField("Ön", text: $c.front, axis: .vertical).font(.headline)
                        TextField("Arka", text: $c.back, axis: .vertical).foregroundStyle(.secondary)
                    }
                }
                .onDelete { deck.cards.remove(atOffsets: $0) }
            }
        }
        .navigationTitle(deck.name)
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Kart ekle").accessibilityIdentifier("addCards") }
        .sheet(isPresented: $adding) { AddCards { deck.cards += $0 } }
        .fullScreenCover(isPresented: $study) { StudyView(deck: $deck) }
        .fullScreenCover(isPresented: $quiz) { QuizView(cards: deck.cards) }
    }
}

struct AddCards: View {
    @Environment(\.dismiss) private var dismiss
    let done: ([StudyCard]) -> Void
    @State private var text = ""
    @State private var picking = false
    private var cards: [StudyCard] { Deck.parse(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text).frame(minHeight: 260).font(.body.monospaced()).accessibilityIdentifier("cardText")
                    Button { text = UIPasteboard.general.string ?? text } label: { Label("Panodan yapıştır", systemImage: "doc.on.clipboard") }
                    Button { picking = true } label: { Label("CSV / TXT dosyası seç", systemImage: "folder") }
                } footer: { Text("Her satıra bir kart: soru;cevap. Anki'den “düz metin” olarak dışa aktarılan dosyalar da olur.") }
            }
            .navigationTitle(cards.isEmpty ? "Kart ekle" : "\(cards.count) kart").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Ekle") { done(cards); dismiss() }.disabled(cards.isEmpty) }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.plainText, .commaSeparatedText, .tabSeparatedText]) { r in
                guard case let .success(u) = r else { return }
                let ok = u.startAccessingSecurityScopedResource()
                defer { if ok { u.stopAccessingSecurityScopedResource() } }
                if let t = try? String(contentsOf: u, encoding: .utf8) { text = t }
            }
        }
    }
}

struct StudyView: View {
    @Binding var deck: Deck
    @Environment(\.dismiss) private var dismiss
    @State private var queue: [UUID] = []
    @State private var shown = false
    @State private var done = 0
    private var card: StudyCard? { deck.cards.first { $0.id == queue.first } }

    var body: some View {
        VStack(spacing: 24) {
            HStack { Button("Kapat") { dismiss() }; Spacer(); Text("\(queue.count) kaldı").foregroundStyle(.secondary) }
            Spacer()
            if let c = card {
                VStack(spacing: 22) {
                    Text(c.front).font(.system(size: 32, weight: .bold))
                    if shown { Divider(); Text(c.back).font(.system(size: 26)) }
                }
                .multilineTextAlignment(.center).padding(40).frame(maxWidth: 720, minHeight: 340)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
                .shadow(color: .black.opacity(0.12), radius: 12)
                .onTapGesture { shown = true }
                if shown {
                    HStack(spacing: 14) {
                        ForEach(StudyCard.Grade.allCases, id: \.self) { g in
                            Button { grade(c, g) } label: { VStack { Text(g.title).bold(); Text(c.wait(g)).font(.caption) }.frame(width: 104, height: 54) }
                                .buttonStyle(.borderedProminent).tint(g.color)
                        }
                    }
                } else { Button("Cevabı göster") { shown = true }.buttonStyle(.borderedProminent).controlSize(.large).accessibilityIdentifier("showAnswer") }
            } else {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 60)).foregroundStyle(.green)
                Text("Bitti! \(done) kart tekrar edildi.").font(.title2.bold())
            }
            Spacer()
        }
        .padding(28).background(Color(.systemGroupedBackground).ignoresSafeArea())
        .onAppear { queue = deck.due.map(\.id) }
    }

    private func grade(_ c: StudyCard, _ g: StudyCard.Grade) {
        if let i = deck.cards.firstIndex(where: { $0.id == c.id }) { deck.cards[i] = c.graded(g) }
        queue.removeFirst()
        // Bilinemeyen kart bu oturumda yeniden sorulur
        if g == .again { queue.append(c.id) } else { done += 1 }
        shown = false
    }
}

struct QuizView: View {
    let cards: [StudyCard]
    @Environment(\.dismiss) private var dismiss
    @State private var questions: [(card: StudyCard, options: [String])] = []
    @State private var at = 0
    @State private var picked: String?
    @State private var right = 0

    var body: some View {
        VStack(spacing: 20) {
            HStack { Button("Kapat") { dismiss() }; Spacer(); Text("\(min(at + 1, max(1, questions.count))) / \(questions.count)").foregroundStyle(.secondary) }
            Spacer()
            if questions.indices.contains(at) {
                let q = questions[at]
                Text(q.card.front).font(.system(size: 28, weight: .bold)).multilineTextAlignment(.center).padding(.bottom, 10)
                ForEach(q.options, id: \.self) { o in
                    Button {
                        guard picked == nil else { return }
                        picked = o
                        if o == q.card.back { right += 1 }
                    } label: { Text(o).font(.title3).frame(maxWidth: 620).padding(14)
                        .background(picked == nil ? Color(.secondarySystemGroupedBackground) : o == q.card.back ? .green.opacity(0.35) : o == picked ? .red.opacity(0.35) : Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12)) }
                        .buttonStyle(.plain)
                }
                if picked != nil { Button("Sonraki") { picked = nil; at += 1 }.buttonStyle(.borderedProminent).controlSize(.large) }
            } else { Text("\(questions.count) sorudan \(right) doğru").font(.title.bold()) }
            Spacer()
        }
        .padding(28).background(Color(.systemGroupedBackground).ignoresSafeArea())
        .onAppear {
            let backs = Array(Set(cards.map(\.back)))
            questions = cards.shuffled().prefix(20).map { c in (c, ([c.back] + backs.filter { $0 != c.back }.shuffled().prefix(3)).shuffled()) }
        }
    }
}

/// Çalışma/mola sayacı. Uygulama açıkken çalışır.
@MainActor
final class StudyTimer: ObservableObject {
    static let shared = StudyTimer()
    @Published private(set) var end: Date?
    @Published private(set) var left = 0.0
    @Published private(set) var isBreak = false
    private var length = 25.0
    private var timer: Timer?

    func start(minutes: Double, isBreak: Bool = false) {
        length = minutes
        self.isBreak = isBreak
        end = Date().addingTimeInterval(minutes * 60)
        left = minutes * 60
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
    }
    func stop() { timer?.invalidate(); timer = nil; end = nil }

    private func tick() {
        guard let end else { return }
        left = end.timeIntervalSinceNow
        guard left <= 0 else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        AudioServicesPlaySystemSound(1025)
        if !isBreak {
            UserDefaults.standard.set(Self.total + length, forKey: "studyMinutes")
            start(minutes: length >= 45 ? 10 : 5, isBreak: true)
        } else { stop() }
    }
    static var total: Double { UserDefaults.standard.double(forKey: "studyMinutes") }
}
