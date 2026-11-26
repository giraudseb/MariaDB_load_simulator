import SwiftUI
import AppKit

private let resourceBundle: Bundle = {
    // Packaged .app: resources live in Contents/Resources. Bundle.module only as a fallback for `swift run`.
    if let url = Bundle.main.resourceURL?.appendingPathComponent("LoadSimulator_LoadSimulator.bundle"),
       let bundle = Bundle(url: url) {
        return bundle
    }
    return Bundle.module
}()

struct LogoView: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let name = scheme == .dark ? "mariadb-horizontal-white" : "mariadb-horizontal-black"
        if let url = resourceBundle.url(forResource: name, withExtension: "svg", subdirectory: "Resources/Logos"),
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
