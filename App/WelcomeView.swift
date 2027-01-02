import MothershipCore
import SwiftUI

struct WelcomeView: View {
    let buildInfo: BuildInfo?
    @State private var showsSonarrPreview = false
    @State private var showsSonarrMachinePreview = false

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

                Button("Preview Sonarr machine") {
                    showsSonarrMachinePreview = true
                }
                .buttonStyle(.bordered)
            }
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .sheet(isPresented: $showsSonarrPreview) {
            SonarrAddressPreviewView()
        }
        .sheet(isPresented: $showsSonarrMachinePreview) {
            SonarrMachinePreviewView()
        }
    }
}

#Preview {
    WelcomeView(buildInfo: nil)
}
