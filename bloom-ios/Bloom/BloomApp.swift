import SwiftUI

@main
struct BloomApp: App {
    var body: some Scene {
        WindowGroup {
            BloomRoot().ignoresSafeArea()
        }
    }
}

struct BloomRoot: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> BloomViewController { BloomViewController() }
    func updateUIViewController(_ uiViewController: BloomViewController, context: Context) {}
}
