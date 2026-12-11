import SwiftUI

@main
struct SwarabhyasApp: App {
    @State private var model = PracticeModel()

    var body: some Scene {
        WindowGroup {
            PracticeView()
                .environment(model)
        }
    }
}
