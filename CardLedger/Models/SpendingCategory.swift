import AppIntents
import SwiftUI

enum SpendingCategory: String, CaseIterable, Codable, Identifiable {
    case food
    case transport
    case shopping
    case groceries
    case entertainment
    case bills
    case health
    case travel
    case education
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .food: "餐飲"
        case .transport: "交通"
        case .shopping: "購物"
        case .groceries: "日用超市"
        case .entertainment: "娛樂訂閱"
        case .bills: "居家繳費"
        case .health: "醫療保健"
        case .travel: "旅遊住宿"
        case .education: "學習"
        case .other: "其他"
        }
    }

    var symbol: String {
        switch self {
        case .food: "fork.knife"
        case .transport: "car.fill"
        case .shopping: "bag.fill"
        case .groceries: "cart.fill"
        case .entertainment: "play.tv.fill"
        case .bills: "house.fill"
        case .health: "cross.case.fill"
        case .travel: "airplane"
        case .education: "book.fill"
        case .other: "square.grid.2x2.fill"
        }
    }

    /// 淺色模式用 700 色階（白底 ≥4.5:1），深色模式用 400 色階（黑底 ≥3:1）
    var color: Color {
        switch self {
        case .food: Color(light: 0xC2410C, dark: 0xFB923C)
        case .transport: Color(light: 0x1D4ED8, dark: 0x60A5FA)
        case .shopping: Color(light: 0xBE185D, dark: 0xF472B6)
        case .groceries: Color(light: 0x15803D, dark: 0x4ADE80)
        case .entertainment: Color(light: 0x7E22CE, dark: 0xC084FC)
        case .bills: Color(light: 0x92400E, dark: 0xFBBF24)
        case .health: Color(light: 0xB91C1C, dark: 0xF87171)
        case .travel: Color(light: 0x0F766E, dark: 0x2DD4BF)
        case .education: Color(light: 0x4338CA, dark: 0x818CF8)
        case .other: Color(light: 0x4B5563, dark: 0x9CA3AF)
        }
    }
}

extension SpendingCategory: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "分類"

    static let caseDisplayRepresentations: [SpendingCategory: DisplayRepresentation] = [
        .food: "餐飲",
        .transport: "交通",
        .shopping: "購物",
        .groceries: "日用超市",
        .entertainment: "娛樂訂閱",
        .bills: "居家繳費",
        .health: "醫療保健",
        .travel: "旅遊住宿",
        .education: "學習",
        .other: "其他",
    ]
}

enum EntrySource: String, CaseIterable, Codable {
    case applePay
    case sms
    case notification
    case manual

    var displayName: String {
        switch self {
        case .applePay: "Apple Pay"
        case .sms: "簡訊"
        case .notification: "App 通知"
        case .manual: "手動"
        }
    }

    var symbol: String {
        switch self {
        case .applePay: "wave.3.right.circle.fill"
        case .sms: "message.fill"
        case .notification: "bell.fill"
        case .manual: "hand.point.up.left.fill"
        }
    }
}

extension EntrySource: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "來源"

    static let caseDisplayRepresentations: [EntrySource: DisplayRepresentation] = [
        .applePay: "Apple Pay",
        .sms: "簡訊",
        .notification: "App 通知",
        .manual: "手動",
    ]
}
