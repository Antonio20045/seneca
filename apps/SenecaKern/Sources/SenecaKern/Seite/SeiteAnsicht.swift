import SwiftUI

#if os(macOS)
struct SeiteAnsicht: NSViewRepresentable {
    let host: SeiteHost
    func makeNSView(context: Context) -> SeiteBehaelter { host.behaelter }
    func updateNSView(_ nsView: SeiteBehaelter, context: Context) {}
}
#else
struct SeiteAnsicht: UIViewRepresentable {
    let host: SeiteHost
    func makeUIView(context: Context) -> SeiteBehaelter { host.behaelter }
    func updateUIView(_ uiView: SeiteBehaelter, context: Context) {}
}
#endif
