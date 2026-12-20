import SwiftUI
import SwiftData
import Foundation
import CoreData
#if os(iOS)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

@Model
final class CategoryModel {
    var id: UUID = UUID()
    var name: String = ""
    var colorHex: String = "#808080"
    var isDefault: Bool = false
    var defaultKey: String? = nil
    var displayFieldIDsData: Data = Data()
    var orderIndex: Int = 0
    /// Time of the restore that last wrote this record. Used as a deterministic,
    /// cross-device tie breaker when CloudKit sync produces copies with the same `id`.
    var restoreStamp: Date? = nil

    @Relationship(deleteRule: .cascade, inverse: \FieldDefinitionModel.category)
    var fields: [FieldDefinitionModel]? = []

    @Relationship(deleteRule: .nullify, inverse: \HistoryEntryModel.category)
    var entries: [HistoryEntryModel]? = []

    init(
        name: String,
        colorHex: String,
        isDefault: Bool,
        defaultKey: String? = nil,
        orderIndex: Int = 0,
        fields: [FieldDefinitionModel] = [],
        displayFieldIDsData: Data = Data()
    ) {
        self.id = UUID()
        self.name = name
        self.colorHex = colorHex
        self.isDefault = isDefault
        self.defaultKey = defaultKey
        self.orderIndex = orderIndex
        self.fields = fields
        self.entries = []
        self.displayFieldIDsData = displayFieldIDsData
    }

    var color: Color {
        Color(hex: colorHex) ?? .gray
    }

    func setColor(_ color: Color) {
        colorHex = color.toHex() ?? "#808080"
    }

    func orderedFields() -> [FieldDefinitionModel] {
        (fields ?? []).sorted { $0.orderIndex < $1.orderIndex }
    }

    func displayFieldIDs() -> [UUID] {
        guard !displayFieldIDsData.isEmpty else { return [] }
        do {
            let ids = try JSONDecoder().decode([String].self, from: displayFieldIDsData)
            return ids.compactMap { UUID(uuidString: $0) }
        } catch {
            return []
        }
    }

    func setDisplayFieldIDs(_ ids: [UUID]) {
        let strings = ids.map { $0.uuidString }
        do {
            displayFieldIDsData = try JSONEncoder().encode(strings)
        } catch {
            displayFieldIDsData = Data()
        }
}

}

@Model
final class AppMeta {
    static let sharedID = UUID(uuidString: "8C7A3C78-0C7C-4C1C-B5F6-6A1B07C2E7A4")!
    var id: UUID = AppMeta.sharedID
    var didSeedDefaults: Bool = false
    var lastSeedAt: Date? = nil
    var ownerName: String = ""
    var lastNameKana: String = ""
    var firstNameKana: String = ""
    var lastName: String = ""
    var firstName: String = ""
    var postalCode: String = ""
    var prefecture: String = ""
    var city: String = ""
    var streetAddress: String = ""
    var homePhone: String = ""
    var mobilePhone: String = ""
    var email: String = ""
    var genderRaw: String = Gender.unspecified.rawValue
    var workSummary: String = ""
    var qualifications: String = ""
    var experienceKnowledge: String = ""
    var selfPR: String = ""
    @Attribute(.externalStorage)
    var profilePhotoData: Data = Data()
    var birthDate: Date? = nil
    var bloodTypeRaw: String = BloodType.unknown.rawValue
    var customFieldTypeOptionsData: Data = Data()
    var initialEntryLimit: Int = 20

    init(didSeedDefaults: Bool = false) {
        self.id = AppMeta.sharedID
        self.didSeedDefaults = didSeedDefaults
        self.lastSeedAt = nil
    }

    var bloodType: BloodType {
        get { BloodType(rawValue: bloodTypeRaw) ?? .unknown }
        set { bloodTypeRaw = newValue.rawValue }
    }

    var gender: Gender {
        get { Gender(rawValue: genderRaw) ?? .unspecified }
        set { genderRaw = newValue.rawValue }
    }

    func customFieldTypeOptions() -> [String] {
        guard !customFieldTypeOptionsData.isEmpty else { return [] }
        do {
            return try JSONDecoder().decode([String].self, from: customFieldTypeOptionsData)
        } catch {
            return []
        }
    }

    func setCustomFieldTypeOptions(_ options: [String]) {
        let sanitized = options.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        do {
            customFieldTypeOptionsData = try JSONEncoder().encode(sanitized)
        } catch {
            customFieldTypeOptionsData = Data()
        }
    }

    func addCustomFieldTypeOption(_ option: String) {
        let trimmed = option.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var current = customFieldTypeOptions()
        if !current.contains(trimmed) {
            current.append(trimmed)
            setCustomFieldTypeOptions(current)
        }
    }
}

@Model
final class BackupSnapshot {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    @Attribute(.externalStorage)
    var payloadData: Data = Data()
    var deviceID: String = ""
    var deviceName: String = ""
    var devicePlatform: String = ""

    init(createdAt: Date, payloadData: Data, deviceID: String, deviceName: String, devicePlatform: String) {
        self.id = UUID()
        self.createdAt = createdAt
        self.payloadData = payloadData
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.devicePlatform = devicePlatform
    }
}

@Model
final class SearchHistoryModel {
    var id: UUID = UUID()
    var term: String = ""
    var normalizedTerm: String = ""
    var searchedAt: Date = Date()

    init(term: String, searchedAt: Date = Date()) {
        self.id = UUID()
        self.term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        self.normalizedTerm = normalizedSearchTerm(term)
        self.searchedAt = searchedAt
    }
}

func normalizedSearchTerm(_ term: String) -> String {
    term
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()
}

enum BloodType: String, CaseIterable, Identifiable, Codable {
    case a
    case b
    case o
    case ab
    case unknown

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .a: return "A"
        case .b: return "B"
        case .o: return "O"
        case .ab: return "AB"
        case .unknown: return "不明"
        }
    }
}

enum Gender: String, CaseIterable, Identifiable, Codable {
    case unspecified
    case male
    case female
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .unspecified:
            return "未設定"
        case .male:
            return "男性"
        case .female:
            return "女性"
        case .other:
            return "その他"
        }
    }
}

@Model
final class FieldDefinitionModel {
    var id: UUID = UUID()
    var name: String = ""
    var typeRaw: String = FieldType.text.rawValue
    var standardKeyRaw: String?
    var customTypeName: String? = nil
    var isStandard: Bool = false
    var isRequired: Bool = false
    var orderIndex: Int = 0
    /// See `CategoryModel.restoreStamp`.
    var restoreStamp: Date? = nil

    var category: CategoryModel?

    init(name: String, type: FieldType, customTypeName: String? = nil, standardKey: StandardFieldKey? = nil, isStandard: Bool = false, isRequired: Bool = false, orderIndex: Int) {
        self.id = UUID()
        self.name = name
        self.typeRaw = type.rawValue
        self.standardKeyRaw = standardKey?.rawValue
        self.customTypeName = customTypeName
        self.isStandard = isStandard
        self.isRequired = isRequired
        self.orderIndex = orderIndex
    }

    var type: FieldType {
        FieldType(rawValue: typeRaw) ?? .text
    }

    var standardKey: StandardFieldKey? {
        guard let raw = standardKeyRaw else { return nil }
        return StandardFieldKey(rawValue: raw)
    }
}

@Model
final class HistoryEntryModel {
    var id: UUID = UUID()
    var category: CategoryModel?
    var categoryNameSnapshot: String = ""
    var categoryDefaultKeySnapshot: String? = nil
    var dateUnknown: Bool = false
    var isOngoing: Bool = false
    var startDate: Date = Date()
    var endDate: Date = Date()
    var url: String = ""
    var comment: String = ""
    var tags: String = ""
    var photos: String = ""
    var isActive: Bool = true
    var customValuesData: Data = Data()
    var customValuesByNameData: Data = Data()
    /// JSON-encoded photo list. Stored outside the SQLite file so the database (and its
    /// WAL) stays small; existing inline values move out the next time they are written.
    @Attribute(.externalStorage)
    var photosData: Data = Data()
    /// See `CategoryModel.restoreStamp`.
    var restoreStamp: Date? = nil

    init(category: CategoryModel? = nil) {
        self.id = UUID()
        self.category = category
        self.dateUnknown = false
        self.isOngoing = false
        self.startDate = Date()
        self.endDate = Date()
        self.url = ""
        self.comment = ""
        self.tags = ""
        self.photos = ""
        self.isActive = true
        self.customValuesData = Data()
        self.photosData = Data()
    }

    func value(for fieldID: UUID) -> FieldValueCodable? {
        decodeCustomValues()[fieldID.uuidString]
    }

    func value(for field: FieldDefinitionModel) -> FieldValueCodable? {
        if let value = value(for: field.id) {
            return value
        }
        let byName = decodeCustomValuesByName()
        return byName[field.name]
    }

    func setValue(_ value: FieldValueCodable?, for fieldID: UUID) {
        var values = decodeCustomValues()
        if let value {
            values[fieldID.uuidString] = value
        } else {
            values.removeValue(forKey: fieldID.uuidString)
        }
        encodeCustomValues(values)
    }

    func setValue(_ value: FieldValueCodable?, for field: FieldDefinitionModel, category: CategoryModel?) {
        setValue(value, for: field.id)
        var byName = decodeCustomValuesByName()
        if let value {
            byName[field.name] = value
        } else {
            byName.removeValue(forKey: field.name)
        }
        encodeCustomValuesByName(byName)
        updateCategorySnapshot(category: category)
    }

    func updateCategorySnapshot(category: CategoryModel?) {
        guard let category else { return }
        categoryNameSnapshot = category.name
        categoryDefaultKeySnapshot = category.defaultKey
    }

    func ensureValuesByNameBackfill(for category: CategoryModel) {
        guard customValuesByNameData.isEmpty else {
            updateCategorySnapshot(category: category)
            return
        }
        var byName: [String: FieldValueCodable] = [:]
        for field in category.orderedFields() {
            if let value = value(for: field.id) {
                byName[field.name] = value
            }
        }
        if !byName.isEmpty {
            encodeCustomValuesByName(byName)
        }
        updateCategorySnapshot(category: category)
    }

    private func decodeCustomValues() -> [String: FieldValueCodable] {
        guard !customValuesData.isEmpty else { return [:] }
        do {
            return try JSONDecoder().decode([String: FieldValueCodable].self, from: customValuesData)
        } catch {
            return [:]
        }
    }

    func customValueFieldIDStrings() -> Set<String> {
        Set(decodeCustomValues().keys)
    }

    private func encodeCustomValues(_ values: [String: FieldValueCodable]) {
        do {
            customValuesData = try JSONEncoder().encode(values)
        } catch {
            customValuesData = Data()
        }
    }

    private func decodeCustomValuesByName() -> [String: FieldValueCodable] {
        guard !customValuesByNameData.isEmpty else { return [:] }
        do {
            return try JSONDecoder().decode([String: FieldValueCodable].self, from: customValuesByNameData)
        } catch {
            return [:]
        }
    }

    func valuesByNameSnapshot() -> [String: FieldValueCodable] {
        decodeCustomValuesByName()
    }

    private func encodeCustomValuesByName(_ values: [String: FieldValueCodable]) {
        do {
            customValuesByNameData = try JSONEncoder().encode(values)
        } catch {
            customValuesByNameData = Data()
        }
    }

    func valuesByName(from category: CategoryModel) -> [String: FieldValueCodable] {
        var values: [String: FieldValueCodable] = [:]
        for field in category.orderedFields() {
            if let value = value(for: field.id) {
                values[field.name] = value
            }
        }
        return values
    }

    func applyValuesByName(_ values: [String: FieldValueCodable], category: CategoryModel) {
        encodeCustomValuesByName(values)
        var idValues = decodeCustomValues()
        for field in category.orderedFields() {
            if let value = values[field.name] {
                idValues[field.id.uuidString] = value
            }
        }
        encodeCustomValues(idValues)
        updateCategorySnapshot(category: category)
    }

    /// Encoder for `photosData`. `.withoutEscapingSlashes` makes the bytes differ from data
    /// written by older versions (which escaped "/" in base64 as "\/"). That difference is
    /// what lets `externalizePhotosIfNeeded()` detect and rewrite legacy inline values.
    static func makePhotoEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return encoder
    }

    func setPhotos(_ dataList: [Data]) {
        do {
            photosData = try Self.makePhotoEncoder().encode(dataList)
        } catch {
            photosData = Data()
        }
    }

    /// Rewrites `photosData` in the current encoding so Core Data stores it in external
    /// storage instead of inside the SQLite file. Core Data only writes values that changed,
    /// so re-assigning identical bytes would not move anything.
    /// - Returns: `true` if the value was rewritten (it will be saved and synced again).
    @discardableResult
    func externalizePhotosIfNeeded() -> Bool {
        guard !photosData.isEmpty,
              let list = try? JSONDecoder().decode([Data].self, from: photosData),
              !list.isEmpty,
              let reencoded = try? Self.makePhotoEncoder().encode(list),
              reencoded != photosData else {
            return false
        }
        photosData = reencoded
        return true
    }

    func photoDataList() -> [Data] {
        guard !photosData.isEmpty else { return [] }
        do {
            return try JSONDecoder().decode([Data].self, from: photosData)
        } catch {
            return []
        }
    }

    func primaryText(category: CategoryModel?) -> String {
        guard let category else { return "History" }
        if let field = category.orderedFields().first(where: { !$0.isStandard }),
           let value = value(for: field)?.stringValue,
           !value.isEmpty {
            return value
        }
        return "History"
    }

    func dateRangeText() -> String {
        if dateUnknown {
            return "年月日不明"
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        if isOngoing {
            return "\(formatter.string(from: startDate)) 〜 継続中"
        }
        return "\(formatter.string(from: startDate)) 〜 \(formatter.string(from: endDate))"
    }
}

enum FieldValueCodable: Codable, Hashable {
    case text(String)
    case textArea(String)
    case date(Date)
    case number(Double)
    case url(String)
    case toggle(Bool)

    var stringValue: String? {
        switch self {
        case .text(let value), .textArea(let value), .url(let value):
            return value
        default:
            return nil
        }
    }

    var numberValue: Double? {
        switch self {
        case .number(let value):
            return value
        default:
            return nil
        }
    }

    var dateValue: Date? {
        switch self {
        case .date(let value):
            return value
        default:
            return nil
        }
    }

    var toggleValue: Bool? {
        switch self {
        case .toggle(let value):
            return value
        default:
            return nil
        }
}

}

enum StandardFieldKey: String, CaseIterable, Codable {
    case startDate
    case endDate
    case url
    case comment
    case tags
    case photos
    case active

    var displayName: String {
        switch self {
        case .startDate:
            return "開始日"
        case .endDate:
            return "終了日"
        case .url:
            return "URL"
        case .comment:
            return "コメント"
        case .tags:
            return "タグ"
        case .photos:
            return "写真（複数）"
        case .active:
            return "activeフラグ"
        }
    }

    var type: FieldType {
        switch self {
        case .startDate, .endDate:
            return .date
        case .url:
            return .url
        case .comment:
            return .textArea
        case .tags, .photos:
            return .text
        case .active:
            return .toggle
        }
    }
}

enum FieldType: String, CaseIterable, Identifiable, Codable {
    case text
    case textArea
    case date
    case number
    case url
    case toggle
    case comboBox

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .text:
            return "テキスト"
        case .textArea:
            return "テキストエリア"
        case .date:
            return "日付"
        case .number:
            return "数値"
        case .url:
            return "URL"
        case .toggle:
            return "フラグ"
        case .comboBox:
            return "コンボボックス"
        }
    }

    static var customCases: [FieldType] {
        [.text, .textArea, .date, .number, .url, .comboBox]
    }
}

// Color hex helpers
extension Color {
    init?(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard hex.count == 6, let int = Int(hex, radix: 16) else { return nil }
        let red = Double((int >> 16) & 0xFF) / 255.0
        let green = Double((int >> 8) & 0xFF) / 255.0
        let blue = Double(int & 0xFF) / 255.0
        self = Color(red: red, green: green, blue: blue)
    }

    func toHex() -> String? {
        #if os(iOS)
        let components = UIColor(self).cgColor.components
        #elseif os(macOS)
        let components = NSColor(self).cgColor.components
        #else
        let components: [CGFloat]? = nil
        #endif
        guard let components, components.count >= 3 else { return nil }
        let red = Int(components[0] * 255)
        let green = Int(components[1] * 255)
        let blue = Int(components[2] * 255)
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}

enum DefaultCategoryFactory {
    static func defaultCategories() -> [CategoryModel] {
        [
            makeCategory(
                name: "職務・会社履歴",
                defaultKey: "employment",
                colorHex: "#000000",
                isDefault: true,
                orderIndex: 0,
                displayFieldNames: ["会社名", "部署名"],
                customFields: [
                    (name: "会社名", type: .text, isRequired: true),
                    (name: "法人番号", type: .text, isRequired: false),
                    (name: "証券コード", type: .text, isRequired: false),
                    (name: "支社名", type: .text, isRequired: false),
                    (name: "部署名", type: .text, isRequired: false),
                    (name: "役職", type: .text, isRequired: false),
                    (name: "郵便番号", type: .text, isRequired: false),
                    (name: "都道府県", type: .text, isRequired: false),
                    (name: "市区町村", type: .text, isRequired: false),
                    (name: "残りの住所", type: .text, isRequired: false),
                    (name: "ビル名", type: .text, isRequired: false),
                    (name: "経歴（簡素）", type: .textArea, isRequired: false),
                    (name: "経歴付加情報・アピールポイント", type: .textArea, isRequired: false)
                ]
            ),
            makeCategory(
                name: "学歴",
                defaultKey: "education",
                colorHex: "#007AFF",
                isDefault: true,
                orderIndex: 1,
                displayFieldNames: ["学校区分", "学校名"],
                customFields: [
                    (name: "学校区分", type: .text, isRequired: true),
                    (name: "学校名", type: .text, isRequired: true),
                    (name: "郵便番号", type: .text, isRequired: false),
                    (name: "都道府県", type: .text, isRequired: false),
                    (name: "市区町村", type: .text, isRequired: false),
                    (name: "残りの住所", type: .text, isRequired: false),
                    (name: "ビル名", type: .text, isRequired: false),
                    (name: "学校で学んだ事", type: .textArea, isRequired: false)
                ]
            ),
            makeCategory(
                name: "住まい",
                defaultKey: "residence",
                colorHex: "#34C759",
                isDefault: true,
                orderIndex: 2,
                displayFieldNames: ["住まいタイトル", "都道府県"],
                customFields: [
                    (name: "住まいタイトル", type: .text, isRequired: true),
                    (name: "郵便番号", type: .text, isRequired: false),
                    (name: "都道府県", type: .text, isRequired: false),
                    (name: "市区町村", type: .text, isRequired: false),
                    (name: "残りの住所", type: .text, isRequired: false),
                    (name: "ビル名", type: .text, isRequired: false)
                ]
            ),
            // "世の中の出来事" (defaultKey "worldEvents") was retired: world events now come from
            // the published stock (`WorldEventStockStore`) and are no longer stored per user.
            makeCategory(
                name: "個人の出来事",
                defaultKey: "personalEvents",
                colorHex: "#5AC8FA",
                isDefault: true,
                orderIndex: 3,
                displayFieldNames: ["どこで", "出来事"],
                customFields: [
                    (name: "どこで", type: .comboBox, isRequired: true),
                    (name: "出来事", type: .text, isRequired: true)
                ]
            )
        ]
    }

    static func makeCustomCategory(name: String, color: Color, customFields: [FieldDefinitionModel], orderIndex: Int = 0) -> CategoryModel {
        let orderedCustom = customFields.enumerated().map { index, field in
            field.orderIndex = index
            return field
        }
        let standardFields = standardFieldDefinitions(startIndex: orderedCustom.count)
        return CategoryModel(
            name: name,
            colorHex: color.toHex() ?? "#808080",
            isDefault: false,
            orderIndex: orderIndex,
            fields: orderedCustom + standardFields
        )
    }

    private static func makeCategory(
        name: String,
        defaultKey: String,
        colorHex: String,
        isDefault: Bool,
        orderIndex: Int,
        displayFieldNames: [String],
        customFields: [(name: String, type: FieldType, isRequired: Bool)]
    ) -> CategoryModel {
        let fieldModels = customFields.enumerated().map { index, field in
            FieldDefinitionModel(
                name: field.name,
                type: field.type,
                standardKey: nil,
                isStandard: false,
                isRequired: field.isRequired,
                orderIndex: index
            )
        }
        let standardFields = standardFieldDefinitions(startIndex: fieldModels.count)
        let category = CategoryModel(
            name: name,
            colorHex: colorHex,
            isDefault: isDefault,
            defaultKey: defaultKey,
            orderIndex: orderIndex,
            fields: fieldModels + standardFields
        )
        applyDefaultDisplayFields(to: category, names: displayFieldNames)
        return category
    }

    static func defaultKey(for categoryName: String) -> String? {
        switch categoryName {
        case "職務・会社履歴":
            return "employment"
        case "学歴":
            return "education"
        case "住まい":
            return "residence"
        case "個人の出来事":
            return "personalEvents"
        default:
            return nil
        }
    }

    static func defaultDisplayFieldNames(for categoryName: String) -> [String] {
        switch categoryName {
        case "学歴":
            return ["学校区分", "学校名"]
        case "職務・会社履歴":
            return ["会社名", "部署名"]
        case "住まい":
            return ["住まいタイトル", "都道府県"]
        case "個人の出来事":
            return ["どこで", "出来事"]
        default:
            return []
        }
    }

    private static func applyDefaultDisplayFields(to category: CategoryModel, names: [String]) {
        guard !names.isEmpty else { return }
        let ids = category.orderedFields()
            .filter { names.contains($0.name) }
            .map { $0.id }
        category.setDisplayFieldIDs(ids)
    }

    private static func standardFieldDefinitions(startIndex: Int) -> [FieldDefinitionModel] {
        StandardFieldKey.allCases.enumerated().map { offset, key in
            FieldDefinitionModel(
                name: key.displayName,
                type: key.type,
                standardKey: key,
                isStandard: true,
                isRequired: isRequiredStandard(key),
                orderIndex: startIndex + offset
            )
        }
    }

    private static func isRequiredStandard(_ key: StandardFieldKey) -> Bool {
        switch key {
        case .startDate, .endDate, .active:
            return true
        case .url, .comment, .tags, .photos:
            return false
        }
    }
}

struct BackupPayload: Codable {
    var createdAt: Date
    var deviceName: String?
    var devicePlatform: String?
    var categories: [BackupCategory]
    var entries: [BackupEntry]
}

struct BackupAppMeta: Codable {
    var didSeedDefaults: Bool
    var lastSeedAt: Date?
    var ownerName: String
    var lastNameKana: String
    var firstNameKana: String
    var lastName: String
    var firstName: String
    var postalCode: String
    var prefecture: String
    var city: String
    var streetAddress: String
    var homePhone: String
    var mobilePhone: String
    var email: String
    var genderRaw: String
    var workSummary: String
    var qualifications: String
    var experienceKnowledge: String
    var selfPR: String
    var profilePhotoData: Data
    var birthDate: Date?
    var bloodTypeRaw: String
    var customFieldTypeOptionsData: Data

    init(
        didSeedDefaults: Bool,
        lastSeedAt: Date?,
        ownerName: String,
        lastNameKana: String = "",
        firstNameKana: String = "",
        lastName: String = "",
        firstName: String = "",
        postalCode: String = "",
        prefecture: String = "",
        city: String = "",
        streetAddress: String = "",
        homePhone: String = "",
        mobilePhone: String = "",
        email: String = "",
        genderRaw: String = Gender.unspecified.rawValue,
        workSummary: String = "",
        qualifications: String = "",
        experienceKnowledge: String = "",
        selfPR: String = "",
        profilePhotoData: Data = Data(),
        birthDate: Date?,
        bloodTypeRaw: String,
        customFieldTypeOptionsData: Data
    ) {
        self.didSeedDefaults = didSeedDefaults
        self.lastSeedAt = lastSeedAt
        self.ownerName = ownerName
        self.lastNameKana = lastNameKana
        self.firstNameKana = firstNameKana
        self.lastName = lastName
        self.firstName = firstName
        self.postalCode = postalCode
        self.prefecture = prefecture
        self.city = city
        self.streetAddress = streetAddress
        self.homePhone = homePhone
        self.mobilePhone = mobilePhone
        self.email = email
        self.genderRaw = genderRaw
        self.workSummary = workSummary
        self.qualifications = qualifications
        self.experienceKnowledge = experienceKnowledge
        self.selfPR = selfPR
        self.profilePhotoData = profilePhotoData
        self.birthDate = birthDate
        self.bloodTypeRaw = bloodTypeRaw
        self.customFieldTypeOptionsData = customFieldTypeOptionsData
    }

    private enum CodingKeys: String, CodingKey {
        case didSeedDefaults
        case lastSeedAt
        case ownerName
        case lastNameKana
        case firstNameKana
        case lastName
        case firstName
        case postalCode
        case prefecture
        case city
        case streetAddress
        case homePhone
        case mobilePhone
        case email
        case genderRaw
        case workSummary
        case qualifications
        case experienceKnowledge
        case selfPR
        case profilePhotoData
        case birthDate
        case bloodTypeRaw
        case customFieldTypeOptionsData
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        didSeedDefaults = try container.decodeIfPresent(Bool.self, forKey: .didSeedDefaults) ?? false
        lastSeedAt = try container.decodeIfPresent(Date.self, forKey: .lastSeedAt)
        ownerName = try container.decodeIfPresent(String.self, forKey: .ownerName) ?? ""
        lastNameKana = try container.decodeIfPresent(String.self, forKey: .lastNameKana) ?? ""
        firstNameKana = try container.decodeIfPresent(String.self, forKey: .firstNameKana) ?? ""
        lastName = try container.decodeIfPresent(String.self, forKey: .lastName) ?? ""
        firstName = try container.decodeIfPresent(String.self, forKey: .firstName) ?? ""
        postalCode = try container.decodeIfPresent(String.self, forKey: .postalCode) ?? ""
        prefecture = try container.decodeIfPresent(String.self, forKey: .prefecture) ?? ""
        city = try container.decodeIfPresent(String.self, forKey: .city) ?? ""
        streetAddress = try container.decodeIfPresent(String.self, forKey: .streetAddress) ?? ""
        homePhone = try container.decodeIfPresent(String.self, forKey: .homePhone) ?? ""
        mobilePhone = try container.decodeIfPresent(String.self, forKey: .mobilePhone) ?? ""
        email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
        genderRaw = try container.decodeIfPresent(String.self, forKey: .genderRaw) ?? Gender.unspecified.rawValue
        workSummary = try container.decodeIfPresent(String.self, forKey: .workSummary) ?? ""
        qualifications = try container.decodeIfPresent(String.self, forKey: .qualifications) ?? ""
        experienceKnowledge = try container.decodeIfPresent(String.self, forKey: .experienceKnowledge) ?? ""
        selfPR = try container.decodeIfPresent(String.self, forKey: .selfPR) ?? ""
        profilePhotoData = try container.decodeIfPresent(Data.self, forKey: .profilePhotoData) ?? Data()
        birthDate = try container.decodeIfPresent(Date.self, forKey: .birthDate)
        bloodTypeRaw = try container.decodeIfPresent(String.self, forKey: .bloodTypeRaw) ?? BloodType.unknown.rawValue
        customFieldTypeOptionsData = try container.decodeIfPresent(Data.self, forKey: .customFieldTypeOptionsData) ?? Data()
    }
}

struct ExportPackage: Codable {
    var version: Int
    var createdAt: Date
    var appMeta: BackupAppMeta
    var payload: BackupPayload
}

struct BackupCategory: Codable {
    var id: UUID
    var name: String
    var colorHex: String
    var isDefault: Bool
    var defaultKey: String?
    var orderIndex: Int = 0
    var displayFieldIDsData: Data
    var fields: [BackupField]
}

struct BackupField: Codable {
    var id: UUID
    var name: String
    var typeRaw: String
    var standardKeyRaw: String?
    var customTypeName: String?
    var isStandard: Bool
    var isRequired: Bool
    var orderIndex: Int
}

struct BackupEntry: Codable {
    var id: UUID
    var categoryID: UUID?
    var categoryNameSnapshot: String
    var categoryDefaultKeySnapshot: String?
    var dateUnknown: Bool
    var isOngoing: Bool
    var startDate: Date
    var endDate: Date
    var url: String
    var comment: String
    var tags: String
    var photos: String
    var isActive: Bool
    var customValuesData: Data
    var customValuesByNameData: Data
    var photosData: Data
}

enum BackupStore {
    static let automaticBackupSizeLimitBytes = 24 * 1024 * 1024

    enum BackupError: LocalizedError {
        case iCloudUnavailable
        case backupNotFound
        case backupDecodeFailed

        var errorDescription: String? {
            switch self {
            case .iCloudUnavailable:
                return "iCloudが利用できません。iCloud設定をご確認ください。"
            case .backupNotFound:
                return "バックアップが見つかりません。"
            case .backupDecodeFailed:
                return "バックアップの読み込みに失敗しました。"
            }
        }
    }

    static func backup(categories: [CategoryModel], entries: [HistoryEntryModel], in modelContext: ModelContext) throws {
        let deviceID = backupDeviceID()
        let deviceName = backupDeviceName()
        let devicePlatform = backupDevicePlatform()
        let payload = BackupPayload(
            createdAt: Date(),
            deviceName: deviceName,
            devicePlatform: devicePlatform,
            categories: categories.map { category in
                BackupCategory(
                    id: category.id,
                    name: category.name,
                    colorHex: category.colorHex,
                    isDefault: category.isDefault,
                    defaultKey: category.defaultKey,
                    orderIndex: category.orderIndex,
                    displayFieldIDsData: category.displayFieldIDsData,
                    fields: (category.fields ?? []).map { field in
                        BackupField(
                            id: field.id,
                            name: field.name,
                            typeRaw: field.typeRaw,
                            standardKeyRaw: field.standardKeyRaw,
                            customTypeName: field.customTypeName,
                            isStandard: field.isStandard,
                            isRequired: field.isRequired,
                            orderIndex: field.orderIndex
                        )
                    }
                )
            },
            entries: entries.map { entry in
                BackupEntry(
                    id: entry.id,
                    categoryID: entry.category?.id,
                    categoryNameSnapshot: entry.categoryNameSnapshot,
                    categoryDefaultKeySnapshot: entry.categoryDefaultKeySnapshot,
                    dateUnknown: entry.dateUnknown,
                    isOngoing: entry.isOngoing,
                    startDate: entry.startDate,
                    endDate: entry.endDate,
                    url: entry.url,
                    comment: entry.comment,
                    tags: entry.tags,
                    photos: entry.photos,
                    isActive: entry.isActive,
                    customValuesData: entry.customValuesData,
                    customValuesByNameData: entry.customValuesByNameData,
                    photosData: entry.photosData
                )
            }
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        let data = try encoder.encode(payload)

        let snapshot = BackupSnapshot(
            createdAt: payload.createdAt,
            payloadData: data,
            deviceID: deviceID,
            deviceName: deviceName,
            devicePlatform: devicePlatform
        )
        modelContext.insert(snapshot)

        let descriptor = FetchDescriptor<BackupSnapshot>(
            predicate: #Predicate { $0.deviceID == deviceID },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let snapshots = (try? modelContext.fetch(descriptor)) ?? []
        for old in snapshots.dropFirst() {
            modelContext.delete(old)
        }

        try modelContext.save()
    }

    static func loadMostRecent(in modelContext: ModelContext) throws -> BackupPayload {
        let descriptor = FetchDescriptor<BackupSnapshot>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        guard let snapshot = try modelContext.fetch(descriptor).first else {
            throw BackupError.backupNotFound
        }
        let data = snapshot.payloadData
        guard let payload = try? JSONDecoder().decode(BackupPayload.self, from: data) else {
            throw BackupError.backupDecodeFailed
        }
        return payload
    }

    static func listSnapshots(in modelContext: ModelContext) throws -> [BackupSnapshot] {
        let descriptor = FetchDescriptor<BackupSnapshot>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return try modelContext.fetch(descriptor)
    }

    static func loadPayload(for snapshot: BackupSnapshot) throws -> BackupPayload {
        let data = snapshot.payloadData
        guard let payload = try? JSONDecoder().decode(BackupPayload.self, from: data) else {
            throw BackupError.backupDecodeFailed
        }
        return payload
    }

    static func snapshotCount(in modelContext: ModelContext) -> Int {
        let descriptor = FetchDescriptor<BackupSnapshot>()
        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

    static func latestBackupDate(in modelContext: ModelContext) -> Date? {
        let descriptor = FetchDescriptor<BackupSnapshot>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return (try? modelContext.fetch(descriptor).first?.createdAt) ?? nil
    }

    static func latestBackupPayload(in modelContext: ModelContext) throws -> BackupPayload {
        try loadMostRecent(in: modelContext)
    }

    static func estimatedPayloadBytes(categories: [CategoryModel], entries: [HistoryEntryModel]) -> Int {
        let categoryBytes = categories.reduce(into: 0) { total, category in
            total += category.name.utf8.count
            total += category.colorHex.utf8.count
            total += category.defaultKey?.utf8.count ?? 0
            total += category.displayFieldIDsData.count
            total += MemoryLayout<UUID>.size
            total += MemoryLayout<Int>.size
            total += 1

            for field in category.fields ?? [] {
                total += field.name.utf8.count
                total += field.typeRaw.utf8.count
                total += field.standardKeyRaw?.utf8.count ?? 0
                total += field.customTypeName?.utf8.count ?? 0
                total += MemoryLayout<UUID>.size
                total += MemoryLayout<Int>.size
                total += 2
            }
        }

        let entryBytes = entries.reduce(into: 0) { total, entry in
            total += MemoryLayout<UUID>.size
            total += entry.categoryNameSnapshot.utf8.count
            total += entry.categoryDefaultKeySnapshot?.utf8.count ?? 0
            total += entry.url.utf8.count
            total += entry.comment.utf8.count
            total += entry.tags.utf8.count
            total += entry.photos.utf8.count
            total += entry.customValuesData.count
            total += entry.customValuesByNameData.count
            total += entry.photosData.count
            total += (entry.category != nil ? MemoryLayout<UUID>.size : 0)
            total += (MemoryLayout<Date>.size * 2)
            total += 3
        }

        return categoryBytes + entryBytes
    }

    private static func backupDeviceName() -> String {
#if os(iOS)
        return UIDevice.current.name
#elseif os(macOS)
        return Host.current().localizedName ?? "Mac"
#else
        return "Unknown"
#endif
    }

    private static func backupDevicePlatform() -> String {
#if os(iOS)
        return "iOS"
#elseif os(macOS)
        return "macOS"
#else
        return "unknown"
#endif
    }

    private static func backupDeviceID() -> String {
        let defaults = UserDefaults.standard
        if let stored = defaults.string(forKey: "backupDeviceID"), !stored.isEmpty {
            return stored
        }
#if os(iOS)
        if let idfv = UIDevice.current.identifierForVendor?.uuidString, !idfv.isEmpty {
            defaults.set(idfv, forKey: "backupDeviceID")
            return idfv
        }
#endif
        let generated = UUID().uuidString
        defaults.set(generated, forKey: "backupDeviceID")
        return generated
    }
}

/// Keeps CloudKit-synced data free of duplicates caused by restoring backups.
///
/// SwiftData + CloudKit cannot enforce unique constraints, and CloudKit identifies records by an
/// internal record name rather than our `id` property. The old restore deleted everything and
/// re-inserted it, so every restore created brand-new CloudKit records. When restores ran on
/// several devices before they had synced, each device produced its own copy of every item with
/// the same `id`, and after sync the data appeared two or three times.
///
/// - `restore` updates existing records that have a matching `id` instead of re-inserting them,
///   and stamps every restored record with `restoreStamp`.
/// - `removeDuplicates` resolves records that share an `id` by keeping the copy with the newest
///   `restoreStamp`. The stamp is synced, so every device picks the same copy and devices never
///   delete each other's keeper. When the choice is ambiguous (equal stamps) the automatic pass
///   skips the group; the manual cleanup (`resolveTies: true`) handles it on a single device.
enum SyncIntegrity {
    enum RestoreScope {
        /// Replace all categories and entries with the backup.
        case all
        /// Replace only the world-events category and its entries.
        case worldEvents
    }

    static let worldEventsKey = "worldEvents"

    // MARK: Restore

    static func restore(_ payload: BackupPayload, scope: RestoreScope, in context: ModelContext) throws {
        let stamp = Date()
        let localCategories = try context.fetch(FetchDescriptor<CategoryModel>())
        let localFields = try context.fetch(FetchDescriptor<FieldDefinitionModel>())
        let localEntries = try context.fetch(FetchDescriptor<HistoryEntryModel>())

        let categoriesByID = Dictionary(grouping: localCategories, by: \.id)
        let fieldsByID = Dictionary(grouping: localFields, by: \.id)
        let entriesByID = Dictionary(grouping: localEntries, by: \.id)

        // Decide what is in scope before anything is mutated.
        let categoryInScope: (CategoryModel) -> Bool = { category in
            scope == .all || category.defaultKey == worldEventsKey
        }
        let entryInScope: (HistoryEntryModel) -> Bool = { entry in
            if scope == .all { return true }
            return entry.category?.defaultKey == worldEventsKey || entry.categoryDefaultKeySnapshot == worldEventsKey
        }
        let fieldInScope: (FieldDefinitionModel) -> Bool = { field in
            guard let category = field.category else { return true }
            return categoryInScope(category)
        }
        let scopedCategories = localCategories.filter(categoryInScope)
        let scopedFields = localFields.filter(fieldInScope)
        let scopedEntries = localEntries.filter(entryInScope)

        var kept = Set<PersistentIdentifier>()
        var categoryMap: [UUID: CategoryModel] = [:]
        var restoredFieldIDs = Set<UUID>()

        for backupCategory in payload.categories {
            // Backups taken while data was duplicated can contain the same id more than once.
            guard categoryMap[backupCategory.id] == nil else { continue }

            let category: CategoryModel
            if let existing = preferredCopy(categoriesByID[backupCategory.id] ?? [], stamp: \.restoreStamp, score: { categoryScore($0) }) {
                category = existing
            } else {
                category = CategoryModel(
                    name: backupCategory.name,
                    colorHex: backupCategory.colorHex,
                    isDefault: backupCategory.isDefault
                )
                category.id = backupCategory.id
                context.insert(category)
            }
            category.name = backupCategory.name
            category.colorHex = backupCategory.colorHex
            category.isDefault = backupCategory.isDefault
            category.defaultKey = backupCategory.defaultKey
            category.orderIndex = backupCategory.orderIndex
            category.displayFieldIDsData = backupCategory.displayFieldIDsData
            category.restoreStamp = stamp
            categoryMap[backupCategory.id] = category
            kept.insert(category.persistentModelID)

            var restoredFields: [FieldDefinitionModel] = []
            for backupField in backupCategory.fields {
                guard restoredFieldIDs.insert(backupField.id).inserted else { continue }
                let field: FieldDefinitionModel
                if let existing = preferredCopy(fieldsByID[backupField.id] ?? [], stamp: \.restoreStamp, score: { fieldScore($0) }) {
                    field = existing
                } else {
                    field = FieldDefinitionModel(name: backupField.name, type: .text, orderIndex: backupField.orderIndex)
                    field.id = backupField.id
                    context.insert(field)
                }
                field.name = backupField.name
                field.typeRaw = (FieldType(rawValue: backupField.typeRaw) ?? .text).rawValue
                field.customTypeName = backupField.customTypeName
                field.standardKeyRaw = backupField.standardKeyRaw.flatMap { StandardFieldKey(rawValue: $0) }?.rawValue
                field.isStandard = backupField.isStandard
                field.isRequired = backupField.isRequired
                field.orderIndex = backupField.orderIndex
                field.restoreStamp = stamp
                field.category = category
                kept.insert(field.persistentModelID)
                restoredFields.append(field)
            }
            category.fields = restoredFields
        }

        var restoredEntryIDs = Set<UUID>()
        for backupEntry in payload.entries {
            guard restoredEntryIDs.insert(backupEntry.id).inserted else { continue }
            let entry: HistoryEntryModel
            if let existing = preferredCopy(entriesByID[backupEntry.id] ?? [], stamp: \.restoreStamp, score: { entryScore($0) }) {
                entry = existing
            } else {
                entry = HistoryEntryModel()
                entry.id = backupEntry.id
                context.insert(entry)
            }
            entry.dateUnknown = backupEntry.dateUnknown
            entry.isOngoing = backupEntry.isOngoing
            entry.startDate = backupEntry.startDate
            entry.endDate = backupEntry.endDate
            entry.url = backupEntry.url
            entry.comment = backupEntry.comment
            entry.tags = backupEntry.tags
            entry.photos = backupEntry.photos
            entry.isActive = backupEntry.isActive
            entry.customValuesData = backupEntry.customValuesData
            entry.customValuesByNameData = backupEntry.customValuesByNameData
            entry.photosData = backupEntry.photosData
            entry.categoryNameSnapshot = backupEntry.categoryNameSnapshot
            entry.categoryDefaultKeySnapshot = backupEntry.categoryDefaultKeySnapshot
            entry.restoreStamp = stamp

            if let categoryID = backupEntry.categoryID, let category = categoryMap[categoryID] {
                entry.category = category
            } else if let key = backupEntry.categoryDefaultKeySnapshot,
                      let category = categoryMap.values.first(where: { $0.defaultKey == key }) {
                entry.category = category
            } else if !backupEntry.categoryNameSnapshot.isEmpty,
                      let category = categoryMap.values.first(where: { $0.name == backupEntry.categoryNameSnapshot }) {
                entry.category = category
            } else {
                entry.category = nil
            }
            kept.insert(entry.persistentModelID)
        }

        // Remove in-scope records that are not part of the backup, plus extra copies of restored ids.
        for entry in scopedEntries where !kept.contains(entry.persistentModelID) {
            context.delete(entry)
        }
        for field in scopedFields where !kept.contains(field.persistentModelID) {
            context.delete(field)
        }
        for category in scopedCategories where !kept.contains(category.persistentModelID) {
            context.delete(category)
        }

        try context.save()
    }

    // MARK: Duplicate cleanup

    /// Removes records that share the same `id`.
    /// - Parameter resolveTies: When `false` (automatic mode) groups whose newest copies have the
    ///   same `restoreStamp` are left untouched, because another device could pick a different copy.
    ///   Pass `true` only from an explicit user action on one device; it also removes entries whose
    ///   contents are completely identical.
    /// - Returns: The number of removed records.
    @discardableResult
    static func removeDuplicates(in context: ModelContext, resolveTies: Bool) throws -> Int {
        var removed = 0

        // 1) Categories. Entries of removed copies move to the kept copy; fields cascade-delete.
        let categories = try context.fetch(FetchDescriptor<CategoryModel>())
        for group in Dictionary(grouping: categories, by: \.id).values where group.count > 1 {
            guard let keep = keeper(of: group, stamp: \.restoreStamp, score: { categoryScore($0) }, resolveTies: resolveTies) else { continue }
            for item in group where item.persistentModelID != keep.persistentModelID {
                for entry in item.entries ?? [] {
                    entry.category = keep
                }
                context.delete(item)
                removed += 1
            }
        }
        if removed > 0 { try context.save() }

        // 2) Fields.
        var fieldRemoved = 0
        let fields = try context.fetch(FetchDescriptor<FieldDefinitionModel>())
        for group in Dictionary(grouping: fields, by: \.id).values where group.count > 1 {
            guard let keep = keeper(of: group, stamp: \.restoreStamp, score: { fieldScore($0) }, resolveTies: resolveTies) else { continue }
            for item in group where item.persistentModelID != keep.persistentModelID {
                context.delete(item)
                fieldRemoved += 1
            }
        }
        if fieldRemoved > 0 { try context.save() }
        removed += fieldRemoved

        // 3) Entries.
        var entryRemoved = 0
        var entries = try context.fetch(FetchDescriptor<HistoryEntryModel>())
        var deletedEntries = Set<PersistentIdentifier>()
        for group in Dictionary(grouping: entries, by: \.id).values where group.count > 1 {
            guard let keep = keeper(of: group, stamp: \.restoreStamp, score: { entryScore($0) }, resolveTies: resolveTies) else { continue }
            for item in group where item.persistentModelID != keep.persistentModelID {
                context.delete(item)
                deletedEntries.insert(item.persistentModelID)
                entryRemoved += 1
            }
        }

        // 4) Manual mode only: entries that were duplicated and later given new ids
        //    ("ID重複を修正") still have identical contents.
        if resolveTies {
            entries = entries.filter { !deletedEntries.contains($0.persistentModelID) }
            for group in Dictionary(grouping: entries, by: { entryFingerprint($0) }).values where group.count > 1 {
                guard let keep = keeper(of: group, stamp: \.restoreStamp, score: { entryScore($0) }, resolveTies: true) else { continue }
                for item in group where item.persistentModelID != keep.persistentModelID {
                    context.delete(item)
                    entryRemoved += 1
                }
            }
        }
        if entryRemoved > 0 { try context.save() }
        removed += entryRemoved

        return removed
    }

    // MARK: Helpers

    private static func categoryScore(_ category: CategoryModel) -> Int {
        (category.entries?.count ?? 0) + (category.fields?.count ?? 0)
    }

    private static func fieldScore(_ field: FieldDefinitionModel) -> Int {
        field.category == nil ? 0 : 1
    }

    private static func entryScore(_ entry: HistoryEntryModel) -> Int {
        (entry.category == nil ? 0 : 1_000_000_000)
            + entry.photosData.count + entry.customValuesByNameData.count + entry.customValuesData.count
    }

    private static func entryFingerprint(_ entry: HistoryEntryModel) -> String {
        [
            entry.category?.id.uuidString ?? "",
            entry.categoryNameSnapshot,
            entry.categoryDefaultKeySnapshot ?? "",
            entry.dateUnknown ? "1" : "0",
            entry.isOngoing ? "1" : "0",
            entry.isActive ? "1" : "0",
            String(entry.startDate.timeIntervalSince1970),
            String(entry.endDate.timeIntervalSince1970),
            entry.url,
            entry.comment,
            entry.tags,
            entry.photos,
            entry.customValuesByNameData.base64EncodedString(),
            entry.customValuesData.base64EncodedString(),
            entry.photosData.base64EncodedString()
        ].joined(separator: "|")
    }

    /// The copy a restore should update: newest stamp first, then the richest copy.
    private static func preferredCopy<T>(_ items: [T], stamp: (T) -> Date?, score: (T) -> Int) -> T? {
        items.max { lhs, rhs in
            let left = stamp(lhs) ?? .distantPast
            let right = stamp(rhs) ?? .distantPast
            if left != right { return left < right }
            return score(lhs) < score(rhs)
        }
    }

    /// The copy to keep when removing duplicates, or `nil` if the choice is not deterministic
    /// across devices and ties must not be resolved.
    private static func keeper<T>(of items: [T], stamp: (T) -> Date?, score: (T) -> Int, resolveTies: Bool) -> T? {
        let sorted = items.sorted { lhs, rhs in
            let left = stamp(lhs) ?? .distantPast
            let right = stamp(rhs) ?? .distantPast
            if left != right { return left > right }
            return score(lhs) > score(rhs)
        }
        guard let first = sorted.first else { return nil }
        if !resolveTies, sorted.count > 1, stamp(sorted[0]) == stamp(sorted[1]) {
            return nil
        }
        return first
    }
}

/// One-time move of existing photos out of the SQLite file into external storage.
///
/// Entries are processed in small batches, each in its own `ModelContext`, so photo data
/// is released from memory after every save. Already-moved entries are skipped, so the
/// operation can be interrupted and run again safely.
enum PhotoStorageMigration {
    static let batchSize = 10

    /// - Returns: The number of entries whose photos were rewritten.
    @MainActor
    static func run(container: ModelContainer, progress: (_ done: Int, _ total: Int) -> Void) async throws -> Int {
        let ids = try ModelContext(container).fetchIdentifiers(FetchDescriptor<HistoryEntryModel>())
        var moved = 0
        var index = 0
        progress(0, ids.count)

        while index < ids.count {
            let batch = ids[index..<min(index + batchSize, ids.count)]
            let context = ModelContext(container)
            context.autosaveEnabled = false
            for id in batch {
                guard let entry = context.model(for: id) as? HistoryEntryModel else { continue }
                if entry.externalizePhotosIfNeeded() {
                    moved += 1
                }
            }
            if context.hasChanges {
                try context.save()
            }
            index += batch.count
            progress(index, ids.count)
            // Let the UI update and keep the main thread responsive.
            await Task.yield()
        }
        return moved
    }
}

/// Watches the CloudKit mirroring events that SwiftData's underlying
/// `NSPersistentCloudKitContainer` posts, so the app can hold off automatic local
/// repairs (default-category seeding, field repair, auto backup, duplicate cleanup)
/// until the initial iCloud import has finished.
///
/// Without this, a device that starts with an empty store creates default categories
/// and default fields with new ids while the real ones are still downloading. Those
/// records are uploaded to iCloud and show up as duplicates on every device.
@MainActor
final class CloudSyncMonitor {
    static let shared = CloudSyncMonitor()

    /// If no import has started within this time (iCloud off, offline, setup failure),
    /// local repairs are allowed so a first-time user still gets default categories.
    /// On a fresh install CloudKit setup can take well over a minute before the first
    /// import starts, so this is deliberately long.
    private static let noImportTimeout: TimeInterval = 300
    /// Upper bound for waiting on an import that keeps failing.
    private static let failedImportTimeout: TimeInterval = 180
    /// Upper bound for waiting on the first import when CloudKit setup succeeded.
    private static let setupSucceededImportTimeout: TimeInterval = 30 * 60

    private let launchDate = Date()
    private var observer: NSObjectProtocol?
    private(set) var didFinishInitialImport = false
    private(set) var isImporting = false
    private var didStartImport = false
    private var didLogReady = false
    /// Set when any CloudKit event (setup/import/export) has been observed. Used only for logging.
    var didSeeAnyEvent = false
    /// Set when the CloudKit `setup` event finished successfully (iCloud reachable).
    var didSetupSucceed = false

    private init() {}

    /// Call before the model container is created so no early event is missed.
    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            let typeName: String
            switch event.type {
            case .setup: typeName = "setup"
            case .import: typeName = "import"
            case .export: typeName = "export"
            @unknown default: typeName = "unknown"
            }
            let finished = event.endDate != nil
            let succeeded = event.succeeded
            let errorText = event.error?.localizedDescription
            print("MyHistoryCloudSync: event=\(typeName) finished=\(finished) succeeded=\(succeeded) error=\(errorText ?? "-")")
            MainActor.assumeIsolated {
                CloudSyncMonitor.shared.didSeeAnyEvent = true
                if event.type == .setup && finished && succeeded {
                    CloudSyncMonitor.shared.didSetupSucceed = true
                }
                if event.type == .import {
                    CloudSyncMonitor.shared.handleImportEvent(finished: finished, succeeded: succeeded, errorText: errorText)
                }
            }
        }
    }

    private func handleImportEvent(finished: Bool, succeeded: Bool, errorText: String?) {
        didStartImport = true
        isImporting = !finished
        guard finished else { return }
        if succeeded {
            if !didFinishInitialImport {
                AuditLogStore.append("CloudSync initial import finished")
                print("MyHistoryCloudSync: initial import finished")
            }
            didFinishInitialImport = true
        } else {
            print("MyHistoryCloudSync: import failed \(errorText ?? "")")
        }
    }

    /// `true` when it is safe to create or repair data locally.
    var isReadyForLocalRepairs: Bool {
        let ready = computeReady()
        if ready && !didLogReady {
            didLogReady = true
            print("MyHistoryCloudSync: local repairs enabled (importFinished=\(didFinishInitialImport) sawAnyEvent=\(didSeeAnyEvent))")
        }
        return ready
    }

    private func computeReady() -> Bool {
        if isImporting { return false }
        if didFinishInitialImport { return true }
        // No iCloud account: nothing will ever be imported.
        if FileManager.default.ubiquityIdentityToken == nil { return true }
        let elapsed = Date().timeIntervalSince(launchDate)
        if didStartImport { return elapsed > Self.failedImportTimeout }
        // CloudKit is set up and working, so an import will come; it can be delayed for
        // many minutes. Creating defaults now would upload duplicates, so wait much longer.
        if didSetupSucceed { return elapsed > Self.setupSucceededImportTimeout }
        return elapsed > Self.noImportTimeout
    }
}

enum AuditLogStore {
    private static let folderName = "MyHistoryLogs"
    private static let fileName = "default-category-audit.log"

    static func logURL() -> URL? {
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }
        let folder = base.appendingPathComponent(folderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder.appendingPathComponent(fileName)
    }

    static func append(_ line: String) {
        guard let url = logURL() else { return }
        if let data = (line + "\n").data(using: .utf8) {
            if FileManager.default.fileExists(atPath: url.path) {
                if let handle = try? FileHandle(forWritingTo: url) {
                    defer { try? handle.close() }
                    _ = try? handle.seekToEnd()
                    try? handle.write(contentsOf: data)
                }
            } else {
                try? data.write(to: url, options: [.atomic])
            }
        }
    }

    static func readText() -> String? {
        guard let url = logURL(),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return text
    }
}


// MARK: - Data contract
//
// The world-event stock is collected and reviewed on the web admin (see `web/`), and only
// published events are exported to a JSON file on GitHub Releases. The app downloads that
// file, caches it locally and overlays the events on the timeline. Nothing is written to
// SwiftData / CloudKit, so this feature needs no CloudKit schema change.

/// A genre ("大カテゴリー") of world events. Keys must match `web/lib/genres.ts`.
struct WorldEventGenre: Codable, Hashable, Identifiable {
    var key: String
    var name: String
    var colorHex: String?

    var id: String { key }

    var color: Color {
        colorHex.flatMap { Color(hex: $0) } ?? WorldEventGenre.fallbackColor(for: key)
    }

    /// Built-in list used until the first download succeeds, and to order genres.
    static let builtIn: [WorldEventGenre] = [
        WorldEventGenre(key: "top", name: "トップニュース", colorHex: "#E53935"),
        WorldEventGenre(key: "politics_economy", name: "政治・経済", colorHex: "#3949AB"),
        WorldEventGenre(key: "conflict", name: "紛争・戦争", colorHex: "#6D4C41"),
        WorldEventGenre(key: "incident", name: "事件", colorHex: "#546E7A"),
        WorldEventGenre(key: "sports", name: "スポーツ", colorHex: "#43A047"),
        WorldEventGenre(key: "literature", name: "文化・文学・小説", colorHex: "#8E24AA"),
        WorldEventGenre(key: "movie", name: "文化・映画", colorHex: "#D81B60"),
        WorldEventGenre(key: "music_western", name: "文化・洋楽", colorHex: "#F4511E"),
        WorldEventGenre(key: "music_japanese", name: "文化・邦楽", colorHex: "#FB8C00"),
        WorldEventGenre(key: "entertainment", name: "文化・芸能", colorHex: "#EC407A"),
        WorldEventGenre(key: "science_tech", name: "科学技術・テクノロジー", colorHex: "#1E88E5"),
        WorldEventGenre(key: "invention", name: "発明・発見", colorHex: "#00ACC1"),
        WorldEventGenre(key: "new_product", name: "新製品", colorHex: "#00897B"),
        WorldEventGenre(key: "car", name: "車", colorHex: "#5E35B1"),
        WorldEventGenre(key: "infrastructure", name: "インフラ", colorHex: "#757575"),
        WorldEventGenre(key: "human_first", name: "人類初", colorHex: "#FDD835")
    ]

    static func fallbackColor(for key: String) -> Color {
        builtIn.first(where: { $0.key == key })?.colorHex.flatMap { Color(hex: $0) } ?? .purple
    }
}

/// 国内 / 海外.
enum WorldEventScope: String, Codable, CaseIterable, Identifiable {
    case domestic
    case international

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .domestic: return "国内"
        case .international: return "海外"
        }
    }
}

struct WorldEventTags: Codable, Hashable {
    var people: [String] = []
    var regions: [String] = []
    var countries: [String] = []
    var cities: [String] = []
    var keywords: [String] = []

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        people = try container.decodeIfPresent([String].self, forKey: .people) ?? []
        regions = try container.decodeIfPresent([String].self, forKey: .regions) ?? []
        countries = try container.decodeIfPresent([String].self, forKey: .countries) ?? []
        cities = try container.decodeIfPresent([String].self, forKey: .cities) ?? []
        keywords = try container.decodeIfPresent([String].self, forKey: .keywords) ?? []
    }

    var all: [String] { people + regions + countries + cities + keywords }
}

struct WorldEvent: Codable, Hashable, Identifiable {
    var id: String
    var year: Int
    var month: Int?
    var day: Int?
    var scope: WorldEventScope
    var genres: [String]
    var title: String
    var summary: String
    var sourceUrls: [String]
    /// Representative image (https). Only the URL is delivered; the image is loaded from there.
    var imageUrl: String?
    /// Page the image was taken from (shown as the credit link).
    var imageSourceUrl: String?
    var tags: WorldEventTags

    private enum CodingKeys: String, CodingKey {
        case id, year, month, day, scope, genres, title, summary, sourceUrls, imageUrl, imageSourceUrl, tags
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        year = try container.decode(Int.self, forKey: .year)
        month = try container.decodeIfPresent(Int.self, forKey: .month)
        day = try container.decodeIfPresent(Int.self, forKey: .day)
        let rawScope = try container.decodeIfPresent(String.self, forKey: .scope) ?? ""
        scope = WorldEventScope(rawValue: rawScope) ?? .international
        genres = try container.decodeIfPresent([String].self, forKey: .genres) ?? []
        title = try container.decode(String.self, forKey: .title)
        summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
        sourceUrls = try container.decodeIfPresent([String].self, forKey: .sourceUrls) ?? []
        imageUrl = try container.decodeIfPresent(String.self, forKey: .imageUrl)
        imageSourceUrl = try container.decodeIfPresent(String.self, forKey: .imageSourceUrl)
        tags = try container.decodeIfPresent(WorldEventTags.self, forKey: .tags) ?? WorldEventTags()
    }

    /// "1964年10月10日" / "1964年10月" / "1964年".
    var dateText: String {
        var text = "\(year)年"
        if let month {
            text += "\(month)月"
            if let day { text += "\(day)日" }
        }
        return text
    }

    /// `imageUrl` as a URL, https only (the app does not load plain http).
    var imageURL: URL? {
        guard let imageUrl, let url = URL(string: imageUrl), url.scheme?.lowercased() == "https" else { return nil }
        return url
    }

    var imageSourceURL: URL? {
        imageSourceUrl.flatMap { URL(string: $0) }
    }

    /// Sort key inside a year: unknown month/day sort first.
    var sortKey: Int { year * 10_000 + (month ?? 0) * 100 + (day ?? 0) }

    func matches(keyword: String) -> Bool {
        guard !keyword.isEmpty else { return true }
        let haystack = ([title, summary] + tags.all).joined(separator: " ").lowercased()
        return haystack.contains(keyword)
    }
}

struct WorldEventStockFile: Codable {
    var schemaVersion: Int
    var generatedAt: Date?
    var genres: [WorldEventGenre]?
    var events: [WorldEvent]
}

// MARK: - Store

/// Downloads, caches and serves the published world-event stock.
@MainActor
@Observable
final class WorldEventStockStore {
    static let shared = WorldEventStockStore()

    /// Fixed release tag (a pre-release) so app releases never replace it. See `web/lib/publish.ts`.
    static let remoteURL = URL(string: "https://github.com/maoyabu/myhistory/releases/download/world-event-stock/MyHistory-WorldEventStock.json")!
    /// The stock is fetched every time the timeline is shown; this only stops re-downloading when
    /// the user switches screens back and forth. Manual refresh is always allowed. The local cache
    /// is kept only as an offline fallback.
    private static let refreshInterval: TimeInterval = 60

    private(set) var events: [WorldEvent] = []
    private(set) var genres: [WorldEventGenre] = WorldEventGenre.builtIn
    private(set) var generatedAt: Date?
    private(set) var lastFetchedAt: Date?
    private(set) var isLoading = false
    private(set) var lastErrorMessage: String?

    /// Events grouped by year for fast timeline lookups.
    private(set) var eventsByYear: [Int: [WorldEvent]] = [:]

    private init() {
        loadCache()
    }

    func genre(for key: String) -> WorldEventGenre {
        genres.first(where: { $0.key == key })
            ?? WorldEventGenre(key: key, name: key, colorHex: nil)
    }

    func refreshIfNeeded() async {
        if let lastFetchedAt, Date().timeIntervalSince(lastFetchedAt) < Self.refreshInterval, !events.isEmpty {
            return
        }
        await refresh()
    }

    /// - Returns: `true` on success.
    @discardableResult
    func refresh() async -> Bool {
        guard !isLoading else { return false }
        isLoading = true
        defer { isLoading = false }
        do {
            var request = URLRequest(url: Self.remoteURL)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            let file = try Self.decode(data)
            // Skip re-applying an unchanged stock so the timeline is not redrawn on every display.
            let unchanged = file.generatedAt == generatedAt && file.events.count == events.count && !events.isEmpty
            if !unchanged {
                apply(file)
                saveCache(data)
            }
            lastFetchedAt = Date()
            lastErrorMessage = nil
            return true
        } catch {
            lastErrorMessage = error.localizedDescription
            print("WorldEventStock: refresh failed \(error)")
            return false
        }
    }

    private func apply(_ file: WorldEventStockFile) {
        events = file.events
        if let remoteGenres = file.genres, !remoteGenres.isEmpty {
            genres = remoteGenres
        }
        generatedAt = file.generatedAt
        eventsByYear = Dictionary(grouping: file.events, by: \.year)
    }

    private static func decode(_ data: Data) throws -> WorldEventStockFile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(WorldEventStockFile.self, from: data)
    }

    // MARK: Cache

    private static func cacheURL() -> URL? {
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }
        let folder = base.appendingPathComponent("MyHistoryWorldEvents", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("stock.json")
    }

    private func loadCache() {
        guard let url = Self.cacheURL(),
              let data = try? Data(contentsOf: url),
              let file = try? Self.decode(data) else { return }
        apply(file)
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        lastFetchedAt = attributes?[.modificationDate] as? Date
    }

    private func saveCache(_ data: Data) {
        guard let url = Self.cacheURL() else { return }
        try? data.write(to: url, options: [.atomic])
    }
}

// MARK: - Display filter

/// User's choice of which world events to show on the timeline. Stored in UserDefaults.
struct WorldEventFilter: Equatable {
    var isVisible: Bool
    var scopes: Set<WorldEventScope>
    /// Selected genre keys. Empty means "no genre selected" (nothing is shown).
    var genreKeys: Set<String>

    func includes(_ event: WorldEvent) -> Bool {
        guard isVisible, scopes.contains(event.scope) else { return false }
        return event.genres.contains(where: { genreKeys.contains($0) })
    }
}

/// `@AppStorage`-backed storage for `WorldEventFilter`.
enum WorldEventFilterStorage {
    static let visibleKey = "worldEventFilter.visible"
    static let scopesKey = "worldEventFilter.scopes"
    static let genresKey = "worldEventFilter.genres"

    /// Default: show top news only, both domestic and international.
    static let defaultScopes = "domestic,international"
    static let defaultGenres = "top"

    static func decode(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map(String.init).filter { !$0.isEmpty })
    }

    static func encode(_ values: Set<String>) -> String {
        values.sorted().joined(separator: ",")
    }
}
