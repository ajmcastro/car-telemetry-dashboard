import Intelligence
import OBDSimulator
import SwiftUI
import Telemetry

struct SettingsView: View {
    @Environment(Cockpit.self) private var cockpit
    @Environment(\.dismiss) private var dismiss
    let model: CanopyModel
    @State private var asksCode = false

    var body: some View {
        @Bindable var e = cockpit.settings
        let c = cockpit
        NavigationStack {
            Form {
                Section(c.t("Car", "Carro")) {
                    LabeledContent(c.t("Connected", "Ligado"), value: model.isLive ? model.carName : "–")
                    if !model.isSimulated { Button(c.t("Pair the MX+", "Emparelhar o MX+")) { model.pair() } }
                    #if !targetEnvironment(simulator)
                    Toggle(c.t("Demo with a simulated car", "Demonstração com carro simulado"), isOn: Binding { model.isSimulated } set: { c.setDemo($0) })
                    #endif
                    if model.isSimulated {
                        Picker(c.t("Simulated car", "Carro simulado"), selection: Bindable(model).simulatedKind) { ForEach(SimulatedCar.Kind.allCases, id: \.self) { Text(SimulatedCar($0).name).tag($0) } }
                        Toggle(c.t("Ignition", "Ignição"), isOn: Binding { model.ignition } set: { model.setIgnition($0) })
                        Toggle(c.t("Overheating and trouble codes", "Sobreaquecimento e códigos de avaria"), isOn: Bindable(model).hasFaults)
                        Toggle(c.t("Adapter hangs", "Adaptador bloqueado"), isOn: Bindable(model).isHung)
                        Toggle(c.t("Made-up storm ahead", "Tempestade inventada em frente"), isOn: Binding { model.hasStorm } set: { model.hasStorm = $0; c.reloadWeather() })
                    }
                }
                Section {
                    LabeledContent(c.t("Code for Canopy Link", "Código para o Canopy Link")) { Text(model.code.pretty).font(.title.monospaced().bold()).foregroundStyle(.primary).textSelection(.enabled) }
                    LabeledContent(c.t("State", "Estado"), value: model.phoneConnected ? c.t("Connected", "Ligado") : model.phoneRefused ? c.t("An iPhone tried with another code", "Um iPhone tentou com outro código") : c.t("Waiting for the iPhone", "À espera do iPhone"))
                    if !model.address.isEmpty { LabeledContent(c.t("Address, if not found", "Endereço, se não for encontrado"), value: model.address) }
                    Button(c.t("New code", "Novo código")) { asksCode = true }
                    Toggle(c.t("Use this iPad's own GPS", "Usar o GPS deste iPad"), isOn: $e.ownGPS)
                } header: { Text("iPhone") } footer: { Text(c.t("Type the code once in Canopy Link on the iPhone. Only iPads with mobile data have GPS of their own.", "Escreva o código uma vez no Canopy Link do iPhone. Só os iPads com dados móveis têm GPS próprio.")) }
                Section(c.t("Display", "Ecrã")) {
                    Picker(c.t("Theme", "Tema"), selection: $e.theme) {
                        Text(c.t("Automatic", "Automático")).tag(ThemeChoice.automatic); Text(c.t("Night", "Noite")).tag(ThemeChoice.night)
                        Text(c.t("Night, dimmed red", "Noite, vermelho suave")).tag(ThemeChoice.dimmed); Text(c.t("Day", "Dia")).tag(ThemeChoice.day)
                    }
                    Picker(c.t("Language", "Idioma"), selection: $e.language) { Text("English").tag(Language.english); Text("Português").tag(Language.portuguese) }
                    Toggle(c.t("Page buttons on the right", "Botões das páginas à direita"), isOn: $e.railOnRight)
                    Toggle(c.t("Miles", "Milhas"), isOn: $e.miles)
                    Toggle("Fahrenheit", isOn: $e.fahrenheit)
                    Toggle(c.t("Rain radar on the map", "Radar de chuva no mapa"), isOn: $e.radar)
                }
                Section {
                    Toggle(c.t("Speak cautions and warnings", "Dizer avisos em voz alta"), isOn: $e.voice)
                    Button(c.t("Try the voice", "Experimentar a voz")) { c.voice.say(c.t("Heavy rain in 12 kilometres. Keep more distance.", "Chuva forte a 12 quilómetros. Aumente a distância."), c.language, tone: .caution) }
                    Toggle(c.t("Change pages by itself", "Mudar de página automaticamente"), isOn: $e.automaticPages)
                } header: { Text(c.t("Alerts", "Alertas")) } footer: { Text(c.t("Automatic pages: systems while warming up, driving in town, map when cruising to a destination. A page you choose stays for ten minutes.", "Páginas automáticas: sistemas ao aquecer, condução na cidade, mapa em cruzeiro com destino. Uma página escolhida por si fica dez minutos.")) }
                Section(c.t("Fuel", "Combustível")) {
                    Stepper(c.t("Reserve: \(Int(e.reserve)) L", "Reserva: \(Int(e.reserve)) L"), value: $e.reserve, in: 3...20)
                    Stepper(c.t("Price: \(c.language.number(e.price, 2)) € per litre", "Preço: \(c.language.number(e.price, 2)) € por litro"), value: $e.price, in: 0...4, step: 0.01)
                }
                Section {
                    NavigationLink(c.t("Diagnostics", "Diagnóstico")) { DiagnosticView(model: model).preferredColorScheme(.dark) }
                    if let url = model.logURL { ShareLink(c.t("Share the log", "Partilhar o registo"), item: url) }
                    LabeledContent(c.t("Version", "Versão"), value: CanopyModel.version)
                    LabeledContent(c.t("Wording by Apple Intelligence", "Texto pela Apple Intelligence"), value: Writer.isAvailable ? c.t("available", "disponível") : c.t("not available", "indisponível"))
                } footer: {
                    Text(c.t("Trips stay on this iPad. For the weather, places rounded to about one kilometre go to Open-Meteo. The map and routes come from Apple, the radar from RainViewer, warnings from IPMA.",
                             "As viagens ficam neste iPad. Para a meteorologia, locais arredondados a cerca de um quilómetro são enviados à Open-Meteo. O mapa e os percursos vêm da Apple, o radar da RainViewer, os avisos do IPMA."))
                }
            }
            .navigationTitle(c.t("Settings", "Definições")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(c.t("Done", "OK")) { dismiss() } }
            .confirmationDialog(c.t("Every paired iPhone must be paired again.", "Será preciso emparelhar de novo os iPhones."), isPresented: $asksCode, titleVisibility: .visible) { Button(c.t("New code", "Novo código")) { model.newCode() } }
        }
        .preferredColorScheme(.dark)
    }
}

/// Shown once, before anything else.
struct NoticeView: View {
    @Environment(Cockpit.self) private var cockpit
    var body: some View {
        @Bindable var e = cockpit.settings
        let c = cockpit
        VStack(alignment: .leading, spacing: 22) {
            HStack { Text("Canopy").font(.system(size: 52, weight: .bold)); Spacer(); Picker("", selection: $e.language) { Text("English").tag(Language.english); Text("Português").tag(Language.portuguese) }.pickerStyle(.segmented).frame(width: 260) }
            row("eye", c.t("The road comes first. Set everything up before you leave; while driving, one tap must be enough.", "A estrada está primeiro. Prepare tudo antes de partir; em andamento, um toque tem de chegar."))
            row("gauge.with.needle", c.t("Your car's own instruments and warnings decide. Canopy can be wrong, late or silent.", "Os instrumentos e avisos do seu carro é que contam. O Canopy pode errar, atrasar-se ou falhar."))
            row("book.closed", c.t("Canopy only reads from the car. It never changes anything in it.", "O Canopy só lê dados do carro. Nunca altera nada nele."))
            row("ipad.landscape", c.t("Mount the iPad firmly, away from airbags and out of the view of the road. Check the rules of your country.", "Fixe bem o iPad, longe dos airbags e sem tapar a estrada. Verifique as regras do seu país."))
            HStack(spacing: 14) {
                button(c.t("Use my car", "Usar o meu carro"), true) { e.noticeSeen = true }
                #if !targetEnvironment(simulator)
                button(c.t("Try the demo", "Ver a demonstração"), false) { c.setDemo(true); e.noticeSeen = true }
                #endif
            }
        }
        .padding(48).frame(maxWidth: 860).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.night.ground).foregroundStyle(Theme.night.text)
    }
    private func row(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 18) { Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(Theme.night.accent).frame(width: 44); Text(text).font(.system(size: 22)).fixedSize(horizontal: false, vertical: true) }
    }
    private func button(_ t: String, _ main: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(t).font(.system(size: 22, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 64).foregroundStyle(main ? .black : Theme.night.text).background(main ? Theme.night.accent : Theme.night.line, in: .rect(cornerRadius: 14)) }.buttonStyle(.plain)
    }
}
