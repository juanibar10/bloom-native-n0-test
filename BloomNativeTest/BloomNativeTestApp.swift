import SwiftUI

@main
struct BloomNativeTestApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @AppStorage("tapCount") private var tapCount = 0

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 60))
                .foregroundStyle(.green)
            Text("Bloom Native Test")
                .font(.title.bold())
            Text("La aplicación funciona en este iPhone")
                .multilineTextAlignment(.center)
            Text("Versión \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") · Compilación \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?")")
                .font(.footnote)
            Text("Contador: \(tapCount)")
                .font(.title2)
            Button("Sumar uno") { tapCount += 1 }
                .buttonStyle(.borderedProminent)
        }
        .padding(24)
    }
}
