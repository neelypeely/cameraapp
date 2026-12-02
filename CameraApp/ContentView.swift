import SwiftUI

struct ContentView: View {
    @State private var taps = 0

    var body: some View {
        VStack(spacing: 20) {
            Text("Hello, Neel")
                .font(.largeTitle)
            Text("iOS \(UIDevice.current.systemVersion)")
                .foregroundStyle(.secondary)
            Button("Tapped \(taps) times") {
                taps += 1
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}
