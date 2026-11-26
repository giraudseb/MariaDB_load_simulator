import SwiftUI
import AppKit

struct LogoView: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let name = scheme == .dark ? "mariadb-horizontal-white" : "mariadb-horizontal-black"
        if let url = Bundle.module.url(forResource: name, withExtension: "svg", subdirectory: "Resources/Logos"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(height: 28)
        } else {
            Text("Logo MariaDB introuvable").font(.caption).foregroundStyle(.secondary)
        }
    }
}
