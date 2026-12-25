import Foundation
import RouteWeather
import Telemetry

extension Signal {
    /// Name for people, used wherever the app speaks or explains.
    public func name(_ l: Language) -> String {
        switch self {
        case .speed: l.pick("Speed", "Velocidade")
        case .rpm: l.pick("Engine speed", "Rotação")
        case .gear: l.pick("Gear", "Mudança")
        case .pedal: l.pick("Accelerator", "Acelerador")
        case .load: l.pick("Load", "Carga")
        case .torquePercent: l.pick("Torque share", "Binário relativo")
        case .frictionPercent: l.pick("Friction", "Atrito")
        case .referenceTorque: l.pick("Reference torque", "Binário de referência")
        case .airFlow: l.pick("Air flow", "Fluxo de ar")
        case .intakePressure: l.pick("Intake pressure", "Pressão de admissão")
        case .turboVanes: l.pick("Turbo vanes", "Geometria do turbo")
        case .throttle: l.pick("Throttle", "Borboleta")
        case .ignitionAdvance: l.pick("Ignition advance", "Avanço da ignição")
        case .lambda: l.pick("Mixture (lambda)", "Mistura (lambda)")
        case .shortTrim: l.pick("Fuel trim, short", "Correção curta")
        case .longTrim: l.pick("Fuel trim, long", "Correção longa")
        case .railPressure: l.pick("Fuel rail", "Pressão de injeção")
        case .coolant: l.pick("Coolant", "Líquido refrigeração")
        case .oil: l.pick("Oil", "Óleo")
        case .intakeAir: l.pick("Intake air", "Ar de admissão")
        case .chargeAir: l.pick("Charge air", "Ar do intercooler")
        case .catalyst: l.pick("Catalyst", "Catalisador")
        case .exhaust: l.pick("Exhaust", "Escape")
        case .voltage: l.pick("12 V system", "Sistema 12 V")
        case .filterPressure: l.pick("Filter pressure", "Pressão do filtro")
        case .regeneration: l.pick("Regeneration", "Regeneração")
        case .regenerationTrigger: l.pick("Until regeneration", "Até à regeneração")
        case .adBlueLevel: "AdBlue"
        case .adBlueQuality: l.pick("AdBlue quality", "Qualidade AdBlue")
        case .adBlueTemperature: l.pick("AdBlue temperature", "Temperatura AdBlue")
        case .warningLamp: l.pick("Warning lamp", "Luz de avaria")
        case .tank: l.pick("Tank", "Depósito")
        case .fuelRate: l.pick("Fuel flow", "Débito")
        case .hybridCharge: l.pick("Hybrid battery", "Bateria híbrida")
        case .hybridCurrent: l.pick("Hybrid current", "Corrente híbrida")
        case .hybridVoltage: l.pick("Hybrid voltage", "Tensão híbrida")
        case .odometer: l.pick("Odometer", "Conta-quilómetros")
        case .outside: l.pick("Outside (car sensor)", "Exterior (sensor)")
        case .barometer: l.pick("Air pressure", "Pressão do ar")
        case .runTime: l.pick("Since start", "Desde o arranque")
        case .torque: l.pick("Torque", "Binário")
        case .power: l.pick("Power", "Potência")
        case .boost: l.pick("Boost", "Sobrepressão")
        case .consumption: l.pick("Consumption", "Consumo")
        case .acceleration: l.pick("Acceleration", "Aceleração")
        case .cornering: l.pick("Cornering", "Curva")
        case .gradient: l.pick("Gradient", "Inclinação")
        }
    }
}

extension ThreatKind {
    public func name(_ l: Language, level: Int = 1) -> String {
        switch self {
        case .rain: level > 1 ? l.pick("Heavy rain", "Chuva forte") : l.pick("Rain", "Chuva")
        case .snow: l.pick("Snow", "Neve")
        case .fog: level > 1 ? l.pick("Dense fog", "Nevoeiro denso") : l.pick("Fog", "Nevoeiro")
        case .crosswind: l.pick("Crosswind", "Vento lateral")
        case .ice: l.pick("Possible ice", "Possível gelo")
        case .heat: l.pick("Great heat", "Muito calor")
        case .glare: l.pick("Low sun ahead", "Sol baixo em frente")
        }
    }
}

/// The words of an alert: what, and what to do. Kept to about eight words.
public struct AlertText: Sendable, Equatable {
    public let title: String
    public let action: String
    public var spoken: String { action.isEmpty ? title + "." : "\(title). \(action)." }

    /// - Parameter along: metres already driven on the route, to say how far ahead something is.
    public init(_ a: Alert, _ l: Language, now: Double, along: Double? = nil) {
        let v = a.finding.value
        func n(_ digits: Int = 0) -> String { v.map { l.number($0, digits) } ?? "–" }
        switch a.kind {
        case .coolantCritical: (title, action) = (l.pick("Engine overheating, \(n()) °C", "Motor a sobreaquecer, \(n()) °C"), l.pick("Stop safely, engine off", "Pare em segurança e desligue"))
        case .coolantHigh: (title, action) = (l.pick("Coolant hot, \(n()) °C", "Refrigeração quente, \(n()) °C"), l.pick("Ease off and watch it", "Abrande e vigie"))
        case .oilCritical: (title, action) = (l.pick("Oil overheating, \(n()) °C", "Óleo a sobreaquecer, \(n()) °C"), l.pick("Stop safely, let it cool", "Pare em segurança, deixe arrefecer"))
        case .oilHigh: (title, action) = (l.pick("Oil hot, \(n()) °C", "Óleo quente, \(n()) °C"), l.pick("Ease off", "Abrande"))
        case .voltageCritical: (title, action) = (l.pick("Battery not charging, \(n(1)) V", "Bateria não carrega, \(n(1)) V"), l.pick("The engine may stop. Find a safe place", "O motor pode parar. Procure local seguro"))
        case .voltageLow: (title, action) = (l.pick("Low voltage, \(n(1)) V", "Tensão baixa, \(n(1)) V"), l.pick("Switch off what you don't need", "Desligue o que não precisa"))
        case .voltageHigh: (title, action) = (l.pick("Voltage too high, \(n(1)) V", "Tensão demasiado alta, \(n(1)) V"), l.pick("Have the charging system checked", "Mande verificar o sistema de carga"))
        case .warningLamp: (title, action) = (l.pick("Engine warning lamp is on", "Luz de avaria do motor acesa"), l.pick("See the codes when parked", "Veja os códigos ao estacionar"))
        case .adapterStuck: (title, action) = (l.pick("Adapter stuck, no car data", "Adaptador bloqueado, sem dados"), l.pick("When parked, unplug it and plug it in", "Ao estacionar, desligue-o e volte a ligar"))
        case .carSilent: (title, action) = (l.pick("Car data interrupted", "Dados do carro interrompidos"), l.pick("Reconnecting", "A religar"))
        case .belowReserve: (title, action) = (l.pick("Arriving with \(n()) L, below reserve", "Chegada com \(n()) L, abaixo da reserva"), l.pick("Plan a fuel stop", "Planeie abastecer"))
        case .fuelLow: (title, action) = (l.pick("Fuel low, \(n()) %", "Combustível baixo, \(n()) %"), l.pick("Refuel soon", "Abasteça em breve"))
        case .adBlueLow: (title, action) = (l.pick("AdBlue very low, \(n()) %", "AdBlue muito baixo, \(n()) %"), l.pick("Refill, or the car may not start", "Encha, ou o carro pode não arrancar"))
        case .adBlueSoon: (title, action) = (l.pick("AdBlue at \(n()) %", "AdBlue a \(n()) %"), l.pick("Refill in the next weeks", "Encha nas próximas semanas"))
        case .weather:
            guard let t = a.finding.threat else { (title, action) = ("", ""); return }
            var what = t.kind.name(l, level: t.level)
            if t.kind == .crosswind { what += " \(l.number(t.peak)) km/h" }
            if t.kind == .ice { what += ", \(l.number(t.peak)) °C" }
            if t.start <= now { what += l.pick(" now", " agora") }
            else if let along, t.to > 0, t.from > along { what += l.pick(" in \(l.number((t.from - along) / 1000)) km", " a \(l.number((t.from - along) / 1000)) km") }
            else { what += l.pick(" in \(l.time(t.start - now))", " daqui a \(l.time(t.start - now))") }
            title = what
            action = switch t.kind {
            case .rain, .snow, .fog: t.level > 1 ? l.pick("Slow down, keep more distance", "Reduza e aumente a distância") : ""
            case .crosswind: l.pick("Both hands on the wheel", "Duas mãos no volante")
            case .ice: l.pick("Gentle steering and braking", "Conduza com suavidade")
            case .heat: ""
            case .glare: l.pick("Sunglasses ready", "Óculos de sol à mão")
            }
        case .officialWarning:
            let w = a.finding.warning
            let colour = switch w?.colour { case .red: l.pick("Red", "vermelho"); case .orange: l.pick("Orange", "laranja"); default: l.pick("Yellow", "amarelo") }
            title = l.pick("\(colour) warning: \(w?.kind ?? "")", "Aviso \(colour): \(w?.kind ?? "")")
            action = w?.area ?? ""
        case .iceRisk: (title, action) = (l.pick("Outside \(n()) °C", "Exterior \(n()) °C"), l.pick("The road may be icy", "A estrada pode ter gelo"))
        case .rest: (title, action) = (l.pick("\(l.time(v ?? 0)) without a break", "\(l.time(v ?? 0)) sem pausa"), l.pick("Time to stop for a while", "É altura de parar um pouco"))
        case .iPadHot: (title, action) = (l.pick("iPad is hot", "iPad quente"), l.pick("Shade it or give it air", "Dê-lhe sombra ou ar"))
        case .regeneration: (title, action) = (l.pick("Filter regeneration running", "Regeneração do filtro em curso"), l.pick("Keep driving if you can", "Continue a conduzir se puder"))
        case .coldEngine: (title, action) = (l.pick("Engine still cold, \(n()) °C", "Motor ainda frio, \(n()) °C"), l.pick("Keep the revs low", "Mantenha rotações baixas"))
        case .notLikeYourCar:
            guard let x = a.finding.anomaly else { (title, action) = ("", ""); return }
            let gap = l.number(abs(x.value - x.usual), x.signal == .voltage ? 1 : 0)
            title = x.signal.name(l) + (x.value > x.usual ? l.pick(" \(gap) \(x.signal.unit) above usual", " \(gap) \(x.signal.unit) acima do habitual")
                                                         : l.pick(" \(gap) \(x.signal.unit) below usual", " \(gap) \(x.signal.unit) abaixo do habitual"))
            action = l.pick("Not urgent. Keep an eye on it", "Não é urgente. Vá vigiando")
        case .positionLost: (title, action) = (l.pick("No position from the iPhone", "Sem posição do iPhone"), l.pick("Check Canopy Link when parked", "Veja o Canopy Link ao estacionar"))
        }
    }
}
