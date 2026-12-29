public enum PageNavigationMath {
    public static func number(_ index: Int) -> Int { max(0, index) + 1 }
    public static func index(_ number: Int, count: Int) -> Int {
        min(max(1, count), max(1, number)) - 1
    }

    public static func slider(_ index: Int, count: Int, rtl: Bool) -> Double {
        let last = Double(max(1, count) - 1)
        let value = min(last, max(0, Double(index)))
        return rtl ? last - value : value
    }

    public static func page(_ slider: Double, count: Int, rtl: Bool) -> Int {
        let last = Double(max(1, count) - 1)
        let value = min(last, max(0, slider.rounded()))
        return Int(rtl ? last - value : value)
    }

    public static func twoUp(_ mode: PageSpreadMode, pad: Bool, width: Double, height: Double) -> Bool {
        mode == .twoUp && pad && width > height
    }
}
