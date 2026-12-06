import Foundation
import SwiftUI

/// The four leather books. Raw values match the resource folder names.
public enum BookVariant: String, CaseIterable, Identifiable, Sendable {
    case oxbloodPebbled = "oxblood_pebbled"
    case cognacFullGrain = "cognac_fullgrain"
    case forestSaffiano = "forest_saffiano"
    case navyCroc = "navy_croc"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .oxbloodPebbled: "Oxblood Pebbled"
        case .cognacFullGrain: "Cognac Full-Grain"
        case .forestSaffiano: "Forest Saffiano"
        case .navyCroc: "Midnight Croc"
        }
    }

    /// The finish each book was designed around (any style works on any book).
    public var defaultStyle: EngravingStyle {
        switch self {
        case .oxbloodPebbled, .forestSaffiano: .gold
        case .cognacFullGrain: .blind
        case .navyCroc: .silver
        }
    }

    /// Swatch colour for pickers.
    public var swatch: Color {
        switch self {
        case .oxbloodPebbled: Color(red: 0.31, green: 0.08, blue: 0.09)
        case .cognacFullGrain: Color(red: 0.43, green: 0.23, blue: 0.11)
        case .forestSaffiano: Color(red: 0.12, green: 0.23, blue: 0.16)
        case .navyCroc: Color(red: 0.09, green: 0.13, blue: 0.23)
        }
    }

    var folder: String { "Books/\(rawValue)" }

    func url(_ name: String, _ ext: String) -> URL? {
        Bundle.module.url(forResource: name, withExtension: ext, subdirectory: folder)
    }
}

/// How the name is stamped into the leather.
public enum EngravingStyle: String, CaseIterable, Identifiable, Sendable {
    case gold, silver, blind
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gold: "Gold foil"
        case .silver: "Silver foil"
        case .blind: "Blind deboss"
        }
    }

    /// Mirrors STYLES in scripts/engrave.py.
    var params: EngraveParams {
        switch self {
        case .gold: EngraveParams(foil: 1, colorLinear: srgbHexToLinear(0xD8AB50), darken: 0.70, gloss: 0.62)
        case .silver: EngraveParams(foil: 1, colorLinear: srgbHexToLinear(0xCFD3D9), darken: 0.70, gloss: 0.62)
        case .blind: EngraveParams(foil: 0, colorLinear: .zero, darken: 0.60, gloss: 0.55)
        }
    }
}

extension BookSpec {
    public static func load() throws -> BookSpec {
        guard let url = Bundle.module.url(forResource: "BookSpec", withExtension: "json", subdirectory: "Shared") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(BookSpec.self, from: Data(contentsOf: url))
    }
}
