import Foundation

/// A place Omiya walks through. For now these are Japan's 47 prefectures (2026-11-28 利用者の指定).
public struct Stage: Equatable, Sendable {
    /// JIS X 0401 prefecture code.
    public let code: Int
    public let name: String
    /// Area in km².
    public let area: Double

    /// The map is shrunk by the same ratio everywhere, so a stage's length is the square root of its
    /// area at this scale (1/16, 2026-12-02 利用者の指定 after measuring about 5 km of typing a day).
    public static let scale = 16.0

    /// Steps to walk through this stage.
    public var steps: Int {
        let kilometres = area.squareRoot() / Self.scale
        return Int((kilometres * 100_000 / Double(WalkProgress.centimetersPerStep)).rounded())
    }
}

public enum JapanStages {
    /// Areas: 国土地理院「令和8年全国都道府県市区町村別面積調（7月1日時点）」第Ⅱ章 都道府県別面積.
    /// Figures marked * there (boundary-undetermined areas) are its reference values. Hokkaido's
    /// figure is the published one, which includes the northern territories (5,003.05 km²).
    private static let prefectures: [(String, Double)] = [
        ("北海道", 83_422.23), ("青森", 9_645.16), ("岩手", 15_273.78), ("宮城", 7_281.12),
        ("秋田", 11_637.92), ("山形", 9_323.00), ("福島", 13_782.81), ("茨城", 6_098.32),
        ("栃木", 6_408.09), ("群馬", 6_362.28), ("埼玉", 3_797.75), ("千葉", 5_156.47),
        ("東京", 2_199.94), ("神奈川", 2_416.55), ("新潟", 12_583.80), ("富山", 4_247.60),
        ("石川", 4_190.94), ("福井", 4_190.56), ("山梨", 4_465.27), ("長野", 13_561.57),
        ("岐阜", 10_621.29), ("静岡", 7_776.60), ("愛知", 5_173.26), ("三重", 5_774.48),
        ("滋賀", 4_017.38), ("京都", 4_612.09), ("大阪", 1_905.26), ("兵庫", 8_400.83),
        ("奈良", 3_690.94), ("和歌山", 4_724.65), ("鳥取", 3_507.00), ("島根", 6_707.75),
        ("岡山", 7_114.44), ("広島", 8_478.17), ("山口", 6_112.89), ("徳島", 4_146.81),
        ("香川", 1_876.46), ("愛媛", 5_675.69), ("高知", 7_102.28), ("福岡", 4_987.24),
        ("佐賀", 2_440.64), ("長崎", 4_131.22), ("熊本", 7_409.13), ("大分", 6_339.91),
        ("宮崎", 7_734.05), ("鹿児島", 9_185.91), ("沖縄", 2_282.17)
    ]

    /// In walking order: from Okinawa (code 47) up to Hokkaido (code 1) (2026-11-28 利用者の了承).
    public static let all: [Stage] = prefectures.enumerated()
        .map { Stage(code: $0.offset + 1, name: $0.element.0, area: $0.element.1) }
        .reversed()

    /// Where `steps` puts Omiya. After the last stage he stays in it, with everything cleared.
    public static func position(steps: Int) -> StagePosition {
        var rest = max(0, steps)
        for (index, stage) in all.enumerated() {
            if rest < stage.steps {
                return StagePosition(index: index, stepsIn: rest, cleared: index)
            }
            rest -= stage.steps
        }
        let last = all.count - 1
        return StagePosition(index: last, stepsIn: all[last].steps, cleared: all.count)
    }
}

public struct StagePosition: Equatable, Sendable {
    /// Index into `JapanStages.all` of the stage Omiya is in.
    public let index: Int
    /// Steps walked inside that stage.
    public let stepsIn: Int
    /// How many stages are walked through, from the start of the list.
    public let cleared: Int

    public var stage: Stage { JapanStages.all[index] }
    public var isAllCleared: Bool { cleared == JapanStages.all.count }
    /// 0...1 through the current stage.
    public var fraction: Double { Double(stepsIn) / Double(stage.steps) }
}
