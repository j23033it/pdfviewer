public enum PageNavigationMath {
    public static func number(_ index: Int) -> Int { max(0, index) + 1 }
    public static func index(_ number: Int, count: Int) -> Int {
        min(max(1, count), max(1, number)) - 1
    }

    public static func slider(_ index: Int, count: Int) -> Double {
        let last = Double(max(1, count) - 1)
        return min(last, max(0, Double(index)))
    }

    public static func page(_ slider: Double, count: Int) -> Int {
        let last = Double(max(1, count) - 1)
        return Int(min(last, max(0, slider.rounded())))
    }

    public static func twoUp(_ mode: PageSpreadMode, pad: Bool, width: Double, height: Double) -> Bool {
        mode == .twoUp && pad && width > height
    }
}
