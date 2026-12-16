import SwiftUI
import Charts
import Vision
import UIKit

struct SiteFinanceView: View {
    @EnvironmentObject private var store: SiteStore
    @AppStorage("siteLanguage") private var language = "en"
    @State private var selectedProject: UUID?
    @State private var selectedCurrency: String?
    @State private var editingEstimate: SiteEstimate?
    @State private var editingEntry: SiteFinanceEntry?
    private var finance: SiteFinance { store.archive.finance ?? SiteFinance() }
    private var project: UUID? { selectedProject ?? store.archive.activeProjectID ?? store.archive.projects.first?.id }
    private var currency: String { selectedCurrency ?? store.archive.profile.currency }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        List {
            Picker(t(6), selection: Binding(get: { project }, set: { selectedProject = $0 })) {
                Text("—").tag(UUID?.none)
                ForEach(store.archive.projects) { Text($0.name).tag(Optional($0.id)) }
            }
            Picker(t(107), selection: Binding(get: { currency }, set: { selectedCurrency = $0 })) {
                ForEach(SiteMoney.currencies, id: \.self) { Text($0).tag($0) }
            }
            if let project {
                let b = finance.balance(project: project, currency: currency)
                Section(t(129)) {
                    LabeledContent(t(130), value: SiteMoney.display(b.income.net, currency))
                    LabeledContent(t(131), value: SiteMoney.display(b.expense.net, currency))
                    LabeledContent(t(132), value: SiteMoney.display(b.net, currency))
                    LabeledContent(t(133), value: SiteMoney.display(b.gross, currency))
                    if b.income.net > 0 || b.expense.net > 0 {
                        Chart {
                            BarMark(x: .value("Category", t(130)), y: .value("Net", NSDecimalNumber(decimal: b.income.net).doubleValue)).foregroundStyle(.green)
                            BarMark(x: .value("Category", t(131)), y: .value("Net", NSDecimalNumber(decimal: b.expense.net).doubleValue)).foregroundStyle(.orange)
                        }.frame(height: 130)
                    }
                    Text(t(142)).font(.caption)
                    ForEach(finance.entries.filter { $0.projectID == project && $0.currency == currency }.sorted { $0.date > $1.date }) { entry in
                        Button { editingEntry = entry } label: {
                            VStack(alignment: .leading) {
                                Text(entry.description)
                                Text(entry.date + " · " + t(entry.direction.label) + " · " + SiteMoney.display(SiteMoney.decimal(entry.net) ?? 0, currency)).font(.caption)
                            }
                        }
                    }
                    Button(t(135)) { editingEntry = SiteFinanceEntry(projectID: project, currency: currency) }.disabled(!store.available)
                }
                Section(t(87)) {
                    ForEach(finance.estimates.filter { $0.projectID == project && $0.currency == currency }) { estimate in
                        Button { editingEstimate = estimate } label: {
                            VStack(alignment: .leading) {
                                Text(estimate.title)
                                Text(SiteMoney.display(estimate.total.gross, estimate.currency)).font(.caption)
                            }
                        }
                    }
                    Button(t(88)) { editingEstimate = SiteEstimate(projectID: project, currency: currency) }.disabled(!store.available)
                }
            }
        }.navigationTitle(t(129))
            .sheet(item: $editingEstimate) { SiteEstimateEditor(estimate: $0) }
            .sheet(item: $editingEntry) { SiteFinanceEntryEditor(entry: $0) }
    }
}
struct SiteFinanceEntryEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var entry: SiteFinanceEntry
    @State private var deleting = false
    @State private var readingReceipt = false
    @State private var receiptText: String?
    @State private var receiptError: String?
    @State private var showReceipt = false
    @State private var receiptSuggestion = SiteReceiptParser.Suggestion()
    @State private var confirmReceipt = false
    private var scanTitle: String {
        if language == "nl" { return "Bon herkennen" }
        let codes = ["en","fi","sv","nb","da","et","lv","lt","ru","fr","es","it","de","pl","pt","cs","ro","hu","el","sk","bg","hr","sl","uk","is"]
        let titles = ["Read receipt","Lue kuitti","Läs kvitto","Les kvittering","Læs kvittering","Loe kviitungit","Nolasīt čeku","Nuskaityti kvitą","Распознать чек","Lire le reçu","Leer recibo","Leggi ricevuta","Beleg lesen","Odczytaj paragon","Ler recibo","Načíst účtenku","Citește bonul","Nyugta beolvasása","Ανάγνωση απόδειξης","Načítať účtenku","Прочети касова бележка","Očitaj račun","Preberi račun","Розпізнати чек","Lesa kvittun"]
        return titles[codes.firstIndex(of: language) ?? 0]
    }
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                Picker(t(110), selection: $entry.direction) { ForEach(SiteFinanceDirection.allCases, id: \.self) { Text(t($0.label)).tag($0) } }
                Picker(t(110), selection: $entry.category) { ForEach(SiteCostCategory.allCases, id: \.self) { Text(t($0.label)).tag($0) } }
                TextField(t(8), text: $entry.description)
                TextField(t(13), text: $entry.date)
                TextField(t(143), text: $entry.counterparty)
                TextField(t(144), text: $entry.reference)
                Text(entry.currency)
                TextField("Net", text: $entry.net).keyboardType(.decimalPad)
                TextField(t(101), text: $entry.vat).keyboardType(.decimalPad)
                SitePhotoField(photos: $entry.receipts, label: 136)
                if !(entry.receipts ?? []).isEmpty {
                    ForEach(Array((entry.receipts ?? []).enumerated()), id: \.element.id) { index, photo in
                        Button {
                            readReceipt(photo)
                        } label: {
                            Label(scanTitle + " " + String(index + 1), systemImage: "text.viewfinder")
                        }.disabled(readingReceipt)
                    }
                }
                if readingReceipt { ProgressView() }
                if let receiptError { Text(receiptError).font(.caption).foregroundStyle(.secondary) }
                if store.archive.finance?.entries.contains(where: { $0.id == entry.id }) == true {
                    Button(t(35), role: .destructive) { deleting = true }
                }
            }.navigationTitle(t(135))
                .sheet(isPresented: $showReceipt) {
                    NavigationStack {
                        Form {
                            Section {
                                Text(t(146)).font(.caption)
                                if let currency = receiptSuggestion.currency, currency != entry.currency { Text(t(149)).foregroundStyle(.orange).font(.caption) }
                                if let date = receiptSuggestion.date { LabeledContent(t(13), value: date) }
                                if let currency = receiptSuggestion.currency { LabeledContent(t(107), value: currency) }
                                if let gross = receiptSuggestion.gross { LabeledContent(t(102), value: gross) }
                                if let net = receiptSuggestion.net { LabeledContent(t(100), value: net) }
                                if let vat = receiptSuggestion.vat { LabeledContent(t(101), value: vat) }
                                Button(t(14)) { confirmReceipt = true }
                                    .disabled(!canApplyReceipt || !store.available)
                            }
                            Section {
                                Text(receiptText ?? "").textSelection(.enabled)
                            }
                        }
                        .confirmationDialog(t(14) + "?", isPresented: $confirmReceipt) {
                            Button(t(14)) { applyReceipt(); showReceipt = false }
                            Button(t(15), role: .cancel) {}
                        }
                        .navigationTitle(scanTitle)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button(t(15)) { showReceipt = false } }
                            ToolbarItem(placement: .confirmationAction) {
                                ShareLink(item: receiptText ?? "")
                            }
                        }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(t(14)) { if store.update({ $0.editFinance { SiteArchive.upsert(entry, in: &$0.entries) } }) { dismiss() } }.disabled(!entry.valid)
                    }
                }
                .confirmationDialog(t(35) + "?", isPresented: $deleting) {
                    Button(t(35), role: .destructive) { if store.update({ $0.editFinance { $0.entries.removeAll { $0.id == entry.id } } }) { dismiss() } }
                }
        }
    }
    private var canApplyReceipt: Bool {
        guard receiptSuggestion.currency == nil || receiptSuggestion.currency == entry.currency else { return false }
        let amounts = receiptSuggestion.net.flatMap { SiteMoney.amount($0, currency: entry.currency) } != nil &&
            receiptSuggestion.vat.flatMap { SiteMoney.amount($0, currency: entry.currency) } != nil
        return receiptSuggestion.date != nil || amounts
    }
    private func applyReceipt() {
        guard canApplyReceipt, store.available else { return }
        if let date = receiptSuggestion.date { entry.date = date }
        // Do not change the currency of an existing expense, or apply an isolated tax.
        if let net = receiptSuggestion.net, let vat = receiptSuggestion.vat,
           SiteMoney.amount(net, currency: entry.currency) != nil,
           SiteMoney.amount(vat, currency: entry.currency) != nil {
            entry.net = net; entry.vat = vat
        }
    }
    private func readReceipt(_ photo: SitePhoto) {
        readingReceipt = true
        receiptError = nil
        receiptText = nil
        Task {
            defer { readingReceipt = false }
            do {
                let bytes = try SitePhotoStore.read(photo)
                let result = try await Task.detached(priority: .userInitiated) {
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    request.usesLanguageCorrection = true
                    if #available(iOS 16.0, *) { request.automaticallyDetectsLanguage = true }
                    try VNImageRequestHandler(data: bytes, options: [:]).perform([request])
                    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                }.value
                guard !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw SiteDataError.invalid }
                receiptText = result
                receiptSuggestion = SiteReceiptParser.parse(result)
                showReceipt = true
            } catch { receiptError = error.localizedDescription }
        }
    }
}
struct SiteEstimateEditor: View {
    @EnvironmentObject private var store: SiteStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("siteLanguage") private var language = "en"
    @State var estimate: SiteEstimate
    @State private var deleting = false
    @State private var removeLine: UUID?
    private func t(_ k: Int) -> String { SiteLabels.text(k, language) }
    var body: some View {
        NavigationStack {
            Form {
                TextField(t(8), text: $estimate.title)
                TextField(t(13), text: $estimate.date)
                TextField(t(108), text: $estimate.validUntil)
                TextField(t(109), text: $estimate.terms, axis: .vertical)
                Text(estimate.currency)
                ForEach($estimate.lines) { $line in
                    Section {
                        TextField(t(8), text: $line.description)
                        Picker(t(110), selection: $line.category) { ForEach(SiteCostCategory.allCases, id: \.self) { Text(t($0.label)).tag($0) } }
                        TextField(t(95), text: $line.quantity).keyboardType(.decimalPad)
                        TextField(t(96), text: $line.unit)
                        TextField(t(97), text: $line.unitCost).keyboardType(.decimalPad)
                        TextField(t(98), text: $line.markup).keyboardType(.decimalPad)
                        TextField(t(99), text: $line.vat).keyboardType(.decimalPad)
                        if let a = line.amounts(estimate.currency) {
                            LabeledContent(t(102), value: SiteMoney.display(a.gross, estimate.currency))
                        }
                        Button(t(35), role: .destructive) { removeLine = line.id }
                    }
                }
                Button(t(89)) { estimate.lines.append(SiteEstimateLine()) }
                Section(t(63)) {
                    LabeledContent(t(97), value: SiteMoney.display(estimate.total.cost, estimate.currency))
                    LabeledContent(t(100), value: SiteMoney.display(estimate.total.net, estimate.currency))
                    LabeledContent(t(101), value: SiteMoney.display(estimate.total.vat, estimate.currency))
                    LabeledContent(t(102), value: SiteMoney.display(estimate.total.gross, estimate.currency))
                    LabeledContent(t(103), value: SiteMoney.display(estimate.total.profit, estimate.currency))
                }
                if store.archive.finance?.estimates.contains(where: { $0.id == estimate.id }) == true { Button(t(35), role: .destructive) { deleting = true } }
            }.navigationTitle(t(88))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t(15)) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(t(14)) { if store.update({ $0.editFinance { SiteArchive.upsert(estimate, in: &$0.estimates) } }) { dismiss() } }.disabled(!estimate.valid) }
                }
                .confirmationDialog(t(35) + "?", isPresented: $deleting) {
                    Button(t(35), role: .destructive) { if store.update({ $0.editFinance { $0.estimates.removeAll { $0.id == estimate.id } } }) { dismiss() } }
                }
                .confirmationDialog(t(106), isPresented: Binding(get: { removeLine != nil }, set: { if !$0 { removeLine = nil } })) {
                    Button(t(35), role: .destructive) { if let id = removeLine { estimate.lines.removeAll { $0.id == id } }; removeLine = nil }
                }
        }
    }
}
