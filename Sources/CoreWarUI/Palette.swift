/// Warrior palette per ui-spec §3.2: Apple dark-appearance system hues,
/// slots in load order; W1/W2 (orange/blue) form the colorblind-safe duel pair.
/// The core view is always dark regardless of system appearance (⚠︎OPEN U3).

import SwiftUI

public enum Palette {
    public static let coreBackground = Color(red: 0.110, green: 0.110, blue: 0.118) // #1C1C1E

    private static let slots: [Color] = [
        Color(red: 1.000, green: 0.624, blue: 0.039),  // W1 orange #FF9F0A
        Color(red: 0.310, green: 0.729, blue: 1.000),  // W2 blue   #4FBAFF
        // (Field-tuned via swatch comparison: the standard #0A84FF sank
        // under the settled-cell 55% dimming — blue carries the least
        // luminance of any hue, so it dims hardest. Liam picked this from
        // candidates rendered over the real core background. W7 moved to
        // mint to keep its distance from this.)
        Color(red: 0.188, green: 0.820, blue: 0.345),  // W3 green  #30D158
        Color(red: 0.749, green: 0.353, blue: 0.949),  // W4 purple #BF5AF2
        Color(red: 1.000, green: 0.839, blue: 0.039),  // W5 yellow #FFD60A
        Color(red: 1.000, green: 0.216, blue: 0.373),  // W6 red    #FF375F
        Color(red: 0.400, green: 0.831, blue: 0.812),  // W7 mint   #66D4CF
        // (Was Apple's dark cyan #64D2FF — too close to W2 once that
        // brightened to #4FBAFF. Mint keeps the brightness, rotates the
        // hue green-ward, and stays lighter/cooler than W3's green.)
        Color(red: 0.675, green: 0.557, blue: 0.408),  // W8 tan    #AC8E68
    ]

    public static func warrior(_ index: Int) -> Color {
        slots[index % slots.count]
    }

    private static let dashes: [[CGFloat]] = [
        [], [5, 3], [2, 2], [7, 2, 2, 2], [10, 4], [2, 5], [7, 2, 2, 2, 2, 2], [4, 2, 4, 5]
    ]

    static func processDash(_ index: Int) -> [CGFloat] {
        dashes[index % dashes.count]
    }

    public static let deathFlash = Color(red: 1.0, green: 0.271, blue: 0.227)  // #FF453A
}
