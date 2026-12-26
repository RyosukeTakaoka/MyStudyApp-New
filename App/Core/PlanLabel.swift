import Observation
import SwiftUI

/// ラベルの色。ぬり（白い文字をのせる）と、点・線・文字に使う色の組。
enum LabelTint: String, Codable, CaseIterable, Identifiable {
    case blue, purple, pink, red, green, teal, navy, olive, brown, gray

    var id: String { rawValue }

    /// 予定と実際の箱のぬり。明るい画面でも暗い画面でも同じ。
    var solid: Color { Palette.pair(hex.light, hex.light) }
    /// 点・線・小さい文字
    var color: Color { Palette.pair(hex.light, hex.dark) }

    var name: String {
        switch self {
        case .blue: "青"
        case .purple: "むらさき"
        case .pink: "ピンク"
        case .red: "赤"
        case .green: "緑"
        case .teal: "青緑"
        case .navy: "こい水色"
        case .olive: "黄緑"
        case .brown: "茶色"
        case .gray: "グレー"
        }
    }

    private var hex: (light: UInt32, dark: UInt32) {
        switch self {
        case .blue: (0x2F5FE0, 0x7FA5FF)
        case .purple: (0x6650D8, 0xA99BFF)
        case .pink: (0xB82E68, 0xFF7EB0)
        case .red: (0xB3352F, 0xFF8A80)
        case .green: (0x157A4C, 0x3DDC97)
        case .teal: (0x0A6B7B, 0x3DC9DC)
        case .navy: (0x2F6A8C, 0x7DB4D4)
        case .olive: (0x5F7324, 0xB5C95A)
        case .brown: (0x7A6552, 0xC2AA96)
        case .gray: (0x66666B, 0xA0A0A6)
        }
    }
}

/// 予定につける名前と色。はじめからあるものと、自分で作ったものがある。
struct PlanLabel: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var name: String
    var tint: LabelTint
    /// 予定の名前にこの言葉が入っていたら、このラベルにする
    var words: [String] = []
    /// 食事や移動など。「集中した時間」と「予定の◯%」には入れない。
    var isLife = false
}

/// どの予定がどのラベルかを決める。
/// 1. 自分でえらんだもの（同じ名前の予定は、次からも同じ） 2. 自分で作ったラベルの言葉 3. はじめからある言葉
@MainActor @Observable
final class LabelBook {
    private(set) var custom: [PlanLabel]
    private var chosen: [String: String]
    @ObservationIgnored private var cache: [String: PlanLabel] = [:]
    @ObservationIgnored private let defaults: UserDefaults?

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        custom = defaults?.data(forKey: "customLabels").flatMap { try? JSONDecoder().decode([PlanLabel].self, from: $0) } ?? []
        chosen = defaults?.dictionary(forKey: "chosenLabels") as? [String: String] ?? [:]
    }

    var all: [PlanLabel] { custom + LabelWords.builtIn }

    func label(for block: PlanBlock) -> PlanLabel { label(for: block.title) }

    func label(for title: String) -> PlanLabel {
        // 変わった時に画面を描き直すため、覚えてあるものを返す時も必ず読む
        let (chosen, custom) = (chosen, custom)
        if let known = cache[title] { return known }
        let label = chosen[Self.key(title)].flatMap { id in (custom + LabelWords.builtIn).first { $0.id == id } } ?? automatic(for: title)
        cache[title] = label
        return label
    }

    func automatic(for title: String) -> PlanLabel {
        let text = LabelWords.normalized(title)
        let mine = custom.flatMap { label in (label.words + [label.name]).map { (word: LabelWords.normalized($0), label: label) } }
            .filter { !$0.word.isEmpty && text.contains($0.word) }
            .max { $0.word.count < $1.word.count }
        return mine?.label ?? LabelWords.detect(title)
    }

    /// 自分でえらんだラベルの番号。自動のままなら nil。
    func choice(for title: String) -> String? {
        chosen[Self.key(title)].flatMap { id in all.contains { $0.id == id } ? id : nil }
    }

    /// nil で自動にもどす
    func choose(_ id: String?, for title: String) {
        guard chosen[Self.key(title)] != id else { return }
        chosen[Self.key(title)] = id
        save()
    }

    func put(_ label: PlanLabel) {
        if let index = custom.firstIndex(where: { $0.id == label.id }) { custom[index] = label } else { custom.append(label) }
        save()
    }

    func remove(_ label: PlanLabel) {
        custom.removeAll { $0.id == label.id }
        chosen = chosen.filter { $0.value != label.id }
        save()
    }

    func reset() {
        custom = []
        chosen = [:]
        save()
    }

    private static func key(_ title: String) -> String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        cache = [:]
        defaults?.set(try? JSONEncoder().encode(custom), forKey: "customLabels")
        defaults?.set(chosen, forKey: "chosenLabels")
    }
}

/// はじめからあるラベルと、見分けるための言葉。AIは使わず、名前に入っている言葉だけで決める。
enum LabelWords {
    static let study = PlanLabel(id: "study", name: "勉強", tint: .blue)
    static let work = PlanLabel(id: "work", name: "仕事", tint: .purple)
    static let meal = PlanLabel(id: "meal", name: "食事", tint: .pink, isLife: true)
    static let exercise = PlanLabel(id: "exercise", name: "運動", tint: .green)
    static let travel = PlanLabel(id: "travel", name: "移動", tint: .teal, isLife: true)
    static let rest = PlanLabel(id: "rest", name: "休み", tint: .olive, isLife: true)
    static let life = PlanLabel(id: "life", name: "生活", tint: .brown, isLife: true)
    static let sleep = PlanLabel(id: "sleep", name: "睡眠", tint: .navy, isLife: true)
    static let other = PlanLabel(id: "other", name: "その他", tint: .gray)

    static let builtIn = [study, work, meal, exercise, travel, rest, life, sleep, other]

    /// 上から順に見る。「電車で英単語」は勉強、「会議の準備」は仕事になる。
    private static let rules: [(label: PlanLabel, words: [String])] = [
        (study, ["勉強", "学習", "復習", "予習", "暗記", "自習", "anki", "過去問", "問題", "演習", "答練", "模試", "試験", "テスト", "宿題",
                 "課題", "レポート", "論文", "講義", "授業", "ゼミ", "セミナー", "塾", "予備校", "単語", "英会話", "リスニング", "参考書", "教科書",
                 "テキスト", "英語", "数学", "国語", "理科", "社会科", "化学", "物理", "生物", "地学", "日本史", "世界史", "地理", "現代文", "古文",
                 "漢文", "民法", "憲法", "刑法", "行政法", "会計", "簿記", "経済学", "toeic", "英検", "資格"]),
        (work, ["仕事", "会議", "ミーティング", "mtg", "打ち合わせ", "打合せ", "企画", "資料", "商談", "プレゼン", "メール", "報告書", "日報", "週報",
                "議事録", "作業", "バイト", "シフト", "出社", "勤務", "残業", "面接", "面談", "1on1", "開発", "実装", "レビュー", "納品", "請求", "営業",
                "朝礼", "定例", "デザイン"]),
        (meal, ["食事", "ごはん", "ご飯", "朝食", "昼食", "夕食", "夜食", "朝めし", "昼めし", "晩めし", "ランチ", "ディナー", "モーニング", "弁当",
                "会食", "外食", "おやつ", "カフェ", "料理", "自炊"]),
        (exercise, ["ジム", "運動", "筋トレ", "トレーニング", "ランニング", "ジョギング", "ウォーキング", "散歩", "ヨガ", "ストレッチ", "水泳", "プール",
                    "サッカー", "野球", "テニス", "バスケ", "バレー", "部活", "スポーツ"]),
        (travel, ["移動", "通学", "通勤", "登校", "下校", "帰宅", "電車", "バス", "新幹線", "飛行機", "ドライブ", "送迎", "迎え", "出発", "→"]),
        (rest, ["休憩", "休けい", "昼休み", "休み", "自由時間", "ゲーム", "映画", "テレビ", "動画", "youtube", "読書", "遊び", "あそび", "趣味",
                "デート", "飲み会", "旅行", "ライブ"]),
        (life, ["風呂", "入浴", "シャワー", "身支度", "支度", "用意", "準備", "起床", "着替え", "家事", "掃除", "そうじ", "洗濯", "買い物", "買いもの",
                "病院", "歯医者", "美容院", "通院", "役所", "銀行", "ゴミ", "片づけ", "片付け"]),
    ]

    private static let sleepWords = ["睡眠", "就寝", "寝る", "仮眠", "昼寝", "お昼寝"]

    static func detect(_ title: String) -> PlanLabel {
        let text = normalized(title)
        // 「寝る準備」「寝る前の読書」は、睡眠ではない
        if sleepWords.contains(where: text.hasPrefix), !["準備", "用意", "支度", "前"].contains(where: text.contains) { return sleep }
        return rules.first { $0.words.contains(where: text.contains) }?.label ?? other
    }

    /// 全角と半角、大文字と小文字のちがいをなくす
    static func normalized(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
