import Foundation

enum FriendMapStyle {
    static var hasToken: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "MBXAccessToken") as? String)?.hasPrefix("pk.") == true
    }
    static func json(dark: Bool) -> String {
        let land = dark ? "#202C38" : "#F3EDE1"
        let water = dark ? "#234860" : "#A4D7F0"
        let park = dark ? "#2D5048" : "#BDDBB8"
        let road = dark ? "#53626C" : "#FFFDF6"
        let text = dark ? "#D2DDE4" : "#727B7D"
        let layers: [[String: Any]] = [
            ["id":"land", "type":"background", "paint":["background-color":land]],
            ["id":"landuse", "type":"fill", "source":"streets", "source-layer":"landuse", "filter":["in",["get","class"],["literal",["park","wood","grass","pitch","national_park"]]], "paint":["fill-color":park,"fill-opacity":0.52]],
            ["id":"water", "type":"fill", "source":"streets", "source-layer":"water", "paint":["fill-color":water]],
            ["id":"streams", "type":"line", "source":"streets", "source-layer":"waterway", "paint":["line-color":water,"line-width":2]],
            ["id":"buildings", "type":"fill", "source":"streets", "source-layer":"building", "minzoom":14, "paint":["fill-color":dark ? "#34424B":"#DFD9CC","fill-opacity":0.65]],
            ["id":"roads", "type":"line", "source":"streets", "source-layer":"road", "layout":["line-cap":"round","line-join":"round"], "paint":["line-color":road,"line-width":["interpolate",["linear"],["zoom"],10,0.7,14,3,18,14]]],
            ["id":"places", "type":"symbol", "source":"streets", "source-layer":"place_label", "maxzoom":16, "layout":["text-field":["get","name"],"text-font":["DIN Pro Medium"],"text-size":["interpolate",["linear"],["zoom"],8,11,14,15],"text-max-width":8], "paint":["text-color":text,"text-halo-color":land,"text-halo-width":1.8]],
            ["id":"street-names", "type":"symbol", "source":"streets", "source-layer":"road", "minzoom":14, "layout":["symbol-placement":"line","text-field":["get","name"],"text-font":["DIN Pro Regular"],"text-size":10], "paint":["text-color":text,"text-halo-color":land,"text-halo-width":1.5]]
        ]
        let style: [String:Any] = ["version":8,"name":"Tribe · Soft Atlas","glyphs":"mapbox://fonts/mapbox/{fontstack}/{range}.pbf",
            "sources":["streets":["type":"vector","url":"mapbox://mapbox.mapbox-streets-v8"]],"layers":layers]
        return String(data: try! JSONSerialization.data(withJSONObject: style, options: [.sortedKeys]), encoding: .utf8)!
    }
}
