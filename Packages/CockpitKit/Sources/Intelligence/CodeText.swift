import Foundation
import OBDKit

/// What the common standard codes mean. Makers' own codes (P1…, P3…) aren't public, so the app names only their area.
public enum CodeText {
    private static let known: [String: (String, String)] = [
        "P0101": ("Air flow sensor: implausible value", "Sensor de fluxo de ar: valor implausível"),
        "P0102": ("Air flow sensor: signal too low", "Sensor de fluxo de ar: sinal baixo"),
        "P0113": ("Intake air temperature sensor: signal too high", "Sensor de temperatura do ar: sinal alto"),
        "P0117": ("Coolant temperature sensor: signal too low", "Sensor de temperatura do líquido: sinal baixo"),
        "P0118": ("Coolant temperature sensor: signal too high", "Sensor de temperatura do líquido: sinal alto"),
        "P0128": ("Coolant doesn't reach its temperature, often the thermostat", "Líquido não atinge a temperatura, muitas vezes o termóstato"),
        "P0133": ("Oxygen sensor before the catalyst: slow", "Sonda lambda antes do catalisador: lenta"),
        "P0171": ("Mixture too lean", "Mistura demasiado pobre"),
        "P0172": ("Mixture too rich", "Mistura demasiado rica"),
        "P0234": ("Turbo pressure too high", "Pressão do turbo demasiado alta"),
        "P0299": ("Turbo pressure too low", "Pressão do turbo demasiado baixa"),
        "P0300": ("Misfires in several cylinders", "Falhas de ignição em vários cilindros"),
        "P0301": ("Misfire in cylinder 1", "Falha de ignição no cilindro 1"),
        "P0302": ("Misfire in cylinder 2", "Falha de ignição no cilindro 2"),
        "P0303": ("Misfire in cylinder 3", "Falha de ignição no cilindro 3"),
        "P0304": ("Misfire in cylinder 4", "Falha de ignição no cilindro 4"),
        "P0335": ("Crankshaft sensor", "Sensor da cambota"),
        "P0340": ("Camshaft sensor", "Sensor da árvore de cames"),
        "P0401": ("Exhaust recirculation: flow too low", "Recirculação dos gases (EGR): fluxo insuficiente"),
        "P0402": ("Exhaust recirculation: flow too high", "Recirculação dos gases (EGR): fluxo excessivo"),
        "P0420": ("Catalyst works less well than it should", "Eficiência do catalisador abaixo do limite"),
        "P0442": ("Small leak in the fuel vapour system", "Pequena fuga no sistema de vapores"),
        "P0455": ("Large leak in the fuel vapour system, often the tank cap", "Grande fuga no sistema de vapores, muitas vezes o tampão"),
        "P0500": ("Vehicle speed sensor", "Sensor de velocidade"),
        "P0562": ("System voltage too low", "Tensão do sistema baixa"),
        "P0563": ("System voltage too high", "Tensão do sistema alta"),
        "P0606": ("Engine control unit: internal fault", "Unidade do motor: avaria interna"),
        "P0700": ("Gearbox control unit reports a fault", "A unidade da caixa indica uma avaria"),
        "P2002": ("Particulate filter works less well than it should", "Eficiência do filtro de partículas abaixo do limite"),
        "P2263": ("Turbo system: performance", "Sistema do turbo: desempenho"),
        "P2463": ("Particulate filter: too much soot", "Filtro de partículas: fuligem em excesso"),
        "P20EE": ("Exhaust treatment with AdBlue works less well than it should", "Eficiência do tratamento com AdBlue abaixo do limite"),
        "P203F": ("AdBlue level too low", "Nível de AdBlue demasiado baixo"),
        "U0100": ("No contact with the engine control unit", "Sem comunicação com a unidade do motor"),
        "U0101": ("No contact with the gearbox control unit", "Sem comunicação com a unidade da caixa"),
        "U0121": ("No contact with the brake control unit (ABS)", "Sem comunicação com a unidade dos travões (ABS)"),
    ]

    public static func meaning(_ code: String, _ l: Language) -> String {
        if let k = known[code] { return l.pick(k.0, k.1) }
        let c = Array(code)
        guard c.count == 5 else { return code }
        let area: (String, String) = switch (c[0], c[2]) {
        case ("P", "1"), ("P", "2"): ("Fuel and air", "Combustível e ar")
        case ("P", "3"): ("Ignition", "Ignição")
        case ("P", "4"): ("Emissions control", "Controlo de emissões")
        case ("P", "5"): ("Speed and idle control", "Velocidade e ralenti")
        case ("P", "6"): ("Control unit", "Unidade de controlo")
        case ("P", "7"), ("P", "8"), ("P", "9"): ("Gearbox", "Caixa de velocidades")
        case ("P", "A"), ("P", "B"), ("P", "C"): ("Hybrid system", "Sistema híbrido")
        case ("C", _): ("Chassis: brakes, steering, suspension", "Chassis: travões, direção, suspensão")
        case ("B", _): ("Body: airbags, comfort", "Carroçaria: airbags, conforto")
        case ("U", _): ("Network between control units", "Rede entre unidades")
        default: ("Engine and gearbox", "Motor e caixa")
        }
        let own = c[1] == "1" || (c[0] == "P" && c[1] == "3")
        return l.pick(area.0, area.1) + (own ? l.pick(" (maker's own code)", " (código do fabricante)") : "")
    }

    public static func kind(_ k: TroubleCode.Kind, _ l: Language) -> String {
        switch k {
        case .stored: l.pick("Stored", "Guardado")
        case .pending: l.pick("Pending", "Pendente")
        case .permanent: l.pick("Permanent", "Permanente")
        }
    }
}
