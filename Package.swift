// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RouletteBenchmark",
    platforms: [.macOS(.v15), .iOS(.v18)],
    // the iPad app (ios/project.yml) builds the same app sources on these
    products: [.library(name: "CasinoCore", targets: ["RouletteCore", "BlackjackCore", "SlotCore", "CrapsCore", "BaccaratCore", "VideoPokerCore",
                                                      "ThreeCardCore", "SicBoCore", "BigSixCore", "VideoSlotCore", "KenoCore", "PokerCore"])],
    targets: [
        // Rules + ball physics. No rendering: testable on its own.
        .target(name: "RouletteCore", swiftSettings: [.unsafeFlags(["-Ounchecked"])]),
        // Blackjack rules: shoe, hands, round state machine. No rendering.
        .target(name: "BlackjackCore"),
        // Mechanical three-reel slot: reel strips, paytable, exact return. No rendering.
        .target(name: "SlotCore"),
        // Craps: bets, the point, come bets travelling, odds, payouts. No rendering.
        .target(name: "CrapsCore"),
        // Punto banco baccarat: 8-deck shoe, the tableau, commission. Uses BlackjackCore's Card.
        .target(name: "BaccaratCore", dependencies: ["BlackjackCore"]),
        // Jacks or Better video poker: hand evaluation, the 9/6 pay table, hold and draw.
        .target(name: "VideoPokerCore", dependencies: ["BlackjackCore"]),
        // Three Card Poker: ante/play, pair plus, ante bonus, dealer qualifies with queen high.
        .target(name: "ThreeCardCore", dependencies: ["BlackjackCore"]),
        // Sic Bo: three dice, the Macau pay table.
        .target(name: "SicBoCore"),
        // Big Six money wheel: 54 segments.
        .target(name: "BigSixCore"),
        // Five-reel video slot: strips, 20 lines, wild, scatter, free spins.
        .target(name: "VideoSlotCore"),
        // Video keno: 80 numbers, 20 drawn, up to 10 spots.
        .target(name: "KenoCore"),
        // Poker hands (best five of seven) and the house poker games: Ultimate Texas Hold'em,
        // Caribbean Stud, Let It Ride; plus the Texas Hold'em room.
        .target(name: "PokerCore", dependencies: ["BlackjackCore"]),
        // Metal renderer + app shell.
        .executableTarget(name: "RouletteApp", dependencies: ["RouletteCore", "BlackjackCore", "SlotCore", "CrapsCore",
                                                             "BaccaratCore", "VideoPokerCore", "ThreeCardCore", "SicBoCore", "BigSixCore", "VideoSlotCore", "KenoCore", "PokerCore"]),
        .testTarget(name: "RouletteCoreTests", dependencies: ["RouletteCore"]),
        .testTarget(name: "BlackjackCoreTests", dependencies: ["BlackjackCore"]),
        .testTarget(name: "SlotCoreTests", dependencies: ["SlotCore"]),
        .testTarget(name: "CrapsCoreTests", dependencies: ["CrapsCore"]),
        .testTarget(name: "BaccaratCoreTests", dependencies: ["BaccaratCore"]),
        .testTarget(name: "VideoPokerCoreTests", dependencies: ["VideoPokerCore"]),
        .testTarget(name: "ThreeCardCoreTests", dependencies: ["ThreeCardCore"]),
        .testTarget(name: "SicBoCoreTests", dependencies: ["SicBoCore"]),
        .testTarget(name: "BigSixCoreTests", dependencies: ["BigSixCore"]),
        .testTarget(name: "VideoSlotCoreTests", dependencies: ["VideoSlotCore"]),
        .testTarget(name: "KenoCoreTests", dependencies: ["KenoCore"]),
        .testTarget(name: "PokerCoreTests", dependencies: ["PokerCore", "BlackjackCore"]),
    ]
)
