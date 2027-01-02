import MothershipCore
import SwiftUI

struct SonarrAddressPreviewView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var localAddress = ""
    @State private var remoteAddress = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label {
                        Text("Preview only. Nothing is saved or sent. Does not verify reachability, identity, or certificates.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "eye")
                            .foregroundStyle(.secondary)
                    }
                }

                addressSection(
                    title: "Local address (optional)",
                    prompt: "e.g. 192.168.1.10:8989",
                    accessibilityLabel: "Local Sonarr address",
                    footer: "Optional. Sonarr commonly uses port 8989 on a home network. Leave out credentials, API keys, and secrets, including in paths.",
                    text: $localAddress
                )

                addressSection(
                    title: "Remote address (optional)",
                    prompt: "e.g. sonarr.example.com/sonarr",
                    accessibilityLabel: "Remote Sonarr address",
                    footer: "Optional. Include any reverse-proxy path prefix such as /sonarr. Both addresses should reach the same instance.",
                    text: $remoteAddress
                )
            }
            .navigationTitle("Sonarr address preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        clearAddresses()
                        dismiss()
                    }
                }
            }
        }
        .onDisappear(perform: clearAddresses)
    }

    private func addressSection(
        title: String,
        prompt: String,
        accessibilityLabel: String,
        footer: String,
        text: Binding<String>
    ) -> some View {
        Section {
            TextField(prompt, text: text)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .privacySensitive()
                .accessibilityLabel(accessibilityLabel)

            if let result = Self.preview(for: text.wrappedValue) {
                previewRow(for: result, text: text)
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
    }

    @ViewBuilder
    private func previewRow(for result: AddressPreviewResult, text: Binding<String>) -> some View {
        switch result {
        case .valid(let url, let safety):
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Inferred base URL")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(url.absoluteString)
                        .font(.footnote.monospaced())
                        .privacySensitive()
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Check the path prefix. Known page paths, queries and fragments are removed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let suggestedURL = SonarrAddressPreview.suggestedDefaultPortURL(for: url) {
                    VStack(alignment: .leading, spacing: 2) {
                        Button("Use port \(String(SonarrAddressPreview.defaultPort))") {
                            text.wrappedValue = suggestedURL.absoluteString
                        }
                        .buttonStyle(.borderless)
                        .font(.subheadline.weight(.medium))

                        Text("Replaces this field with the inferred base URL on port \(String(SonarrAddressPreview.defaultPort)).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                let guidance = Self.safetyGuidance(for: safety)
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(guidance.title)
                            .font(.subheadline.weight(.medium))
                        Text(guidance.detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: guidance.systemImage)
                        .foregroundStyle(guidance.tint)
                }
            }
            .padding(.vertical, 4)

        case .problem(let problem):
            let guidance = Self.problemGuidance(for: problem)
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(guidance.title)
                        .font(.subheadline.weight(.medium))
                    Text(guidance.detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
            }
            .padding(.vertical, 4)
        }
    }

    private func clearAddresses() {
        localAddress = ""
        remoteAddress = ""
    }

    private enum AddressPreviewResult {
        case valid(URL, AddressSafety)
        case problem(AddressProblem)
    }

    private struct Guidance {
        let title: String
        let detail: String
        let systemImage: String
        let tint: Color
    }

    private static func preview(for raw: String) -> AddressPreviewResult? {
        do {
            let url = try AddressParser.parse(raw)
            return .valid(url, AddressSafety.classify(url))
        } catch .empty {
            return nil
        } catch {
            return .problem(error)
        }
    }

    private static func safetyGuidance(for safety: AddressSafety) -> Guidance {
        switch safety {
        case .encrypted:
            Guidance(
                title: "HTTPS scheme",
                detail: "Certificate checks, service identity, and reachability are not verified by this preview.",
                systemImage: "lock",
                tint: .secondary
            )
        case .tailscale:
            Guidance(
                title: "Tailscale tunnel required",
                detail: "Plain HTTP to a Tailscale address requires an active Tailscale tunnel. Tunnel status and reachability are not checked here.",
                systemImage: "network.badge.shield.half.filled",
                tint: .orange
            )
        case .homeNetwork:
            Guidance(
                title: "Home network HTTP",
                detail: "Plain HTTP on a private or local address. Use only on a trusted home network. Reachability and service identity are not verified here.",
                systemImage: "wifi",
                tint: .orange
            )
        case .publicPlain:
            Guidance(
                title: "Public plain HTTP warning",
                detail: "Do not send credentials over plain HTTP to a public address. Use HTTPS or a Tailscale address with an active tunnel.",
                systemImage: "exclamationmark.triangle.fill",
                tint: .red
            )
        }
    }

    private static func problemGuidance(for problem: AddressProblem) -> (title: String, detail: String) {
        switch problem {
        case .empty:
            ("No address entered", "")
        case .invalid:
            (
                "Invalid address",
                "Enter a host or http/https URL without spaces, backslashes, or malformed percent-encoding. Ports must be between 1 and 65535."
            )
        case .unsupportedScheme:
            (
                "Unsupported scheme",
                "Use http:// or https://, or omit the scheme to let Mothership pick a default."
            )
        case .containsPassword:
            (
                "Leave credentials out of the URL",
                "Remove the username and password. Leave secrets and API keys out, including in paths."
            )
        }
    }
}

#Preview {
    SonarrAddressPreviewView()
}
