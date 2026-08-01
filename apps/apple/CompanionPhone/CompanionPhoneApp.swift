import SwiftUI

@main
struct CompanionPhoneApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = ScreenTimeModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .task {
                    await model.refreshAuthorization()
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        Task {
                            await model.syncEvents()
                        }
                    }
                }
        }
    }
}
