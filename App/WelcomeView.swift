import MothershipCore
import SwiftUI

struct WelcomeView: View {
    let buildInfo: BuildInfo?
    @State private var showsSonarrPreview = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(systemName: "server.rack")
                    .font(.largeTitle)
                    .foregroundStyle(.mint)
                    .padding()
                    .background(.mint.opacity(0.12), in: .circle)
                    .accessibilityHidden(true)

                Text("Mothership")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)

                Text("Early development")
                    .foregroundStyle(.secondary)

                if let buildInfo {
                    Text("Version \(buildInfo.version) (\(buildInfo.build))")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                Button("Preview Sonarr addresses") {
                    showsSonarrPreview = true
                }
                .buttonStyle(.bordered)
                .padding(.top, 8)
            }
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .sheet(isPresented: $showsSonarrPreview) {
            SonarrAddressPreviewView()
        }
    }
}

#Preview {
    WelcomeView(buildInfo: nil)
}
