import SwiftUI

struct LinkView: View {
    @Bindable var model: LinkModel

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("iPad", value: model.peer ?? model.status)
                    LabeledContent("GPS accuracy", value: model.accuracy.map { "\(Int($0)) m" } ?? "waiting")
                    LabeledContent("Positions sent", value: "\(model.sent)")
                } footer: {
                    Text(model.peer == nil
                        ? "Both devices must be on the same network. In the car, turn on this iPhone's hotspot and join it from the iPad."
                        : "You can lock the iPhone now.")
                }
                if model.permission == .denied || model.permission == .restricted {
                    Section { Text("Location is off for Canopy Link. Turn it on in Settings › Apps › Canopy Link.").foregroundStyle(.orange) }
                }
                Section {
                    TextField("Only if the iPad isn't found", text: $model.manualAddress)
                        .keyboardType(.numbersAndPunctuation).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .onSubmit { model.restart() }
                } header: { Text("iPad address") }
                Button(model.isRunning ? "Stop" : "Start") { model.isRunning ? model.stop() : model.start() }
            }
            .navigationTitle("Canopy Link")
        }
    }
}
