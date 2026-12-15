import SwiftUI
import LocalAuthentication

struct SiteBiometricGate<Content: View>: View {
    @AppStorage("siteBiometricLock") private var enabled=false
    @AppStorage("siteLanguage") private var language="en"
    @Environment(\.scenePhase) private var phase
    @State private var unlocked=false
    @State private var authenticating=false
    @State private var generation=UUID()
    @State private var context:LAContext?
    @State private var message=""
    @ViewBuilder var content:()->Content
    private var blocked:Bool { enabled && !unlocked }
    private func local(_ en:String,_ fi:String,_ ru:String)->String { language=="fi" ? fi : language=="ru" ? ru : en }
    var body:some View {
        ZStack {
            // Remove presented navigation and sheets when locked rather than
            // merely covering the root view. Saved archive remains intact.
            if blocked {
                VStack(spacing:18) {
                    Image(systemName:"lock.shield").font(.largeTitle)
                    Text("Tarkastus Site").font(.title2.bold())
                    Button(local("Unlock","Avaa lukitus","Разблокировать")) { unlock() }.disabled(authenticating).buttonStyle(.borderedProminent)
                    Text(message).font(.footnote)
                }.padding().frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(Color(uiColor:.systemBackground).ignoresSafeArea())
            } else { content() }
            if enabled && phase != .active && !authenticating {
                Color(uiColor:.systemBackground).ignoresSafeArea().overlay { Image(systemName:"lock.shield").font(.largeTitle) }
            }
        }
        .onAppear { if enabled && phase == .active { unlock() } }
        .onChange(of:enabled) { value in
            lock()
            if value && phase == .active { unlock() }
        }
        .onChange(of:phase) { value in
            if value == .background && enabled { lock() }
            if value == .active && blocked { unlock() }
        }
    }
    private func lock() {
        generation=UUID(); context?.invalidate();context=nil;unlocked=false;authenticating=false
    }
    private func unlock() {
        guard blocked,!authenticating else{return}
        let attempt=LAContext()
        var error:NSError?
        guard attempt.canEvaluatePolicy(.deviceOwnerAuthentication,error:&error) else {
            message=local("Device authentication is unavailable.","Laitteen tunnistautuminen ei ole käytettävissä.","Аутентификация устройства недоступна.");return
        }
        context=attempt;authenticating=true
        let id=UUID();generation=id
        attempt.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:local("Unlock Tarkastus Site","Avaa Tarkastus Site","Разблокировать Tarkastus Site")) {success,_ in
            DispatchQueue.main.async {
                guard generation==id else{return}
                authenticating=false;context=nil;unlocked=success
                message=success ? "" : local("Authentication failed. Try again.","Tunnistautuminen epäonnistui. Yritä uudelleen.","Не удалось подтвердить личность. Повторите попытку.")
            }
        }
    }
}
struct SiteBiometricSetting: View {
    @AppStorage("siteBiometricLock") private var enabled=false
    @AppStorage("siteLanguage") private var language="en"
    @State private var busy=false
    @State private var message=""
    private func local(_ en:String,_ fi:String,_ ru:String)->String { language=="fi" ? fi : language=="ru" ? ru : en }
    var body:some View {
        Toggle(local("Face ID / Touch ID protection","Face ID / Touch ID -suojaus","Защита Face ID / Touch ID"),isOn:Binding(get:{enabled},set:change)).disabled(busy)
        Text(local("Save open edits before leaving the app. Locking closes open editors.","Tallenna muutokset ennen poistumista. Lukitus sulkee avoimet muokkaimet.","Сохраняйте изменения перед выходом. Блокировка закрывает открытые редакторы.")).font(.caption)
        if !message.isEmpty{Text(message).font(.caption)}
    }
    private func change(_ value:Bool) {
        let context=LAContext()
        var error:NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication,error:&error) else {
            message=local("Configure device authentication first.","Määritä ensin laitteen tunnistautuminen.","Сначала настройте защиту устройства.");return
        }
        busy=true
        context.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:local("Change Site protection","Muuta Site-suojausta","Изменить защиту Site")) {success,_ in
            DispatchQueue.main.async {
                busy=false
                if success{enabled=value;message=""}
                else{message=local("Authentication failed.","Tunnistautuminen epäonnistui.","Не удалось подтвердить личность.")}
            }
        }
    }
}
