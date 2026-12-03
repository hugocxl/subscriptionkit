import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// One of the apps the hugocxl.com subscription includes.
public struct HugoApp: Identifiable, Hashable, Sendable {
    /// Its id on hugocxl.com, as `latestRelease(app:)` takes it.
    public let id: String
    public let name: String
    /// Drawn on `tint` until the app's icon is added to `Resources` as `<id>.png`.
    let symbol: String
    let tint: Tint

    enum Tint: Sendable { case indigo, blue, orange, red }

    public static let filmatte = HugoApp(id: "filmatte", name: "Filmatte", symbol: "film", tint: .indigo)
    public static let screenDirector = HugoApp(
        id: "screen-director", name: "Screen Director", symbol: "camera.aperture", tint: .blue)
    public static let superroutine = HugoApp(
        id: "superroutine", name: "SuperRoutine", symbol: "sun.horizon.fill", tint: .orange)
    public static let macbox = HugoApp(id: "macbox", name: "MacBox", symbol: "gamecontroller.fill", tint: .red)

    /// Every app in the subscription, in the order the gate lists them.
    public static let all: [HugoApp] = [.filmatte, .screenDirector, .superroutine, .macbox]

    /// The subscription's price outside the App Store.
    public static let price = "€2.99 a month or €29 a year"

    /// Whether the package carries this app's icon; otherwise a tile with its symbol is drawn.
    var iconURL: URL? { Bundle.module.url(forResource: id, withExtension: "png") }
}

/// An app's icon as the Dock draws it: the artwork fills the middle 80% of `size`.
public struct HugoAppIcon: View {
    let app: HugoApp
    let size: CGFloat

    public init(_ app: HugoApp, size: CGFloat) {
        self.app = app
        self.size = size
    }

    public var body: some View {
        Group {
            if let image = Self.image(for: app) {
                image.resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: size * 0.8 * 0.225, style: .continuous)
                    .fill(color.gradient)
                    .overlay {
                        Image(systemName: app.symbol)
                            .font(.system(size: size * 0.34, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(size * 0.1)
                    .shadow(color: .black.opacity(0.3), radius: size * 0.03, y: size * 0.012)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var color: Color {
        switch app.tint {
        case .indigo: .indigo
        case .blue: .blue
        case .orange: .orange
        case .red: .red
        }
    }

    private static func image(for app: HugoApp) -> Image? {
        guard let url = app.iconURL else { return nil }
        #if os(macOS)
        return NSImage(contentsOf: url).map(Image.init(nsImage:))
        #else
        return UIImage(contentsOfFile: url.path).map(Image.init(uiImage:))
        #endif
    }
}
