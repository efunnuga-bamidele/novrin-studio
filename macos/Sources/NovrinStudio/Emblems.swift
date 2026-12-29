import NovrinUI

extension Palette { static let studio = Palette(main: 0xB5456B, deep: 0x5A1F55, dark: 0x200B28, bright: 0xFFC2A8) }

extension Emblem {
    /// A picture whose hill and sun stand out from a sheet of small squares: something cut out of its background.
    static let studio = Emblem(light: 0xFFD2BD, middle: 0xB5456B, dark: 0x4A1846, body: square, marks: [
        .init("M60 60h24v24H60ZM108 60h24v24h-24ZM156 60h24v24h-24ZM84 84h24v24H84ZM60 108h24v24H60ZM156 108h24v24h-24ZM132 84h24v24h-24Z", opacity: 0.28),
        .init("M56 176L98 118a10 10 0 0 1 16 0l20 27 12-14a10 10 0 0 1 15 0l27 35a8 8 0 0 1-6 14H62a4 4 0 0 1-6-4Z"),
        .init("M160 68a17 17 0 1 1 0 34 17 17 0 1 1 0-34Z"),
    ])
}
