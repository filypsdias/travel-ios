import SwiftUI
import TravelKit

/// First launch: connect this iPhone with a one-time code from the web app (Account → iPhone app).
struct PairView: View {
    @Environment(AppModel.self) private var app
    @State private var code = ""
    @State private var server = ""
    @State private var busy = false
    @State private var error: String?
    @State private var showServer = false
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                ZStack {
                    Image("cover-miami").resizable().scaledToFill()
                        .frame(height: 300).clipped()
                        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .center, endPoint: .bottom))
                    PlaneMascot(size: 30)
                    VStack(spacing: 6) {
                        Spacer()
                        Text("Travel").font(.system(size: 40, weight: .bold)).foregroundStyle(.white)
                        Text("Your family trips, in your pocket").font(Theme.body).foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(.bottom, 28)
                }
                .frame(height: 300)
                .clipShape(.rect(cornerRadius: Theme.rXl))
                .padding(.horizontal, 12)

                VStack(alignment: .leading, spacing: 14) {
                    Text("Connect this iPhone").font(Theme.display(24)).foregroundStyle(Theme.ink)
                    Text("On the Travel website, open Account → iPhone app → Connect iPhone, then type the 8-character code here.")
                        .font(Theme.body).foregroundStyle(Theme.muted)

                    TextField("XXXX-XXXX", text: $code)
                        .font(.system(size: 28, weight: .semibold, design: .monospaced))
                        .multilineTextAlignment(.center)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .padding(.vertical, 16)
                        .background(.white, in: .rect(cornerRadius: Theme.rMd))
                        .overlay(RoundedRectangle(cornerRadius: Theme.rMd).stroke(focused ? Theme.blue : Theme.line, lineWidth: focused ? 2 : 1))
                        .accessibilityIdentifier("pairCode")
                        .onChange(of: code) { _, v in
                            let clean = String(v.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(8))
                            let formatted = clean.count > 4 ? String(clean.prefix(4)) + "-" + String(clean.dropFirst(4)) : clean
                            if formatted != v { code = formatted }
                        }

                    if showServer {
                        TextField("Server", text: $server)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(14).background(.white, in: .rect(cornerRadius: Theme.rMd))
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if let error {
                        Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red)
                            .transition(.opacity)
                    }

                    Button {
                        Task { await connect() }
                    } label: {
                        HStack {
                            if busy { ProgressView().tint(.white) }
                            Text(busy ? "Connecting…" : "Connect").font(.system(size: 17, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(code.count < 9 || busy)
                    .accessibilityIdentifier("pairConnect")

                    HStack {
                        Button(showServer ? "Hide server" : "Change server") { withAnimation(Theme.spring) { showServer.toggle() } }
                        Spacer()
                        Button("Try the demo") { withAnimation { app.startDemo() } }
                            .accessibilityIdentifier("tryDemo")
                    }
                    .font(.system(size: 15, weight: .medium))
                    .padding(.top, 4)
                }
                .padding(.horizontal, 24)
            }
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .onAppear { server = app.server }
    }

    func connect() async {
        busy = true; error = nil
        defer { busy = false }
        do { try await app.pair(server: server.isEmpty ? AppModel.defaultServer : server, code: code) }
        catch { withAnimation { self.error = error.localizedDescription } }
    }
}
