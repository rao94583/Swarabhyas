import SwiftUI

@main
struct SwarabhyasApp: App {
    @State private var model = DemoDirector.isRequested ? DemoDirector.makeModel() : PracticeModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            PracticeView()
                .environment(model)
                .task {
                    if DemoDirector.isRequested { await DemoDirector(model: model).run() }
                }
                .onChange(of: scenePhase) { _, phase in model.isInBackground = phase == .background }
        }
    }
}
