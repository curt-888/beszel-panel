import Foundation

@main struct PaletteCheck {
    static func main() throws {
        let custom = MetricPalette(low: RGB(red: 1, green: 2, blue: 3),
            middle: RGB(red: 80, green: 90, blue: 100), high: RGB(red: 160, green: 170, blue: 180))
        for palette in [MetricPalette.standard, custom] {
            for n in [0.0, 19.99, 20] { precondition(palette.rgb(for: n) == palette.low) }
            for n in [20.0001, 40, 60] { precondition(palette.rgb(for: n) == palette.middle) }
            for n in [60.0001, 100] { precondition(palette.rgb(for: n) == palette.high) }
            precondition(palette.rgb(for: nil) == nil && palette.rgb(for: .nan) == nil)
        }
        precondition(percent(20.1) == ">20%" && percent(60.1) == ">60%")
        let saved = try JSONEncoder().encode(Summary(palette: custom))
        let restored = try JSONDecoder().decode(Summary.self, from: saved)
        precondition(restored.selecting("test").palette == custom)
        let legacy = try JSONDecoder().decode(Summary.self, from: Data(#"{"hubs":0,"total":0,"failed":0,"online":0,"offline":0}"#.utf8))
        precondition((legacy.palette ?? .standard) == .standard)
        print("通过：阈值边界、无读数、自选颜色、快照传递和旧版兼容。")
    }
}
