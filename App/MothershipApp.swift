import MothershipCore
import SwiftUI

@main
struct MothershipApp: App {
    private let buildInfo = Bundle.main.infoDictionary.flatMap(BuildInfo.init)

    var body: some Scene {
        WindowGroup {
            WelcomeView(buildInfo: buildInfo)
        }
    }
}
