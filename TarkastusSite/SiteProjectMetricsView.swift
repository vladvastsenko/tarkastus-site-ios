import SwiftUI
import Charts

struct SiteProjectMetricsView: View {
    @EnvironmentObject private var store:SiteStore
    @AppStorage("siteLanguage") private var language="en"
    let projectID:UUID
    @State private var currency:String?
    private func t(_ k:Int)->String { SiteLabels.text(k,language) }
    private func number(_ d:Decimal)->Double {NSDecimalNumber(decimal:d).doubleValue}
    private var netLabel:String {
        let labels=["en":"Excl. VAT","fi":"Ilman ALV:tä","sv":"Exkl. moms","nb":"Ekskl. mva.","da":"Ekskl. moms","et":"Ilma käibemaksuta","lv":"Bez PVN","lt":"Be PVM","ru":"Без НДС","fr":"Hors TVA","es":"Sin IVA","it":"IVA esclusa","de":"Ohne MwSt.","pl":"Bez VAT","pt":"Sem IVA","cs":"Bez DPH","ro":"Fără TVA","hu":"Áfa nélkül","el":"Χωρίς ΦΠΑ","sk":"Bez DPH","bg":"Без ДДС","hr":"Bez PDV-a","sl":"Brez DDV","uk":"Без ПДВ","is":"Án VSK","nl":"Excl. btw"]
        return labels[language] ?? labels["en"]!
    }
    var body:some View {
        let metrics=SiteProjectMetrics.calculate(store.archive,project:projectID)
        List {
            Section(t(274)) {
                LabeledContent(t(280),value:String(metrics.overdueTasks))
                LabeledContent(t(281),value:String(metrics.openSafety))
                LabeledContent(t(282),value:String(metrics.overduePurchases))
                LabeledContent(t(283),value:String(metrics.openHandover))
                LabeledContent(t(284),value:String(metrics.openWarranty))
                LabeledContent(SiteStockWords.low(language),value:String(metrics.lowStock))
            }
            Section(t(64)) {
                Chart {
                    ForEach(SiteTaskStatus.allCases,id:\.self) { status in
                        BarMark(x:.value(t(66),t(status.label)),y:.value(t(63),metrics.tasks[status] ?? 0))
                            .foregroundStyle(by:.value(t(66),t(status.label)))
                    }
                }.frame(height:180).chartLegend(.hidden)
                ForEach(SiteTaskStatus.allCases,id:\.self) { status in LabeledContent(t(status.label),value:String(metrics.tasks[status] ?? 0)) }
            }
            Section(t(43)+" · "+t(58)) {
                Chart(metrics.week) { day in
                    BarMark(x:.value(t(13),String(day.date.suffix(5))),y:.value(t(51),day.hours))
                        .foregroundStyle(Color(red:35/255,green:101/255,blue:93/255))
                }.frame(height:160)
                LabeledContent(t(63),value:metrics.week.reduce(0){$0+$1.hours}.formatted(.number.precision(.fractionLength(1...2)))+" h")
            }
            Section(t(129)+" · "+netLabel) {
                if !metrics.finances.isEmpty {
                    let active=metrics.finances.first{$0.currency==currency} ?? metrics.finances[0]
                    Picker(t(107),selection:Binding(get:{active.currency},set:{currency=$0})) {
                        ForEach(metrics.finances.map(\.currency),id:\.self) { Text($0).tag($0) }
                    }
                    LabeledContent(t(130),value:SiteMoney.display(active.income,active.currency))
                    LabeledContent(t(131),value:SiteMoney.display(active.expense,active.currency))
                    LabeledContent(t(132),value:SiteMoney.display(active.income-active.expense,active.currency))
                    Chart {
                        BarMark(x:.value(t(66),t(130)),y:.value(netLabel,number(active.income))).foregroundStyle(.green)
                        BarMark(x:.value(t(66),t(131)),y:.value(netLabel,number(active.expense))).foregroundStyle(.orange)
                    }.frame(height:130)
                    if active.expense>0 {
                        Chart {
                            ForEach(SiteCostCategory.allCases,id:\.self) { category in
                                BarMark(x:.value(netLabel,number(active.categories[category] ?? 0)),y:.value(t(110),t(category.label)))
                                    .foregroundStyle(.orange)
                            }
                        }.frame(height:190)
                        Text(t(131)+" · "+t(58)).font(.subheadline)
                        Chart(active.week) { day in
                            BarMark(x:.value(t(13),String(day.date.suffix(5))),y:.value(netLabel,number(day.expense))).foregroundStyle(.orange)
                        }.frame(height:150)
                    }
                }
                Text(t(142)).font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle(store.archive.projects.first{$0.id==projectID}?.name ?? t(274))
    }
}
