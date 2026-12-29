import Foundation

/// The machines. Every return below is exact from the strips (`exactReturn`, checked by the tests);
/// hit frequencies come from ten-million-spin simulations.
extension VideoSlotGame {
    /// All the machines, in floor order.
    public static let all: [VideoSlotGame] = [midnight, emperor, pharaoh, klondike, jewels, deepwater, orchard]

    /// The ten shapes used by the ten-line machines: the three rows, the Vs, the steps and the bumps.
    private static let tenLines = Array(VideoSlot.paylines.prefix(10))
    /// The 20 lines plus five wide zig-zags.
    private static let twentyFiveLines = VideoSlot.paylines + [
        [2, 0, 2, 0, 2], [1, 0, 2, 0, 1], [1, 2, 0, 2, 1], [0, 2, 2, 2, 0], [2, 0, 0, 0, 2],
    ]

    private static func named(_ wild: String, _ scatter: String, _ high: [String]) -> [VSymbol: String] {
        var n: [VSymbol: String] = [.wild: wild, .scatter: scatter, .ace: "A", .king: "K", .queen: "Q", .jack: "J", .ten: "10"]
        for (s, name) in zip(VSymbol.high, high) { n[s] = name }
        return n
    }

    /// "Midnight Sevens": the original machine (`VideoSlot`), 20 lines. 3 / 4 / 5 moons award
    /// 8 / 12 / 15 free spins, all wins tripled.
    /// Return 82.12 % base, 95.08 % with free spins (1 in 164 spins); hit frequency 37 %.
    public static let midnight = VideoSlotGame(
        id: "midnight", title: "Midnight Sevens",
        strips: VideoSlot.strips, paylines: VideoSlot.paylines, paytable: VideoSlot.paytable,
        scatterPays: VideoSlot.scatterPays, freeSpinAwards: VideoSlot.freeSpinAwards, freeSpinMultiplier: VideoSlot.freeSpinMultiplier,
        names: named("Star", "Moon", ["Red 7", "Triple Bar", "Bell", "Cherry", "Horseshoe"]),
        feature: "Three moons start free spins with every win tripled.")

    /// "Coupe Rouge": a road rally of the fifties, 25 lines. Every picture symbol is printed in one stack of three or four, and
    /// the wild stacks two high on reels 2 and 4 and three high on reel 3, so wins come seldom and
    /// then on many lines at once. 3 / 4 / 5 flags award 10 / 15 / 20 free spins, all wins doubled.
    /// Return 72.70 % base, 94.89 % with free spins (1 in 78 spins); hit frequency 22 %.
    public static let emperor = VideoSlotGame(
        id: "emperor", title: "Coupe Rouge",
        strips: [
            [.scatter, .jack, .ace, .ingot, .ingot, .ingot, .queen, .jack, .ten, .koi, .koi, .koi, .koi, .ace, .king, .queen,
             .ten, .wild, .king, .queen, .jack, .ten, .lotus, .lotus, .lotus, .lotus, .king, .ace, .queen, .ten, .jack, .jade,
             .jade, .jade, .king, .ace, .ruby, .ruby, .ruby, .ruby],
            [.king, .ingot, .ingot, .ingot, .queen, .ace, .koi, .koi, .koi, .koi, .scatter, .ten, .jack, .king, .queen, .lotus,
             .lotus, .lotus, .lotus, .jack, .ace, .ten, .wild, .wild, .queen, .jade, .jade, .jade, .ace, .king, .scatter, .jack,
             .queen, .ten, .ruby, .ruby, .ruby, .king, .ace, .ten, .jack],
            [.ten, .queen, .ruby, .ruby, .ruby, .scatter, .ace, .queen, .ten, .jack, .king, .wild, .wild, .wild, .ace, .koi,
             .koi, .koi, .koi, .queen, .king, .ten, .ace, .jack, .scatter, .jade, .jade, .jade, .king, .ace, .lotus, .lotus,
             .lotus, .lotus, .jack, .ten, .queen, .ingot, .ingot, .ingot, .king],
            [.queen, .lotus, .lotus, .lotus, .ruby, .ruby, .ruby, .ruby, .ten, .king, .jack, .ingot, .ingot, .ingot, .ten, .queen,
             .wild, .wild, .ace, .king, .scatter, .ten, .jade, .jade, .jade, .ace, .jack, .king, .queen, .koi, .koi, .koi,
             .koi, .ace, .scatter, .jack, .queen, .ten, .king, .ace, .jack],
            [.king, .jack, .ace, .queen, .wild, .jade, .jade, .jade, .king, .ten, .queen, .scatter, .ace, .jack, .ten, .queen,
             .lotus, .lotus, .lotus, .lotus, .king, .koi, .koi, .koi, .koi, .ten, .jack, .ace, .king, .ten, .ruby, .ruby,
             .ruby, .ruby, .ingot, .ingot, .ingot, .jack, .ace, .queen],
        ],
        paylines: twentyFiveLines,
        paytable: [.wild: [100, 500, 2000],
                   .ingot: [60, 250, 1000], .jade: [45, 150, 600], .ruby: [30, 100, 300], .lotus: [20, 75, 250], .koi: [20, 60, 200],
                   .ace: [10, 25, 100], .king: [10, 25, 100], .queen: [5, 15, 75], .jack: [5, 15, 75], .ten: [5, 15, 75]],
        scatterPays: [2, 10, 50], freeSpinAwards: [10, 15, 20], freeSpinMultiplier: 2,
        names: named("Trophy", "Flag", ["Racing car", "Headlamp", "Goggles", "Stopwatch", "Steering wheel"]),
        feature: "Picture symbols come in tall stacks that can fill whole reels.")

    /// "Valley of Kings": 20 lines, wilds on reels 2, 3 and 4 only. In free spins a wild anywhere on
    /// its reel spreads over all three rows. 3 / 4 / 5 pyramids award 10 / 12 / 15 free spins, wins
    /// not multiplied. The wild has no win of its own.
    /// Return 63.36 % base, 95.16 % with free spins (1 in 82 spins); hit frequency 31 %.
    public static let pharaoh = VideoSlotGame(
        id: "pharaoh", title: "Valley of Kings",
        strips: [
            [.ace, .koi, .ten, .queen, .king, .lotus, .ten, .scatter, .jack, .ace, .ten, .queen, .ruby, .jade, .king, .queen,
             .koi, .jade, .lotus, .ten, .king, .ingot, .queen, .ace, .king, .koi, .ruby, .ace, .lotus, .koi, .jack, .ruby,
             .scatter, .jade, .ingot, .jack],
            [.ruby, .queen, .king, .scatter, .ten, .koi, .ace, .jack, .queen, .lotus, .ace, .wild, .koi, .king, .lotus, .ten,
             .jack, .queen, .king, .ace, .koi, .ingot, .jack, .king, .ruby, .ten, .lotus, .jade, .ruby, .ace, .ten, .jack,
             .queen, .jade, .ingot, .wild],
            [.jack, .ruby, .queen, .koi, .lotus, .ruby, .ten, .ingot, .king, .ruby, .queen, .scatter, .koi, .ace, .ten, .wild,
             .lotus, .ace, .king, .jack, .queen, .ten, .jade, .jack, .king, .ten, .ace, .queen, .jack, .wild, .jade, .lotus,
             .ingot, .koi, .ace, .king],
            [.ace, .ten, .koi, .ingot, .king, .ruby, .ten, .ace, .queen, .king, .jack, .jade, .wild, .koi, .king, .lotus,
             .jade, .ace, .wild, .jack, .lotus, .queen, .ten, .ruby, .jack, .ingot, .queen, .ace, .jack, .ruby, .lotus, .ten,
             .king, .scatter, .koi, .queen],
            [.koi, .queen, .ruby, .jade, .lotus, .koi, .ace, .king, .ten, .queen, .ruby, .jack, .koi, .king, .jade, .queen,
             .jack, .ingot, .ace, .queen, .ten, .lotus, .king, .koi, .jack, .jade, .ace, .ruby, .jack, .scatter, .lotus, .ace,
             .ten, .ingot, .king, .scatter],
        ],
        paylines: VideoSlot.paylines,
        paytable: [.ingot: [75, 300, 1500], .jade: [60, 200, 750], .ruby: [40, 120, 400], .lotus: [30, 100, 300], .koi: [25, 75, 250],
                   .ace: [10, 50, 150], .king: [10, 50, 150], .queen: [10, 40, 125], .jack: [5, 25, 100], .ten: [5, 25, 100]],
        scatterPays: [2, 10, 50], freeSpinAwards: [10, 12, 15], freeSpinMultiplier: 1, expandingWilds: true,
        names: named("Eye of Horus", "Pyramid", ["Winged scarab", "Ankh", "Canopic jar", "Collar", "Crook and flail"]),
        feature: "In free spins an Eye of Horus spreads to fill its whole reel.")

    /// "Klondike": 20 lines. The royals pay only for four or five, so most spins pay nothing, but any
    /// symbol win helped by a nugget (wild) is doubled and the picture symbols pay high.
    /// 3 / 4 / 5 claims award 10 / 15 / 25 free spins, all wins tripled on top of the doubling.
    /// Return 83.02 % base, 94.62 % with free spins (1 in 230 spins); hit frequency 14 %.
    public static let klondike = VideoSlotGame(
        id: "klondike", title: "Klondike",
        strips: [
            [.king, .jack, .ten, .koi, .king, .jack, .ten, .queen, .ace, .jack, .wild, .ten, .ruby, .queen, .koi, .jade,
             .ruby, .jack, .ace, .ten, .lotus, .king, .queen, .ruby, .koi, .jack, .lotus, .ace, .ten, .queen, .lotus, .king,
             .ingot, .ace, .queen, .koi, .jade, .scatter],
            [.ace, .queen, .king, .jack, .ten, .ace, .king, .ruby, .koi, .jack, .ace, .ten, .scatter, .lotus, .king, .koi,
             .ace, .queen, .jade, .ten, .koi, .ingot, .queen, .ruby, .jade, .lotus, .jack, .ten, .ace, .lotus, .queen, .ingot,
             .wild, .ruby, .ten, .jack, .king, .koi],
            [.wild, .jack, .queen, .jade, .king, .lotus, .jack, .ace, .king, .queen, .ruby, .ten, .lotus, .jade, .king, .jack,
             .koi, .ace, .ruby, .jack, .scatter, .lotus, .ingot, .jack, .queen, .ten, .lotus, .ace, .wild, .ten, .king, .ruby,
             .koi, .ten, .queen, .king, .koi, .ace],
            [.ruby, .jack, .lotus, .koi, .ace, .ten, .king, .queen, .jade, .ten, .ace, .jack, .lotus, .koi, .king, .ruby,
             .ace, .jack, .ten, .king, .lotus, .ace, .ingot, .queen, .king, .ten, .scatter, .queen, .ruby, .ingot, .koi, .queen,
             .ace, .jade, .jack, .queen, .ten, .wild],
            [.ace, .queen, .ten, .ruby, .jade, .ace, .ten, .queen, .jack, .lotus, .ace, .ten, .wild, .koi, .jack, .king,
             .ruby, .ace, .lotus, .koi, .ruby, .jade, .king, .queen, .jack, .scatter, .ten, .ingot, .ace, .king, .queen, .lotus,
             .jack, .king, .koi, .ten, .jack, .king],
        ],
        paylines: VideoSlot.paylines,
        paytable: [.wild: [200, 1000, 5000],
                   .ingot: [100, 600, 2500], .jade: [60, 250, 1500], .ruby: [40, 150, 750], .lotus: [25, 125, 500], .koi: [20, 100, 400],
                   .ace: [0, 50, 250], .king: [0, 50, 200], .queen: [0, 40, 150], .jack: [0, 30, 150], .ten: [0, 30, 150]],
        scatterPays: [3, 15, 100], freeSpinAwards: [10, 15, 25], freeSpinMultiplier: 3, wildMultiplier: 2,
        names: named("Gold nugget", "Dynamite", ["Gold pan", "Lantern", "Pick and shovel", "Mine cart", "Pocket watch"]),
        feature: "Few wins and large ones: a gold nugget doubles any win it completes.")

    /// "Crown Jewels": 10 lines, each paid from the left and from the right (five of a kind once).
    /// Five gems only, no royals; the crown (wild) sits on reel 3 alone, where it serves both
    /// directions, and has no win of its own. 3 / 4 / 5 seals award 8 / 10 / 15 free spins, all wins doubled.
    /// Return 83.25 % base, 94.96 % with free spins (1 in 124 spins); hit frequency 47 %.
    public static let jewels = VideoSlotGame(
        id: "jewels", title: "Crown Jewels",
        strips: [
            [.lotus, .koi, .ruby, .koi, .lotus, .ingot, .ruby, .koi, .lotus, .koi, .ruby, .koi, .lotus, .jade, .koi, .lotus,
             .ruby, .jade, .koi, .lotus, .ruby, .koi, .jade, .lotus, .ruby, .koi, .ingot, .lotus, .ruby, .koi, .scatter],
            [.jade, .ingot, .koi, .jade, .ingot, .ruby, .jade, .ingot, .jade, .koi, .ingot, .jade, .ruby, .ingot, .jade, .ingot,
             .scatter, .jade, .ingot, .lotus, .jade, .ingot, .ruby, .jade, .ingot, .lotus, .jade, .ingot, .jade, .lotus],
            [.ruby, .jade, .koi, .ingot, .lotus, .ruby, .koi, .jade, .scatter, .lotus, .ruby, .koi, .ingot, .lotus, .ruby, .koi,
             .ingot, .lotus, .ruby, .koi, .jade, .lotus, .ruby, .koi, .wild, .lotus, .ruby, .jade, .wild, .koi, .lotus],
            [.lotus, .ingot, .jade, .scatter, .ingot, .jade, .lotus, .ingot, .jade, .ruby, .ingot, .jade, .ingot, .koi, .jade, .ingot,
             .lotus, .jade, .ingot, .jade, .ruby, .jade, .ingot, .jade, .koi, .ingot, .jade, .ruby, .ingot, .jade],
            [.lotus, .ruby, .koi, .ingot, .lotus, .koi, .ruby, .lotus, .koi, .jade, .ruby, .koi, .lotus, .ruby, .koi, .lotus,
             .ingot, .koi, .lotus, .ruby, .jade, .koi, .lotus, .ruby, .koi, .scatter, .lotus, .koi, .ruby, .jade, .koi],
        ],
        paylines: tenLines,
        paytable: [.ingot: [20, 50, 500], .jade: [10, 25, 200], .ruby: [8, 25, 125], .lotus: [6, 15, 75], .koi: [5, 15, 60]],
        scatterPays: [2, 10, 50], freeSpinAwards: [8, 10, 15], freeSpinMultiplier: 2, paysBothWays: true,
        names: [.wild: "Crown", .scatter: "Orb", .ingot: "Diamond", .jade: "Ruby", .ruby: "Emerald", .lotus: "Sapphire", .koi: "Amethyst"],
        feature: "Every line pays from the left and from the right.")

    /// "Deep Water": 25 lines, three wilds on each middle reel, small pays that land on half the
    /// spins. 3 / 4 / 5 pearls award 6 / 9 / 12 free spins, all wins doubled; during free spins even
    /// two pearls add 2 more (3 / 4 / 5 add 6 / 9 / 12). There are no tens.
    /// Return 70.86 % base, 95.16 % with free spins (1 in 55 spins); hit frequency 50 %.
    public static let deepwater = VideoSlotGame(
        id: "deepwater", title: "Deep Water",
        strips: [
            [.jade, .jack, .lotus, .king, .ace, .queen, .jack, .ingot, .lotus, .queen, .jade, .scatter, .koi, .king, .ace, .queen,
             .koi, .jade, .lotus, .jack, .ruby, .king, .queen, .ace, .ruby, .jack, .queen, .ace, .wild, .lotus, .ruby, .koi,
             .ingot, .jack, .king, .koi],
            [.jade, .king, .ace, .wild, .jack, .lotus, .koi, .queen, .king, .ruby, .wild, .ingot, .lotus, .ace, .ruby, .jack,
             .queen, .king, .ace, .koi, .lotus, .scatter, .queen, .ace, .jade, .jack, .ruby, .ingot, .jade, .koi, .wild, .queen,
             .king, .jack, .scatter, .koi],
            [.queen, .jade, .wild, .scatter, .king, .jade, .jack, .scatter, .ace, .jade, .lotus, .king, .koi, .queen, .lotus, .wild,
             .ruby, .king, .ace, .queen, .ruby, .jack, .ingot, .queen, .ace, .jack, .koi, .king, .lotus, .wild, .ingot, .ruby,
             .jack, .lotus, .koi, .ace],
            [.koi, .jack, .lotus, .scatter, .ace, .jade, .jack, .koi, .king, .ace, .queen, .ingot, .wild, .lotus, .ace, .ruby,
             .ingot, .koi, .wild, .queen, .ruby, .king, .jack, .jade, .queen, .scatter, .king, .koi, .queen, .jade, .ruby, .jack,
             .ace, .wild, .lotus, .king],
            [.koi, .queen, .king, .jade, .lotus, .koi, .jack, .queen, .ace, .king, .koi, .jack, .lotus, .ruby, .jade, .king,
             .lotus, .ingot, .ace, .queen, .jack, .lotus, .king, .ruby, .queen, .jade, .ace, .ruby, .jack, .wild, .queen, .koi,
             .ace, .ingot, .jack, .scatter],
        ],
        paylines: twentyFiveLines,
        paytable: [.wild: [50, 150, 500],
                   .ingot: [40, 100, 300], .jade: [30, 60, 200], .ruby: [20, 50, 150], .lotus: [15, 40, 120], .koi: [15, 40, 100],
                   .ace: [10, 20, 60], .king: [10, 20, 60], .queen: [5, 15, 50], .jack: [5, 15, 50]],
        scatterPays: [1, 5, 25], freeSpinAwards: [6, 9, 12], retriggerAwards: [2, 6, 9, 12], freeSpinMultiplier: 2,
        names: named("Pearl", "Ship's wheel", ["Diving helmet", "Compass", "Anchor", "Spyglass", "Starfish"]),
        feature: "Small wins come often, and during free spins just two wheels add two more.")

    /// "Old Orchard": 10 lines, fruit only, no royals and no free spins. Two bells on every reel;
    /// 3 / 4 / 5 anywhere pay 2 / 10 / 50 × the total bet, and that is the whole bonus.
    /// Return 95.20 %, all of it in the one game; hit frequency 42 %.
    public static let orchard = VideoSlotGame(
        id: "orchard", title: "Old Orchard",
        strips: [
            [.koi, .lotus, .ingot, .koi, .ruby, .lotus, .koi, .wild, .scatter, .lotus, .koi, .ruby, .scatter, .lotus, .koi, .ruby,
             .koi, .lotus, .jade, .koi, .lotus, .ingot, .koi, .ruby, .lotus, .jade, .koi, .ruby, .lotus, .koi, .jade],
            [.jade, .ruby, .ingot, .koi, .jade, .ruby, .lotus, .ingot, .jade, .ruby, .scatter, .koi, .jade, .ingot, .scatter, .jade,
             .ruby, .ingot, .lotus, .jade, .ruby, .wild, .jade, .ingot, .ruby, .lotus, .jade, .koi, .ingot, .lotus],
            [.koi, .ruby, .lotus, .jade, .koi, .scatter, .lotus, .ruby, .koi, .jade, .lotus, .wild, .ruby, .koi, .lotus, .ingot,
             .ruby, .koi, .lotus, .jade, .ruby, .scatter, .koi, .lotus, .ingot, .jade, .koi, .lotus, .ruby, .ingot, .jade],
            [.ingot, .wild, .lotus, .koi, .ruby, .jade, .ingot, .lotus, .ruby, .jade, .koi, .ingot, .lotus, .jade, .koi, .ingot,
             .ruby, .scatter, .lotus, .jade, .ingot, .koi, .lotus, .ruby, .jade, .scatter, .lotus, .koi, .jade, .ruby],
            [.koi, .ruby, .jade, .scatter, .koi, .lotus, .ruby, .jade, .koi, .wild, .lotus, .ingot, .koi, .scatter, .lotus, .ruby,
             .koi, .jade, .lotus, .ruby, .koi, .ingot, .lotus, .koi, .ruby, .ingot, .lotus, .koi, .ruby, .jade, .lotus],
        ],
        paylines: tenLines,
        paytable: [.wild: [100, 400, 2000],
                   .ingot: [25, 100, 500], .jade: [15, 50, 200], .ruby: [10, 25, 100], .lotus: [5, 20, 75], .koi: [5, 15, 40]],
        scatterPays: [2, 10, 50], freeSpinAwards: [0, 0, 0], freeSpinMultiplier: 1,
        names: [.wild: "Star", .scatter: "Bell", .ingot: "Seven", .jade: "Melon", .ruby: "Grapes", .lotus: "Lemon", .koi: "Cherries"],
        feature: "A plain fruit machine: no free spins, and bells pay anywhere.")
}
