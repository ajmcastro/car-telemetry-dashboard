import SwiftUI

struct LinkView: View {
    @Bindable var model: LinkModel

    var body: some View {
        NavigationStack {
            Form {
                if model.code == nil || model.refused { pairing } else { state; if model.noAnswer { pairing } }
                if model.permission == .denied || model.permission == .restricted {
                    Section { Text("Location is off for Canopy Link. Turn it on in Settings › Apps › Canopy Link.").foregroundStyle(.orange) }
                }
                if model.code != nil {
                    Section {
                        TextField("Only if the iPad isn't found", text: $model.manualAddress)
                            .keyboardType(.numbersAndPunctuation).autocorrectionDisabled().textInputAutocapitalization(.never)
                            .onSubmit { model.restart() }
                    } header: { Text("iPad address") }
                    Button(model.isRunning ? "Stop" : "Start") { model.isRunning ? model.stop() : model.start() }
                }
            }
            .navigationTitle("Canopy Link")
        }
    }

    private var state: some View {
        Section {
            LabeledContent("iPad") { if let p = model.peer { Text(p) } else { Text(LocalizedStringKey(model.status)) } }
            LabeledContent("GPS accuracy") { if let a = model.accuracy { Text("\(Int(a)) m") } else { Text("waiting") } }
            LabeledContent("Positions sent") { Text("\(model.sent)") }
        } footer: {
            if model.peer == nil { Text("Both devices must be on the same network. In the car, turn on this iPhone's hotspot and join it from the iPad.") }
            else { Text("You can lock the iPhone now.") }
        }
    }

    private var pairing: some View {
        Section {
            TextField("Code", text: $model.typedCode)
                .font(.title2.monospaced()).autocorrectionDisabled().textInputAutocapitalization(.characters)
                .onSubmit { model.pair() }
            Button("Pair") { model.pair() }
        } header: { Text("Pair with your iPad") } footer: {
            if model.refused { Text("The iPad found has another code. Type the one it shows under Settings › iPhone.").foregroundStyle(.orange) }
            else if model.noAnswer { Text("An iPad was found but doesn't let this iPhone in. Check that Canopy is open there and type its code again.").foregroundStyle(.orange) }
            else { Text("In Canopy on the iPad, open Settings › iPhone and type the code shown there. Once is enough.") }
        }
    }
}
