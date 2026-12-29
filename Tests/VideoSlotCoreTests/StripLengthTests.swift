import Testing
@testable import VideoSlotCore

/// The app prints each game's reels as one picture, 236 px a stop; a GPU texture is at most 16384 px tall, so a
/// longer strip crashes the app the moment its machine comes into view.
@Suite struct StripLengthTests {
    @Test(arguments: VideoSlotGame.all.map(\.id))
    func stripFitsOneTexture(_ id: String) {
        let g = VideoSlotGame.all.first { $0.id == id }!
        let longest = g.strips.map(\.count).max()!
        #expect(longest * 236 <= 16384, "\(id): \(longest) stops")
    }
}
