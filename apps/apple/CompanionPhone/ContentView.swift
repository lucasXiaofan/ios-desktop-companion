import FamilyControls
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: ScreenTimeModel
    @State private var pickerPresented = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Permission") {
                    LabeledContent("Family Controls", value: model.authorizationText)
                    Button("Authorize Screen Time") {
                        Task { await model.authorize() }
                    }
                }

                Section("Activities to limit") {
                    Button("Choose apps, sites, or categories") {
                        pickerPresented = true
                    }
                    Text(model.selectionSummary)
                        .foregroundStyle(.secondary)
                }

                Section("Daily budget") {
                    Stepper(
                        "\(model.limitMinutes) minutes",
                        value: $model.limitMinutes,
                        in: 1...240,
                        step: 5
                    )
                    Toggle("Shield after the limit", isOn: $model.shieldEnabled)
                    Button("Save and start monitoring") {
                        model.startMonitoring()
                    }
                    .disabled(!model.canMonitor)
                }

                Section("Challenge enforcement") {
                    Toggle(
                        "Fail phone-enabled challenges after 3 minutes",
                        isOn: $model.challengeEnforcementEnabled
                    )
                    Text(
                        "Uses the same opaque app/site selection. The system reports only that the selection crossed three minutes; it does not reveal app names or screen contents."
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }

                Section("Status") {
                    Text(model.status)
                    Text("Selections are opaque. Companion records threshold events, not the names of selected apps or viewed content.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Companion")
            .familyActivityPicker(
                isPresented: $pickerPresented,
                selection: $model.selection
            )
        }
    }
}
