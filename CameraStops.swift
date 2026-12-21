import Foundation

struct CameraStop: Equatable {
    var value: Double
    var isFullStop: Bool
}

struct WhiteBalancePreset: Equatable {
    var name: String
    var kelvin: Int
    var symbol: String
}

// The values the manual dials can land on. Everything snaps to real camera stops.
enum CameraStops {
    // Standard 1/3-stop shutter speeds in seconds, fastest first.
    // Every third entry, counting from the first, is a full stop (1/8000, 1/4000 ... 1/60, 1/30 ... 1s).
    static let shutterSeries: [Double] = {
        let denominators: [Double] = [8000, 6400, 5000, 4000, 3200, 2500, 2000, 1600, 1250, 1000,
                                      800, 640, 500, 400, 320, 250, 200, 160, 125, 100,
                                      80, 60, 50, 40, 30, 25, 20, 15, 13, 10,
                                      8, 6, 5, 4]
        return denominators.map { 1 / $0 } + [0.3, 0.4, 0.5, 0.6, 0.8, 1]
    }()

    // Standard 1/3-stop ISO values. Every third entry is a full stop (25, 50, 100 ... 3200, 6400, 12800).
    static let isoSeries: [Double] = [25, 32, 40, 50, 64, 80, 100, 125, 160, 200,
                                      250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000,
                                      2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800]

    static let kelvinRange = 2000...10000
    static let kelvinStep = 100
    static let tintRange = -150...150
    static let tintStep = 5
    static let focusSteps = 100

    static let presets: [WhiteBalancePreset] = [
        WhiteBalancePreset(name: "Tungsten", kelvin: 3200, symbol: "lightbulb"),
        WhiteBalancePreset(name: "Daylight", kelvin: 5500, symbol: "sun.max"),
        WhiteBalancePreset(name: "Cloudy", kelvin: 6500, symbol: "cloud"),
        WhiteBalancePreset(name: "Shade", kelvin: 7500, symbol: "building.2")
    ]

    static let kelvinValues: [Int] = Array(stride(from: kelvinRange.lowerBound, through: kelvinRange.upperBound, by: kelvinStep))
    static let tintValues: [Int] = Array(stride(from: tintRange.lowerBound, through: tintRange.upperBound, by: tintStep))

    // MARK: - Limits of the active camera format

    static func shutterStops(shortest: Double, longest: Double) -> [CameraStop] {
        stops(from: shutterSeries, low: shortest, high: longest)
    }

    static func isoStops(lowest: Double, highest: Double) -> [CameraStop] {
        stops(from: isoSeries, low: lowest, high: highest)
    }

    // Keeps the stops inside the camera's range. Reported limits rarely sit exactly on a stop,
    // so a 1% margin keeps e.g. ISO 50 when the format reports 50.4; the camera clamps the rest.
    private static func stops(from series: [Double], low: Double, high: Double) -> [CameraStop] {
        let all = series.enumerated().map { CameraStop(value: $0.element, isFullStop: $0.offset % 3 == 0) }
        guard low > 0, high >= low else { return all }
        let inside = all.filter { $0.value >= low * 0.99 && $0.value <= high * 1.01 }
        if !inside.isEmpty { return inside }
        return [all[nearestIndex(to: low, in: all.map(\.value))]]
    }

    // Nearest in stops (by ratio), not by raw difference, so it matches how exposure actually changes.
    static func nearestIndex(to value: Double, in values: [Double]) -> Int {
        guard !values.isEmpty else { return 0 }
        guard value > 0 else { return 0 }
        var best = 0
        var bestDistance = Double.infinity
        for (i, candidate) in values.enumerated() where candidate > 0 {
            let distance = abs(log(value / candidate))
            if distance < bestDistance {
                bestDistance = distance
                best = i
            }
        }
        return best
    }

    static func nearest(_ value: Double, in values: [Double]) -> Double {
        values.isEmpty ? value : values[nearestIndex(to: value, in: values)]
    }

    static func nearestKelvinIndex(_ kelvin: Double) -> Int {
        let clamped = min(max(kelvin, Double(kelvinRange.lowerBound)), Double(kelvinRange.upperBound))
        return Int(((clamped - Double(kelvinRange.lowerBound)) / Double(kelvinStep)).rounded())
    }

    static func nearestTintIndex(_ tint: Double) -> Int {
        let clamped = min(max(tint, Double(tintRange.lowerBound)), Double(tintRange.upperBound))
        return Int(((clamped - Double(tintRange.lowerBound)) / Double(tintStep)).rounded())
    }

    static func preset(at kelvin: Int) -> WhiteBalancePreset? {
        presets.first { $0.kelvin == kelvin }
    }

    // MARK: - Text

    static func shutterText(_ seconds: Double) -> String {
        guard seconds > 0 else { return "--" }
        if seconds >= 0.95 { return "\(Int(seconds.rounded()))s" }
        if seconds >= 0.28 { return String(format: "%.1fs", seconds) }
        return "1/\(Int((1 / seconds).rounded()))"
    }

    // What auto exposure is doing, rounded to the nearest standard stop the way cameras display it.
    static func displayShutter(_ seconds: Double) -> String {
        guard seconds > 0 else { return "--" }
        guard let fastest = shutterSeries.first, seconds > fastest * 0.9 else { return shutterText(seconds) }
        return shutterText(nearest(seconds, in: shutterSeries))
    }

    static func isoText(_ iso: Double) -> String {
        guard iso > 0 else { return "--" }
        return "\(Int(iso.rounded()))"
    }

    static func displayISO(_ iso: Double) -> String {
        guard iso > 0 else { return "--" }
        guard let lowest = isoSeries.first, let highest = isoSeries.last,
              iso >= lowest * 0.9, iso <= highest * 1.1 else { return isoText(iso) }
        return isoText(nearest(iso, in: isoSeries))
    }

    static func kelvinText(_ kelvin: Int) -> String {
        "\(kelvin)K"
    }

    static func tintText(_ tint: Int) -> String {
        if tint == 0 { return "0" }
        return tint < 0 ? "G\(-tint)" : "M\(tint)"
    }
}
