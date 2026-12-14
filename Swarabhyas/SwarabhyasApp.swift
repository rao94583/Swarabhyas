import SwiftUI

@main
struct SwarabhyasApp: App {
    @State private var model = DemoDirector.isRequested ? DemoDirector.makeModel() : PracticeModel()

    var body: some Scene {
        WindowGroup {
            PracticeView()
                .environment(model)
                .task {
                    if DemoDirector.isRequested { await DemoDirector(model: model).run() }
                }
        }
    }
}
