import SwiftUI

// Offline iOS-specific quick start; do not reuse Android-only workflows.
struct SiteUserGuide: View {
    let language: String
    @State private var selected = ""
    static let titles: [String:String] = ["en": "User guide",
"fi": "Käyttöohje",
"ru": "Руководство пользователя",
"sv": "Användarhandbok",
"nb": "Brukerveiledning",
"da": "Brugervejledning",
"et": "Kasutusjuhend",
"lv": "Lietotāja rokasgrāmata",
"lt": "Naudotojo vadovas",
"de": "Benutzerhandbuch",
"fr": "Guide utilisateur",
"es": "Guía de usuario",
"it": "Guida utente",
"pl": "Instrukcja obsługi",
"nl": "Gebruikershandleiding",
"pt": "Manual do utilizador",
"cs": "Uživatelská příručka",
"sk": "Používateľská príručka",
"hu": "Felhasználói útmutató",
"ro": "Ghid de utilizare",
"bg": "Ръководство за потребителя",
"hr": "Korisnički priručnik",
"sl": "Uporabniški priročnik",
"el": "Οδηγός χρήστη",
"uk": "Посібник користувача",
"is": "Notendahandbók"]
    static func title(_ language:String)->String {titles[language] ?? titles["en"]!}
    private static let instructions: [String:[String]] = ["en": ["Create a client and project. Choose the active project and enter your personal details, document language, currency and PDF layout in Settings.","Record the daily diary, employees, completed shifts and breaks. Use group timers, tasks, dependencies, the calendar and area hierarchy. Stop running shifts before creating a backup.","Record transactions separately from purchase orders. Review recognized receipt date, currency, net and VAT before saving. Link stock items to barcodes and set minimum stock levels.","Record TR/MVR observations, defects, handovers, warranty events, checklists and meetings. Annotate photographs without changing the original, and add numbered plan marks.","Open Project overview to review tasks, weekly work and financial charts in separate currencies. In Documents, select PDF reports, XLSX work time in the time module, or a customer/internal handover ZIP. Check the selected files before sharing.","Free needs internet for editing and creating reports; Premium adds offline work, no ads, private backups and shared finished PDFs. Subscription and Drive production access are not yet enabled in these test builds.","No app account registration is required. Google Drive is for shared finished PDFs, not for editing a shared database.","Keep private JSON backups outside shared folders. iOS backups are not Android database imports. Check the app’s privacy and subscription settings."],
"fi": ["Luo asiakas ja kohde. Valitse aktiivinen kohde ja määritä asetuksissa henkilötiedot, asiakirjan kieli, valuutta ja PDF-asettelu.","Kirjaa työmaapäiväkirja, työntekijät, päättyneet työvuorot ja tauot. Käytä ryhmäajastimia, tehtäviä, riippuvuuksia, kalenteria ja tilahierarkiaa. Päätä käynnissä olevat työvuorot ennen varmuuskopiointia.","Kirjaa taloustapahtumat erikseen hankintatilauksista. Tarkista kuitin tunnistettu päiväys, valuutta, veroton summa ja ALV ennen tallennusta. Yhdistä varastotuotteet viivakoodeihin ja määritä vähimmäisvarasto.","Kirjaa TR/MVR-havainnot, puutteet, vastaanotto, takuutapahtumat, tarkistuslistat ja kokoukset. Merkitse valokuvat alkuperäistä muuttamatta ja lisää piirustuksiin numeroituja pisteitä.","Avaa kohteen yleiskatsaus: tehtävät, viikon työaika ja talousgraafit valuutoittain. Asiakirjoista voit luoda PDF-raportteja ja luovutuksen asiakas- tai sisäisen ZIP-paketin, työajasta XLSX-tiedoston. Tarkista valitut tiedostot ennen jakamista.","Free vaatii internetyhteyden muokkaukseen ja raporttien luontiin; Premium mahdollistaa offline-työn, mainoksettomuuden, yksityiset varmuuskopiot ja valmiiden PDF-tiedostojen jakamisen. Tilauksen ja Driven tuotantokäyttö ei ole vielä käytössä näissä testiversioissa.","Sovellukseen ei rekisteröidä tiliä. Google Drive on valmiiden PDF-tiedostojen jakamiseen, ei yhteisen tietokannan muokkaamiseen.","Säilytä yksityiset JSON-varmuuskopiot erillään jaetuista kansioista. iOS-varmuuskopiot eivät ole Android-tietokantatuonteja. Tarkista tietosuoja- ja tilausasetukset."],
"ru": ["Создайте заказчика и объект. Выберите активный объект и настройте персональные данные, язык документов, валюту и оформление PDF.","Ведите строительный журнал, работников, смены и перерывы. Используйте групповые таймеры, задачи, зависимости, календарь и иерархию помещений. Перед резервным копированием завершите активные смены.","Учитывайте финансовые операции отдельно от заказов материалов. Проверьте распознанную дату чека, валюту, сумму без НДС и НДС перед сохранением. Привяжите штрихкоды к материалам и задайте минимальные остатки.","Ведите TR/MVR, дефекты, приёмку, гарантии, чек-листы и совещания. Наносите отметки на фотографии без изменения оригинала и добавляйте номерные точки на чертежах.","Откройте состояние объекта: задачи, недельное рабочее время и финансовые графики по отдельным валютам. В документах формируйте PDF и комплект сдачи ZIP для заказчика или внутреннего архива, в учёте времени — XLSX. Проверяйте выбранные файлы перед отправкой.","Free требует интернет для создания и редактирования отчётов; Premium добавляет работу офлайн, отсутствие рекламы, личные копии и обмен готовыми PDF. Рабочие подписки и доступ к Drive ещё не включены в тестовых сборках.","Регистрация аккаунта в приложении не нужна. Google Drive предназначен для обмена готовыми PDF, а не для редактирования общей базы данных.","Храните личные резервные копии JSON отдельно от общих папок. Копии iOS не импортируют базу Android. Проверяйте настройки конфиденциальности и подписки."],
"nl": ["Maak een klant en project aan. Kies het actieve project en stel persoonlijke gegevens, documenttaal, valuta en PDF-opmaak in.","Registreer het dagboek, werknemers, diensten en pauzes. Gebruik groepstimers, taken, afhankelijkheden, kalender en ruimtehiërarchie. Beëindig actieve diensten vóór een back-up.","Registreer financiële transacties apart van bestellingen. Controleer herkende datum, valuta, nettobedrag en btw vóór het opslaan. Koppel barcodes aan materialen en stel minimumvoorraden in.","Registreer TR/MVR, gebreken, oplevering, garantie, checklists en vergaderingen. Markeer foto's zonder het origineel te wijzigen en voeg genummerde markeringen toe aan tekeningen.","Open het projectoverzicht voor taken, weekuren en financiële grafieken per valuta. Maak PDF-rapporten en een klant- of intern ZIP-pakket bij Documenten; exporteer XLSX bij Urenregistratie. Controleer bestanden vóór het delen.","Free vereist internet voor bewerken en rapporten maken; Premium biedt offline werken, geen advertenties, privéback-ups en gedeelde voltooide PDF's. Productietoegang voor abonnementen en Drive is nog niet ingeschakeld in deze testversies.","Registratie van een app-account is niet nodig. Google Drive dient voor het delen van voltooide PDF's, niet voor het bewerken van een gedeelde database.","Bewaar privé-JSON-back-ups buiten gedeelde mappen. iOS-back-ups zijn geen Android-database-imports. Controleer privacy- en abonnementsinstellingen."]]
    private static let names: [String:String] = ["en": "English",
"fi": "Suomi",
"ru": "Русский",
"nl": "Nederlands"]
    private var code:String {Self.instructions[selected] != nil ? selected : Self.instructions[language] != nil ? language : "en"}
    var body:some View {
        List {
            Section {
                Picker("Language",selection:Binding(get:{code},set:{selected=$0})) {
                    ForEach(Self.names.keys.sorted(),id:\.self) {Text(Self.names[$0] ?? $0).tag($0)}
                }
                if Self.instructions[language] == nil {Text("This iOS guide is currently available in "+Self.names.keys.sorted().compactMap{Self.names[$0]}.joined(separator:", ")+".").font(.caption).foregroundStyle(.secondary)}
            }
            Section("Tarkastus Site · iOS") {
                ForEach(Array((Self.instructions[code] ?? []).enumerated()),id:\.offset) { index, paragraph in
                    HStack(alignment:.top,spacing:10) {
                        Text(String(index+1)+".").font(.headline).foregroundStyle(.secondary)
                        Text(paragraph).fixedSize(horizontal:false,vertical:true)
                    }.padding(.vertical,4)
                }
            }
        }.navigationTitle(Self.title(language))
    }
}
