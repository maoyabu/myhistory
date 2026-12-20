//
//  ContentView.swift
//  My History
//
//  Created by Masayuki Oyabu on 2026/03/17.
//

import SwiftUI
import SwiftData
import ImageIO
import UniformTypeIdentifiers
import LocalAuthentication
import Photos
#if os(iOS)
import PhotosUI
import UIKit
#endif
#if os(macOS)
import AppKit
#endif

#if os(iOS)
typealias PlatformImage = UIImage
#else
typealias PlatformImage = NSImage
#endif

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
#if os(macOS)
    @Environment(\.openSettings) private var openSettings
#endif
    @Query private var categories: [CategoryModel]
    @Query private var appMeta: [AppMeta]
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var currentItem: SidebarItem = .list
    @State private var showingMenu = false
    @State private var didStartDefaultSeedLoop = false
    @State private var lastBackupAt: Date?
    @State private var lastDedupAt: Date?
    @State private var lastCategoryDedupAt: Date?
    @State private var lastSyncDedupAt: Date?
    @State private var didStartAuditLog = false
    @State private var didBootstrapAutoBackupState = false
    @State private var listFilter: CategoryFilter = .all
    @State private var listMode: ListMode = .standard
    @State private var viewResetID = UUID()

    var body: some View {
        Group {
#if os(iOS)
            if horizontalSizeClass == .compact {
                ZStack(alignment: .leading) {
                    NavigationStack {
                        DetailRootView(
                            item: currentItem,
                            categories: categories,
                            columnVisibility: $columnVisibility,
                            selectedFilter: $listFilter,
                            listMode: $listMode,
                            currentItem: $currentItem
                        )
                        .toolbar {
                            ToolbarItem(placement: .navigationBarLeading) {
                                Button {
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        showingMenu = true
                                    }
                                } label: {
                                    Image(systemName: "line.3.horizontal")
                                }
                            }
                        }
                    }

                    if showingMenu {
                        GeometryReader { proxy in
                            HStack(spacing: 0) {
                                SidebarMenuView(
                                    onSelect: { item in
                                        currentItem = item
                                        withAnimation(.easeOut(duration: 0.2)) {
                                            showingMenu = false
                                        }
                                    },
                                    listMode: $listMode
                                )
                                .frame(width: min(240, proxy.size.width * 0.68))
                                .background(.ultraThinMaterial)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                                .shadow(color: .black.opacity(0.12), radius: 12, x: 3, y: 6)
                                .padding(.leading, 8)
                                .padding(.top, 6)

                                Spacer()
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(
                                Color.black.opacity(0.001)
                                    .onTapGesture {
                                        withAnimation(.easeOut(duration: 0.2)) {
                                            showingMenu = false
                                        }
                                    }
                            )
                        }
                        .transition(.move(edge: .leading))
                    }
                }
            } else {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    sidebarList
                        .navigationTitle("")
                } detail: {
                    DetailRootView(
                        item: currentItem,
                        categories: categories,
                        columnVisibility: $columnVisibility,
                        selectedFilter: $listFilter,
                        listMode: $listMode,
                        currentItem: $currentItem
                    )
                }
                .navigationSplitViewStyle(.balanced)
            }
#else
            NavigationSplitView(columnVisibility: $columnVisibility) {
                sidebarList
                    .navigationTitle("")
            } detail: {
                DetailRootView(
                    item: currentItem,
                    categories: categories,
                    columnVisibility: $columnVisibility,
                    selectedFilter: $listFilter,
                    listMode: $listMode,
                    currentItem: $currentItem
                )
            }
            .navigationSplitViewStyle(.balanced)
#endif
        }
        .id(viewResetID)
        .appLockGate()
        .onAppear {
            seedDefaultsIfNeeded()
            bootstrapAutoBackupStateIfNeeded()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                seedDefaultsIfNeeded()
                bootstrapAutoBackupStateIfNeeded()
            }
            if newPhase == .background || newPhase == .inactive {
                persistNow("scenePhase")
                if shouldAutoBackup() {
                    performAutoBackup()
                }
            }
        }
        .task {
            guard !didStartDefaultSeedLoop else { return }
            didStartDefaultSeedLoop = true
            while !Task.isCancelled {
                seedDefaultsIfNeeded()
                removeSyncDuplicatesIfNeeded()
                if shouldAutoBackup() {
                    performAutoBackup()
                    lastBackupAt = Date()
                }
                try? await Task.sleep(for: .seconds(15))
            }
        }
        .task {
            guard !didStartAuditLog else { return }
            didStartAuditLog = true
            auditLog("AppStart", detail: "seed loop started")
        }
    }

    private var sidebarList: some View {
        List {
            sidebarButton(
                title: SidebarItem.list.title,
                systemImage: SidebarItem.list.systemImage,
                isSelected: currentItem == .list && listMode == .standard
            ) {
                listMode = .standard
                currentItem = .list
            }
            sidebarButton(
                title: ListMode.smallCard.title,
                systemImage: "rectangle.grid.2x2",
                isSelected: currentItem == .list && listMode == .smallCard
            ) {
                listMode = .smallCard
                currentItem = .list
            }
            sidebarButton(
                title: ListMode.smallList.title,
                systemImage: "list.bullet.rectangle",
                isSelected: currentItem == .list && listMode == .smallList
            ) {
                listMode = .smallList
                currentItem = .list
            }
            sidebarButton(
                title: SidebarItem.timeline.title,
                systemImage: SidebarItem.timeline.systemImage,
                isSelected: currentItem == .timeline
            ) {
                currentItem = .timeline
            }
            sidebarButton(
                title: SidebarItem.worldEvents.title,
                systemImage: SidebarItem.worldEvents.systemImage,
                isSelected: currentItem == .worldEvents
            ) {
                currentItem = .worldEvents
            }
            sidebarButton(
                title: SidebarItem.search.title,
                systemImage: SidebarItem.search.systemImage,
                isSelected: currentItem == .search
            ) {
                currentItem = .search
            }
            sidebarButton(
                title: SidebarItem.resume.title,
                systemImage: SidebarItem.resume.systemImage,
                isSelected: currentItem == .resume
            ) {
                currentItem = .resume
            }
            sidebarButton(
                title: SidebarItem.workHistory.title,
                systemImage: SidebarItem.workHistory.systemImage,
                isSelected: currentItem == .workHistory
            ) {
                currentItem = .workHistory
            }

            Divider()
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

#if os(macOS)
            // macOS: settings open in their own window (Settings scene).
            sidebarButton(
                title: SidebarItem.settings.title,
                systemImage: SidebarItem.settings.systemImage,
                isSelected: false
            ) {
                openSettings()
            }
#else
            sidebarButton(
                title: SidebarItem.settings.title,
                systemImage: SidebarItem.settings.systemImage,
                isSelected: currentItem == .settings
            ) {
                currentItem = .settings
            }
#endif
        }
        .listStyle(.sidebar)
        .safeAreaPadding(.top, 6)
    }

    private func sidebarButton(title: String, systemImage: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 12))
        .listRowBackground(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
    }

    private func performAutoBackup() {
        do {
            try BackupStore.backup(categories: categories, entries: fetchAllEntries(), in: modelContext)
        } catch {
            // Auto backup failure is non-blocking.
        }
    }

    /// Automatically removes copies that iCloud sync brings in when another device restored
    /// the same backup. Only groups with a deterministic winner (newest `restoreStamp`) are
    /// resolved, so all devices keep the same copy.
    private func removeSyncDuplicatesIfNeeded() {
        guard CloudSyncMonitor.shared.isReadyForLocalRepairs else { return }
        if let last = lastSyncDedupAt, Date().timeIntervalSince(last) < 60 {
            return
        }
        lastSyncDedupAt = Date()
        do {
            let removed = try SyncIntegrity.removeDuplicates(in: modelContext, resolveTies: false)
            if removed > 0 {
                auditLog("SyncDedup", detail: "removed=\(removed)")
                // Rebuild the view tree so no view keeps a reference to a deleted model.
                viewResetID = UUID()
            }
        } catch {
            auditLog("SyncDedupError", detail: error.localizedDescription)
        }
    }

    private func persistNow(_ reason: String) {
        do {
            try modelContext.save()
            auditLog("Save", detail: "reason=\(reason) ok")
        } catch {
            auditLog("SaveError", detail: "reason=\(reason) error=\(error.localizedDescription)")
        }
    }

    private func shouldAutoBackup() -> Bool {
        guard didBootstrapAutoBackupState else { return false }
        // Don't snapshot partially imported data.
        guard CloudSyncMonitor.shared.isReadyForLocalRepairs else { return false }
        guard !categories.isEmpty || entryCount() > 0 else { return false }

        let estimatedBytes = BackupStore.estimatedPayloadBytes(categories: categories, entries: fetchAllEntries())
        guard estimatedBytes <= BackupStore.automaticBackupSizeLimitBytes else {
            auditLog("AutoBackupSkipped", detail: "estimatedBytes=\(estimatedBytes)")
            return false
        }

        guard let lastBackupAt else { return false }
        return Date().timeIntervalSince(lastBackupAt) > 300
    }

    private func bootstrapAutoBackupStateIfNeeded() {
        guard !didBootstrapAutoBackupState else { return }
        lastBackupAt = BackupStore.latestBackupDate(in: modelContext) ?? Date()
        didBootstrapAutoBackupState = true
    }

    private func seedDefaultsIfNeeded() {
        // Wait for the initial iCloud import; otherwise defaults/fields are created with new
        // ids while the real ones are still downloading and get uploaded as duplicates.
        guard CloudSyncMonitor.shared.isReadyForLocalRepairs else { return }
        resolveAppMetaConflicts()
        let meta = appMeta.first
        let defaults = DefaultCategoryFactory.defaultCategories()
        let defaultsByKey = Dictionary(
            uniqueKeysWithValues: defaults.compactMap { category in
                category.defaultKey.map { ($0, category) }
            }
        )
        let defaultKeys = Set(defaultsByKey.keys)
        let presentKeys = Set(categories.compactMap { $0.defaultKey })
        if let meta, meta.didSeedDefaults,
           !categories.isEmpty,
           defaultKeys.isSubset(of: presentKeys) {
            for category in categories {
                if let key = category.defaultKey,
                   let template = defaultsByKey[key] {
                    restoreDefaultFieldsIfMissing(category: category, template: template)
                }
            }
            if categories.contains(where: { hasDuplicateFields($0) }) {
                categories.forEach { sanitizeCategoryFields($0) }
                persistNow("fieldDedup")
            }
            // Avoid automatic repairs that delete models while views are active.
            // Manual dedupe is provided in Settings when needed.
            return
        }
        if let meta, meta.didSeedDefaults, (categories.isEmpty || !defaultKeys.isSubset(of: presentKeys)) {
            meta.didSeedDefaults = false
            persistNow("resetSeedFlag")
        }
        if meta == nil {
            let newMeta = AppMeta(didSeedDefaults: false)
            modelContext.insert(newMeta)
        }
        auditLog("SeedStart", detail: categorySnapshot("before"))
        restoreDefaultCategoriesIfNeeded(defaultKeys: defaultKeys)

        categories.forEach { category in
            if category.defaultKey == nil, let key = DefaultCategoryFactory.defaultKey(for: category.name) {
                category.defaultKey = key
            }
            if defaultKeys.contains(category.defaultKey ?? "") {
                category.isDefault = true
                if let key = category.defaultKey,
                   let template = defaultsByKey[key] {
                    restoreDefaultFieldsIfMissing(category: category, template: template)
                }
                if category.displayFieldIDsData.isEmpty {
                    let names = DefaultCategoryFactory.defaultDisplayFieldNames(for: category.name)
                    if !names.isEmpty {
                        let ids = category.orderedFields()
                            .filter { names.contains($0.name) }
                            .map { $0.id }
                        category.setDisplayFieldIDs(ids)
                    }
                }
            }
            sanitizeCategoryFields(category)
        }

        for (key, template) in defaultsByKey {
            let existing = categories.filter { $0.defaultKey == key }
            if existing.isEmpty {
                auditLog("SeedInsert", detail: "missing defaultKey=\(key) name=\(template.name)")
                modelContext.insert(template)
            }
        }

        normalizeDefaultCategories(keys: defaultKeys)
        normalizeCategoryOrderIndicesIfNeeded()
        auditLog("SeedEnd", detail: categorySnapshot("after"))
        if let meta = appMeta.first {
            meta.didSeedDefaults = true
            meta.lastSeedAt = Date()
            persistNow("seedDefaults")
        }
    }

    private func resolveAppMetaConflicts() {
        let all = appMeta
        guard all.count > 1 else { return }

        let sorted = all.sorted { lhs, rhs in
            if let leftDate = lhs.lastSeedAt, let rightDate = rhs.lastSeedAt, leftDate != rightDate {
                return leftDate > rightDate
            }
            return metaScore(lhs) > metaScore(rhs)
        }

        guard let keep = sorted.first else { return }
        keep.id = AppMeta.sharedID

        for meta in all where meta !== keep {
            mergeAppMetaFields(into: keep, from: meta)
            if keep.lastSeedAt == nil, let otherDate = meta.lastSeedAt {
                keep.lastSeedAt = otherDate
            }
            modelContext.delete(meta)
        }
        persistNow("dedupeAppMeta")
    }

    private func mergeAppMetaFields(into target: AppMeta, from source: AppMeta) {
        if target.ownerName.isEmpty && !source.ownerName.isEmpty { target.ownerName = source.ownerName }
        if target.lastNameKana.isEmpty && !source.lastNameKana.isEmpty { target.lastNameKana = source.lastNameKana }
        if target.firstNameKana.isEmpty && !source.firstNameKana.isEmpty { target.firstNameKana = source.firstNameKana }
        if target.lastName.isEmpty && !source.lastName.isEmpty { target.lastName = source.lastName }
        if target.firstName.isEmpty && !source.firstName.isEmpty { target.firstName = source.firstName }
        if target.postalCode.isEmpty && !source.postalCode.isEmpty { target.postalCode = source.postalCode }
        if target.prefecture.isEmpty && !source.prefecture.isEmpty { target.prefecture = source.prefecture }
        if target.city.isEmpty && !source.city.isEmpty { target.city = source.city }
        if target.streetAddress.isEmpty && !source.streetAddress.isEmpty { target.streetAddress = source.streetAddress }
        if target.homePhone.isEmpty && !source.homePhone.isEmpty { target.homePhone = source.homePhone }
        if target.mobilePhone.isEmpty && !source.mobilePhone.isEmpty { target.mobilePhone = source.mobilePhone }
        if target.email.isEmpty && !source.email.isEmpty { target.email = source.email }
        if target.genderRaw == Gender.unspecified.rawValue && source.genderRaw != Gender.unspecified.rawValue {
            target.genderRaw = source.genderRaw
        }
        if target.workSummary.isEmpty && !source.workSummary.isEmpty { target.workSummary = source.workSummary }
        if target.qualifications.isEmpty && !source.qualifications.isEmpty { target.qualifications = source.qualifications }
        if target.experienceKnowledge.isEmpty && !source.experienceKnowledge.isEmpty { target.experienceKnowledge = source.experienceKnowledge }
        if target.selfPR.isEmpty && !source.selfPR.isEmpty { target.selfPR = source.selfPR }
        if target.profilePhotoData.isEmpty && !source.profilePhotoData.isEmpty { target.profilePhotoData = source.profilePhotoData }
        if target.birthDate == nil && source.birthDate != nil { target.birthDate = source.birthDate }
        if target.bloodTypeRaw == BloodType.unknown.rawValue && source.bloodTypeRaw != BloodType.unknown.rawValue {
            target.bloodTypeRaw = source.bloodTypeRaw
        }
    }

    private func metaScore(_ meta: AppMeta) -> Int {
        var score = 0
        if !meta.ownerName.isEmpty { score += 2 }
        if !meta.lastName.isEmpty { score += 2 }
        if !meta.firstName.isEmpty { score += 2 }
        if !meta.lastNameKana.isEmpty { score += 1 }
        if !meta.firstNameKana.isEmpty { score += 1 }
        if !meta.postalCode.isEmpty { score += 1 }
        if !meta.prefecture.isEmpty { score += 1 }
        if !meta.city.isEmpty { score += 1 }
        if !meta.streetAddress.isEmpty { score += 1 }
        if !meta.homePhone.isEmpty { score += 1 }
        if !meta.mobilePhone.isEmpty { score += 1 }
        if !meta.email.isEmpty { score += 1 }
        if meta.genderRaw != Gender.unspecified.rawValue { score += 1 }
        if !meta.workSummary.isEmpty { score += 2 }
        if !meta.qualifications.isEmpty { score += 1 }
        if !meta.experienceKnowledge.isEmpty { score += 1 }
        if !meta.selfPR.isEmpty { score += 2 }
        if !meta.profilePhotoData.isEmpty { score += 2 }
        if meta.birthDate != nil { score += 2 }
        if meta.bloodTypeRaw != BloodType.unknown.rawValue { score += 1 }
        if meta.lastSeedAt != nil { score += 1 }
        return score
    }


    private func repairDefaultIntegrity() {
        let defaults = DefaultCategoryFactory.defaultCategories()
        let templatesByKey = Dictionary(
            uniqueKeysWithValues: defaults.compactMap { category in
                category.defaultKey.map { ($0, category) }
            }
        )
        let defaultKeys = Set(templatesByKey.keys)
        normalizeDefaultCategories(keys: defaultKeys)
        for (key, template) in templatesByKey {
            if !categories.contains(where: { $0.defaultKey == key }) {
                modelContext.insert(template)
                auditLog("DefaultInsert", detail: "missing defaultKey=\(key) name=\(template.name)")
            }
        }
        for category in categories {
            sanitizeCategoryFields(category)
        }
        normalizeCategoryOrderIndicesIfNeeded()
    }

    private func normalizeCategoryOrderIndicesIfNeeded() {
        let ordered = uniqueCategoriesForPicker(categories)
        guard ordered.allSatisfy({ $0.orderIndex == 0 }) else { return }
        for (index, category) in ordered.enumerated() {
            category.orderIndex = index
        }
        persistNow("normalizeCategoryOrder")
    }

    private func ensureEntrySnapshotsForDefaults() {
        for entry in fetchAllEntries() {
            guard let category = entry.category, category.isDefault else { continue }
            if entry.valuesByNameSnapshot().isEmpty {
                let values = entry.valuesByName(from: category)
                if !values.isEmpty {
                    entry.applyValuesByName(values, category: category)
                } else {
                    entry.updateCategorySnapshot(category: category)
                }
            } else {
                entry.updateCategorySnapshot(category: category)
            }
        }
    }

    private func needsDefaultRepair() -> Bool {
        let defaultKeys = Set(DefaultCategoryFactory.defaultCategories().compactMap { $0.defaultKey })
        let presentKeys = Set(categories.compactMap { $0.defaultKey })
        if !defaultKeys.isSubset(of: presentKeys) {
            return true
        }
        let grouped = Dictionary(grouping: categories.compactMap { $0.defaultKey }, by: { $0 })
        if grouped.values.contains(where: { $0.count > 1 }) {
            return true
        }
        return categories.contains(where: { hasDuplicateFields($0) })
    }

    private func hasDuplicateFields(_ category: CategoryModel) -> Bool {
        guard let fields = category.fields, !fields.isEmpty else { return false }
        var seenIDs = Set<UUID>()
        var seenNames = Set<String>()
        var seenStandardKeys = Set<String>()
        for field in fields {
            if seenIDs.contains(field.id) { return true }
            seenIDs.insert(field.id)
            if field.isStandard, let key = field.standardKeyRaw {
                if seenStandardKeys.contains(key) { return true }
                seenStandardKeys.insert(key)
            } else {
                if seenNames.contains(field.name) { return true }
                seenNames.insert(field.name)
            }
        }
        return false
    }

    // Default categories are no longer rebuilt. We only sanitize duplicates to keep IDs stable.

    private func restoreDefaultCategoriesIfNeeded(defaultKeys: Set<String>) {
        let presentKeys = Set(categories.compactMap { $0.defaultKey })
        guard !defaultKeys.isSubset(of: presentKeys) else { return }
        auditLog("RestoreDefaults", detail: "missingKeys=\(defaultKeys.subtracting(presentKeys))")
        guard let payload = try? BackupStore.loadMostRecent(in: modelContext) else { return }

        var categoryMap: [UUID: CategoryModel] = categories.reduce(into: [:]) { result, category in
            if result[category.id] == nil {
                result[category.id] = category
            } else {
                auditLog("RestoreDuplicateID", detail: "categoryID=\(category.id) name=\(category.name)")
            }
        }
        for backupCategory in payload.categories where (backupCategory.defaultKey != nil) {
            guard let key = backupCategory.defaultKey, defaultKeys.contains(key) else { continue }
            let category: CategoryModel
            if let existing = categoryMap[backupCategory.id] {
                category = existing
                category.name = backupCategory.name
                category.colorHex = backupCategory.colorHex
                category.isDefault = backupCategory.isDefault
                category.defaultKey = backupCategory.defaultKey
                category.orderIndex = backupCategory.orderIndex
                category.displayFieldIDsData = backupCategory.displayFieldIDsData
            } else {
                category = CategoryModel(
                    name: backupCategory.name,
                    colorHex: backupCategory.colorHex,
                    isDefault: backupCategory.isDefault,
                    defaultKey: backupCategory.defaultKey,
                    orderIndex: backupCategory.orderIndex,
                    fields: [],
                    displayFieldIDsData: backupCategory.displayFieldIDsData
                )
                category.id = backupCategory.id
                modelContext.insert(category)
                categoryMap[category.id] = category
            }

            let restoredFields: [FieldDefinitionModel] = backupCategory.fields.map { backupField in
                let field = FieldDefinitionModel(
                    name: backupField.name,
                    type: FieldType(rawValue: backupField.typeRaw) ?? .text,
                    customTypeName: backupField.customTypeName,
                    standardKey: backupField.standardKeyRaw.flatMap { StandardFieldKey(rawValue: $0) },
                    isStandard: backupField.isStandard,
                    isRequired: backupField.isRequired,
                    orderIndex: backupField.orderIndex
                )
                field.id = backupField.id
                field.category = category
                return field
            }
            category.fields = restoredFields
            sanitizeCategoryFields(category)
        }
    }

    private func dedupeEntriesIfNeeded() {
        if let last = lastDedupAt, Date().timeIntervalSince(last) < 60 {
            return
        }
        lastDedupAt = Date()
        let entries = fetchAllEntries()
        guard entries.count > 1 else { return }

        var seen: [String: HistoryEntryModel] = [:]
        var removed = 0

        for entry in entries {
            let key = entryFingerprint(entry)
            if let existing = seen[key] {
                let keep = pickEntryToKeep(existing, entry)
                let drop = (keep.id == existing.id) ? entry : existing
                modelContext.delete(drop)
                removed += 1
            } else {
                seen[key] = entry
            }
        }

        if removed > 0 {
            persistNow("dedupeEntries")
            auditLog("EntryDedup", detail: "removed=\(removed)")
        }
    }

    private func dedupeCategoriesIfNeeded() {
        if let last = lastCategoryDedupAt, Date().timeIntervalSince(last) < 120 {
            return
        }
        lastCategoryDedupAt = Date()

        let removed = dedupeCategoriesNow(categories: categories, modelContext: modelContext)
        if removed > 0 {
            persistNow("dedupeCategories")
            auditLog("CategoryDedup", detail: "removed=\(removed)")
        }
    }

    private func entryFingerprint(_ entry: HistoryEntryModel) -> String {
        let categoryKey = entry.category?.id.uuidString
            ?? entry.categoryDefaultKeySnapshot
            ?? entry.categoryNameSnapshot
        let valuesSnapshot = entry.customValuesByNameData.base64EncodedString()
        let photosSnapshot = entry.photosData.base64EncodedString()
        let parts: [String] = [
            categoryKey,
            entry.categoryNameSnapshot,
            entry.categoryDefaultKeySnapshot ?? "",
            entry.dateUnknown ? "1" : "0",
            entry.isOngoing ? "1" : "0",
            String(entry.startDate.timeIntervalSince1970),
            String(entry.endDate.timeIntervalSince1970),
            entry.url,
            entry.comment,
            entry.tags,
            valuesSnapshot,
            photosSnapshot
        ]
        return parts.joined(separator: "|")
    }

    private func pickEntryToKeep(_ first: HistoryEntryModel, _ second: HistoryEntryModel) -> HistoryEntryModel {
        let firstScore = entryDataScore(first)
        let secondScore = entryDataScore(second)
        if firstScore == secondScore {
            return first.id.uuidString < second.id.uuidString ? first : second
        }
        return firstScore >= secondScore ? first : second
    }

    private func entryDataScore(_ entry: HistoryEntryModel) -> Int {
        entry.photosData.count + entry.customValuesByNameData.count + entry.customValuesData.count
    }

    private func normalizeDefaultCategories(keys: Set<String>) {
        let grouped = Dictionary(grouping: categories.compactMap { category -> (String, CategoryModel)? in
            guard let key = category.defaultKey, keys.contains(key) else { return nil }
            return (key, category)
        }, by: { $0.0 })

        for (key, pairs) in grouped {
            let items = pairs.map { $0.1 }
            guard let keep = items.max(by: { (lhs, rhs) in
                (lhs.entries?.count ?? 0) < (rhs.entries?.count ?? 0)
            }) else { continue }

            keep.isDefault = true
            keep.defaultKey = key
            sanitizeCategoryFields(keep)

            for item in items where item.id != keep.id {
                item.isDefault = true
                item.defaultKey = key
                // No automatic delete/merge here to avoid invalidating live models.
            }
        }
    }

    private func sanitizeCategoryFields(_ category: CategoryModel) {
        guard let fields = category.fields, !fields.isEmpty else { return }
        var seenIDs = Set<UUID>()
        var seenNames = Set<String>()
        var seenStandardKeys = Set<String>()
        var unique: [FieldDefinitionModel] = []
        for field in fields {
            if seenIDs.contains(field.id) { continue }
            if field.isStandard, let key = field.standardKeyRaw {
                if seenStandardKeys.contains(key) { continue }
                seenStandardKeys.insert(key)
            } else if seenNames.contains(field.name) {
                continue
            }
            seenIDs.insert(field.id)
            seenNames.insert(field.name)
            unique.append(field)
        }
        if unique.count != fields.count {
            category.fields = unique.sorted { $0.orderIndex < $1.orderIndex }
            auditLog("FieldDedup", detail: "category=\(category.name) before=\(fields.count) after=\(unique.count)")
        }
    }

    private func restoreDefaultFieldsIfMissing(category: CategoryModel, template: CategoryModel) {
        let templateFields = template.orderedFields()
        guard !templateFields.isEmpty else { return }
        var current = category.fields ?? []
        var seenStandardKeys = Set<String>()
        var seenNames = Set<String>()

        for field in current {
            if field.isStandard, let key = field.standardKeyRaw {
                seenStandardKeys.insert(key)
            } else {
                seenNames.insert(field.name)
            }
        }

        var appended = 0
        for field in templateFields {
            if field.isStandard, let key = field.standardKeyRaw {
                if seenStandardKeys.contains(key) { continue }
            } else if seenNames.contains(field.name) {
                continue
            }
            let clone = FieldDefinitionModel(
                name: field.name,
                type: field.type,
                customTypeName: field.customTypeName,
                standardKey: field.standardKey,
                isStandard: field.isStandard,
                isRequired: field.isRequired,
                orderIndex: current.count
            )
            clone.category = category
            current.append(clone)
            if field.isStandard, let key = field.standardKeyRaw {
                seenStandardKeys.insert(key)
            } else {
                seenNames.insert(field.name)
            }
            appended += 1
        }

        if appended > 0 {
            category.fields = current
            auditLog("FieldRestore", detail: "category=\(category.name) added=\(appended)")
        }
    }

    private func categorySnapshot(_ tag: String) -> String {
        let countsByKey = Dictionary(grouping: categories.compactMap { $0.defaultKey }, by: { $0 })
            .mapValues { $0.count }
        let total = categories.count
        let defaults = categories.filter { $0.isDefault }.count
        let keySummary = countsByKey.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: ",")
        return "\(tag) total=\(total) defaults=\(defaults) keys=[\(keySummary)]"
    }

    private func auditLog(_ event: String, detail: String) {
        let line = "[\(Date())] \(event) \(detail)"
        print("MyHistoryAudit: \(line)")
        AuditLogStore.append(line)
    }

    private func reattachUnassignedEntries() {
        let candidates = categories
        let canonicalByKey: [String: CategoryModel] = Dictionary(
            uniqueKeysWithValues: Dictionary(grouping: candidates.compactMap { category -> (String, CategoryModel)? in
                guard let key = category.defaultKey else { return nil }
                return (key, category)
            }, by: { $0.0 }).compactMap { key, pairs in
                let items = pairs.map { $0.1 }
                let keep = items.max { (lhs, rhs) in
                    let leftScore = (lhs.isDefault ? 1 : 0, lhs.entries?.count ?? 0)
                    let rightScore = (rhs.isDefault ? 1 : 0, rhs.entries?.count ?? 0)
                    return leftScore < rightScore
                }
                return keep.map { (key, $0) }
            }
        )

        for entry in fetchAllEntries() where entry.category == nil {
            let snapshotValues = entry.valuesByNameSnapshot()
            if let key = entry.categoryDefaultKeySnapshot,
               let canonical = canonicalByKey[key] {
                entry.category = canonical
                if !snapshotValues.isEmpty {
                    entry.applyValuesByName(snapshotValues, category: canonical)
                } else {
                    entry.ensureValuesByNameBackfill(for: canonical)
                }
                continue
            }

            if !snapshotValues.isEmpty,
               !entry.categoryNameSnapshot.isEmpty,
               let matched = candidates.first(where: { $0.name == entry.categoryNameSnapshot }) {
                entry.category = matched
                entry.applyValuesByName(snapshotValues, category: matched)
            }
        }
    }

    private func fetchAllEntries() -> [HistoryEntryModel] {
        let descriptor = FetchDescriptor<HistoryEntryModel>()
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    private func entryCount() -> Int {
        let descriptor = FetchDescriptor<HistoryEntryModel>()
        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

}

#Preview {
    ContentView()
        .modelContainer(for: [CategoryModel.self, FieldDefinitionModel.self, HistoryEntryModel.self], inMemory: true)
}

private enum SidebarItem: String, CaseIterable, Identifiable {
    case list
    case unknownDates
    case resume
    case workHistory
    case timeline
    case worldEvents
    case search
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .list:
            return "じぶん年表一覧"
        case .unknownDates:
            return "じぶん年表（年月日不明）"
        case .resume:
            return "履歴書"
        case .workHistory:
            return "職務履歴書"
        case .timeline:
            return "年表"
        case .worldEvents:
            return "世の中の出来事"
        case .search:
            return "検索"
        case .settings:
            return "設定"
        }
    }

    var systemImage: String {
        switch self {
        case .list:
            return "list.bullet"
        case .unknownDates:
            return "calendar"
        case .resume:
            return "doc.text"
        case .workHistory:
            return "doc.richtext"
        case .timeline:
            return "chart.xyaxis.line"
        case .worldEvents:
            return "globe.asia.australia"
        case .search:
            return "magnifyingglass"
        case .settings:
            return "gearshape"
        }
    }
}

private enum ListMode: String, CaseIterable, Identifiable {
    case standard
    case smallCard
    case smallList

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard:
            return "じぶん年表一覧"
        case .smallCard:
            return "小カード"
        case .smallList:
            return "リスト"
        }
    }
}

private enum SearchRankingPeriod: String, CaseIterable, Identifiable {
    case weekly
    case monthly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weekly:
            return "週間"
        case .monthly:
            return "月間"
        }
    }
}

private struct SidebarMenuView: View {
    var onSelect: (SidebarItem) -> Void
    var listMode: Binding<ListMode>

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                listMode.wrappedValue = .standard
                onSelect(.list)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: SidebarItem.list.systemImage)
                        .frame(width: 18)
                    Text(SidebarItem.list.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
            }
            .buttonStyle(.plain)

            Button {
                listMode.wrappedValue = .smallCard
                onSelect(.list)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.grid.2x2")
                        .frame(width: 18)
                    Text(ListMode.smallCard.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
            }
            .buttonStyle(.plain)

            Button {
                listMode.wrappedValue = .smallList
                onSelect(.list)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "list.bullet.rectangle")
                        .frame(width: 18)
                    Text(ListMode.smallList.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
            }
            .buttonStyle(.plain)

            Button {
                onSelect(.timeline)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: SidebarItem.timeline.systemImage)
                        .frame(width: 18)
                    Text(SidebarItem.timeline.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
            }
            .buttonStyle(.plain)

            Button {
                onSelect(.worldEvents)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: SidebarItem.worldEvents.systemImage)
                        .frame(width: 18)
                    Text(SidebarItem.worldEvents.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
            }
            .buttonStyle(.plain)

            Button {
                onSelect(.search)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: SidebarItem.search.systemImage)
                        .frame(width: 18)
                    Text(SidebarItem.search.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
            }
            .buttonStyle(.plain)

            Button {
                onSelect(.resume)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: SidebarItem.resume.systemImage)
                        .frame(width: 18)
                    Text(SidebarItem.resume.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
            }
            .buttonStyle(.plain)

            Button {
                onSelect(.workHistory)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: SidebarItem.workHistory.systemImage)
                        .frame(width: 18)
                    Text(SidebarItem.workHistory.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
            }
            .buttonStyle(.plain)

            Divider()

            Button {
                onSelect(.settings)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: SidebarItem.settings.systemImage)
                        .frame(width: 18)
                    Text(SidebarItem.settings.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
    }
}

private struct DetailRootView: View {
    var item: SidebarItem
    var categories: [CategoryModel]
    @Binding var columnVisibility: NavigationSplitViewVisibility
    @Binding var selectedFilter: CategoryFilter
    @Binding var listMode: ListMode
    @Binding var currentItem: SidebarItem
    @Query private var appMeta: [AppMeta]

    var body: some View {
        Group {
            switch item {
            case .list:
                HistoryListView(
                    categories: categories,
                    selectedFilter: $selectedFilter,
                    isUnknownMode: false,
                    listMode: listMode
                )
            case .unknownDates:
                HistoryListView(
                    categories: categories,
                    selectedFilter: $selectedFilter,
                    isUnknownMode: true,
                    listMode: listMode
                )
            case .resume:
                ResumeView()
            case .workHistory:
                WorkHistoryDocumentPage()
            case .timeline:
                TimelineView(
                    categories: categories,
                    birthDate: appMeta.first?.birthDate
                )
            case .worldEvents:
                WorldEventsPageView(birthDate: appMeta.first?.birthDate)
            case .search:
                SearchPageView()
            case .settings:
                AppSettingsView(onDataReplaced: {
                    currentItem = .list
                    selectedFilter = .all
                })
            }
        }
    }
}

private enum CategoryFilter: Hashable {
    case all
    case unassigned
    case unknownDates
    case category(UUID)
}

private struct HistoryListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    var categories: [CategoryModel]
    @Binding var selectedFilter: CategoryFilter
    var isUnknownMode: Bool
    var listMode: ListMode

    @State private var editingEntryID: UUID?
    @State private var previewEntry: HistoryEntryModel?
    @State private var addingEntry = false
    @State private var assigningEntryID: UUID?
    @State private var assigningCategoryID: UUID?
    @State private var editingCategoryID: UUID?
    @State private var isSyncing = true
    @State private var didStartSyncCheck = false
    @State private var searchText: String = ""
    @State private var loadedEntries: [HistoryEntryModel] = []
    @State private var totalMatchingCount: Int = 0
    @State private var nextFetchOffset: Int = 0
    @State private var isLoadingPage = false
    @State private var isAutoLoadingMore = false
    @State private var lastAutoLoadAt: Date = .distantPast
    @State private var appliedSearchText: String = ""

    private let pageSize = 30

    private var shouldUseGrid: Bool {
        if listMode == .smallList {
            return false
        }
        if listMode == .smallCard {
            return true
        }
#if os(macOS)
        return true
#else
        return horizontalSizeClass == .regular
#endif
    }

    private var usesOverlayPreview: Bool {
#if os(macOS)
        true
#else
        horizontalSizeClass == .regular
#endif
    }

    private var isCompactLayout: Bool {
#if os(iOS)
        horizontalSizeClass == .compact
#else
        false
#endif
    }

    private var normalizedAppliedSearchText: String {
        normalizedSearchTerm(appliedSearchText)
    }

    private var visibleEntries: [HistoryEntryModel] {
        let keyword = normalizedAppliedSearchText
        guard !keyword.isEmpty else { return loadedEntries }
        return loadedEntries.filter { matchesSearch($0, keyword: keyword) }
    }

    private var canLoadMoreEntries: Bool {
        nextFetchOffset < totalMatchingCount
    }

    private func resetLoadedEntries() {
        loadedEntries = []
        totalMatchingCount = 0
        nextFetchOffset = 0
        previewEntry = nil
        isAutoLoadingMore = false
    }

    private func reloadEntries() {
        resetLoadedEntries()
        loadNextPage()
    }

    private func triggerAutoLoadMoreIfNeeded(currentEntryID: UUID) {
        guard canLoadMoreEntries else { return }
        guard currentEntryID == visibleEntries.last?.id else { return }
        guard !isAutoLoadingMore else { return }
        let now = Date()
        guard now.timeIntervalSince(lastAutoLoadAt) > 0.35 else { return }

        lastAutoLoadAt = now
        isAutoLoadingMore = true
        loadNextPage()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            isAutoLoadingMore = false
        }
    }

    private func loadNextPage() {
        guard !isLoadingPage else { return }
        isLoadingPage = true

        let offset = nextFetchOffset
        let page = fetchEntries(offset: offset, limit: pageSize)
        totalMatchingCount = fetchMatchingEntryCount()
        nextFetchOffset = min(totalMatchingCount, offset + page.count)
        loadedEntries.append(contentsOf: page)

        isLoadingPage = false
    }

    private func fetchEntries(offset: Int, limit: Int) -> [HistoryEntryModel] {
        var descriptor = FetchDescriptor<HistoryEntryModel>(
            predicate: entryPredicate(),
            sortBy: [SortDescriptor(\.startDate, order: .reverse)]
        )
        descriptor.fetchOffset = offset
        descriptor.fetchLimit = limit
        descriptor.includePendingChanges = true
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    private func fetchMatchingEntryCount() -> Int {
        let descriptor = FetchDescriptor<HistoryEntryModel>(
            predicate: entryPredicate(),
            sortBy: [SortDescriptor(\.startDate, order: .reverse)]
        )
        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

    private func entryPredicate() -> Predicate<HistoryEntryModel>? {
        switch selectedFilter {
        case .all:
            return #Predicate<HistoryEntryModel> { !$0.dateUnknown }
        case .unassigned:
            return #Predicate<HistoryEntryModel> { $0.category == nil && !$0.dateUnknown }
        case .unknownDates:
            return #Predicate<HistoryEntryModel> { $0.dateUnknown }
        case .category(let id):
            return #Predicate<HistoryEntryModel> { $0.category?.id == id && !$0.dateUnknown }
        }
    }

    private func fetchEntry(id: UUID) -> HistoryEntryModel? {
        let descriptor = FetchDescriptor<HistoryEntryModel>(
            predicate: #Predicate<HistoryEntryModel> { $0.id == id }
        )
        return try? modelContext.fetch(descriptor).first
    }

    private func matchesSearch(_ entry: HistoryEntryModel, keyword: String) -> Bool {
        if keyword.isEmpty { return true }
        let category = entry.category
        var terms: [String] = []
        terms.append(entry.primaryText(category: category))
        terms.append(category?.name ?? "")
        terms.append(entry.tags)
        terms.append(entry.comment)
        terms.append(entry.url)
        terms.append(contentsOf: displayTexts(for: entry, category: category))
        let haystack = terms.joined(separator: " ").lowercased()
        return haystack.contains(keyword)
    }

    var body: some View {
        let base = ZStack {
            contentContainer
            overlayPreview
        }
        base
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("じぶん年表")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .onAppear {
                reloadEntries()
            }
            .onChange(of: selectedFilter) { _, _ in
                reloadEntries()
            }
            .toolbar {
#if os(iOS)
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    addingEntry = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Color(red: 0.05, green: 0.43, blue: 0.99))
                        .clipShape(Circle())
                }
            }
#else
            ToolbarItem(placement: .primaryAction) {
                Button {
                    addingEntry = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Color(red: 0.05, green: 0.43, blue: 0.99))
                        .clipShape(Circle())
                }
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    Task { await manualSync() }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .help("同期")
            }
#endif
            }
            .sheet(isPresented: $addingEntry) {
                NavigationStack {
                    NewEntryView(categories: categories)
                }
            }
            .sheet(isPresented: Binding(get: { editingEntryID != nil }, set: { if !$0 { editingEntryID = nil } })) {
                if let entryID = editingEntryID,
                   let entry = fetchEntry(id: entryID) {
                    NavigationStack {
                        EditEntrySheet(
                            categories: uniqueCategoriesForPicker(categories),
                            entry: entry
                        ) {
                            editingEntryID = nil
                        }
                    }
                }
            }
            .sheet(isPresented: Binding(get: { previewEntry != nil && !usesOverlayPreview }, set: { if !$0 { previewEntry = nil } })) {
                if let entry = previewEntry {
                    NavigationStack {
                        HistoryPreviewView(entry: entry)
                    }
                }
            }
            .onChange(of: editingEntryID) { _, newValue in
                if newValue != nil {
                    editingCategoryID = uniqueCategoriesForPicker(categories).first?.id
                }
            }
            .sheet(isPresented: Binding(get: { assigningEntryID != nil }, set: { if !$0 { assigningEntryID = nil } })) {
                if let entryID = assigningEntryID {
                    CategoryAssignSheet(
                        categories: uniqueCategoriesForPicker(categories),
                        selectedCategoryID: $assigningCategoryID
                    ) { selectedID in
                        assignEntry(entryID: entryID, categoryID: selectedID)
                        assigningEntryID = nil
                    }
                }
            }
            .task {
                guard !didStartSyncCheck else { return }
                didStartSyncCheck = true
                await waitForInitialSync()
                reloadEntries()
            }
            .onChange(of: categories.count) { _, _ in
                Task {
                    await waitForInitialSync()
                    reloadEntries()
                }
            }
            .onAppear {
                if isUnknownMode {
                    selectedFilter = .unknownDates
                } else if selectedFilter == .unknownDates {
                    selectedFilter = .all
                }
            }
    }

    @ViewBuilder
    private var contentContainer: some View {
#if os(iOS)
        if isSyncing {
            VStack(spacing: 12) {
                ProgressView()
                Text("同期中…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            contentBody
        }
#else
        contentBody
#endif
    }

    @ViewBuilder
    private var overlayPreview: some View {
        if usesOverlayPreview,
           let entry = previewEntry {
            GeometryReader { proxy in
                ZStack {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .onTapGesture { previewEntry = nil }
                    NavigationStack {
                        HistoryPreviewView(entry: entry)
                    }
                    .frame(width: max(480, proxy.size.width * 0.8),
                           height: max(420, proxy.size.height * 0.9))
                    .background(previewBackgroundColor)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(color: .black.opacity(0.2), radius: 20, x: 0, y: 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var previewBackgroundColor: Color {
#if os(macOS)
        return Color(nsColor: NSColor.windowBackgroundColor)
#else
        return Color(uiColor: UIColor.systemBackground)
#endif
    }

    @ViewBuilder
    private var contentBody: some View {
        if shouldUseGrid {
            HistoryGridView(
                categories: uniqueCategoriesForPicker(categories),
                entries: visibleEntries,
                selectedFilter: $selectedFilter,
                isUnknownMode: isUnknownMode,
                listMode: listMode,
                isCompact: isCompactLayout,
                searchText: $searchText,
                filterCount: totalMatchingCount,
                onSearch: performListSearch,
                onEdit: { editingEntryID = $0 },
                onDelete: deleteEntry,
                onPreview: { previewEntry = $0 },
                onAssignCategory: startAssignCategory,
                onRefresh: { await manualSync() },
                canLoadMore: canLoadMoreEntries,
                onLoadMore: loadNextPage
            )
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    if isUnknownMode {
                        Text("じぶん年表（年月日不明）")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("カテゴリー", selection: $selectedFilter) {
                            Text("すべて").tag(CategoryFilter.all)
                            Text("未分類").tag(CategoryFilter.unassigned)
                            ForEach(uniqueCategoriesForPicker(categories)) { category in
                                Text(category.name).tag(CategoryFilter.category(category.id))
                            }
                        }
                        .pickerStyle(.menu)
                    }

                    Text("\(totalMatchingCount)件")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(minWidth: 48, alignment: .leading)

                    TextField("フリーワードで検索", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .disableAutocorrection(true)
#if os(iOS)
                        .textInputAutocapitalization(.never)
#endif
                        .onSubmit {
                            performListSearch()
                        }

                    Button("検索") {
                        performListSearch()
                    }
                    .buttonStyle(.borderedProminent)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)

                GeometryReader { proxy in
                    let listCardWidth = max(0, proxy.size.width - 32)
                    if listMode == .smallList {
#if os(macOS)
                        // macOS: pinned year headers; rows scroll underneath.
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                                ForEach(entryYearGroups(visibleEntries, enabled: !isUnknownMode)) { group in
                                    Section {
                                        ForEach(group.entries, id: \.id) { entry in
                                            smallListRow(for: entry)
                                                .padding(.horizontal, 16)
                                                .padding(.vertical, 6)
                                                .onAppear {
                                                    triggerAutoLoadMoreIfNeeded(currentEntryID: entry.id)
                                                }
                                            Divider()
                                                .padding(.leading, 16)
                                        }
                                    } header: {
                                        if let title = group.title {
                                            YearDividerHeader(title: title)
                                                .padding(.horizontal, 16)
                                        }
                                    }
                                }
                            }
                        }
#else
                        List {
                            ForEach(entryYearGroups(visibleEntries, enabled: !isUnknownMode)) { group in
                                Section {
                                    ForEach(group.entries, id: \.id) { entry in
                                        smallListRow(for: entry)
                                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                            .onAppear {
                                                triggerAutoLoadMoreIfNeeded(currentEntryID: entry.id)
                                            }
                                    }
                                    .onDelete { offsets in
                                        deleteEntries(offsets.map { group.entries[$0] })
                                    }
                                } header: {
                                    if let title = group.title {
                                        YearDividerHeader(title: title)
                                    }
                                }
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .refreshable {
                            await manualSync()
                        }
#endif
                    } else {
                        List {
                            ForEach(entryYearGroups(visibleEntries, enabled: !isUnknownMode)) { group in
                            Section {
                            ForEach(group.entries, id: \.id) { entry in
                                let category = entry.category
                                let photoData = entry.photoDataList()
                                let categoryName = category?.name ?? "未分類"
                                let categoryColor = category?.color ?? .gray
                                if !photoData.isEmpty {
                                    HistoryEntryCard(
                                        title: entry.primaryText(category: category),
                                        dateText: entry.dateRangeText(),
                                        details: displayTexts(for: entry, category: category),
                                        photoData: photoData,
                                        categoryName: categoryName,
                                        categoryColor: categoryColor,
                                        onEdit: { editingEntryID = entry.id },
                                        cardWidth: listCardWidth > 0 ? listCardWidth : nil,
                                        showOnlyFirstPhoto: true
                                    )
                                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                                    .listRowBackground(Color.clear)
                                    .contextMenu {
                                        Button("編集") { editingEntryID = entry.id }
                                        if entry.category == nil {
                                            Button("カテゴリーを選択") { startAssignCategory(entry.id) }
                                        }
                                        Button("削除", role: .destructive) { deleteEntry(entry) }
                                    }
                                    .onTapGesture {
                                        previewEntry = entry
                                    }
                                    .onAppear {
                                        triggerAutoLoadMoreIfNeeded(currentEntryID: entry.id)
                                    }
                                } else {
                                    HStack(alignment: .top, spacing: 12) {
                                        Circle()
                                            .fill(category?.color ?? .gray)
                                            .frame(width: 10, height: 10)
                                            .padding(.top, 6)
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(entry.primaryText(category: category))
                                                .font(.headline)
                                            Text(entry.dateRangeText())
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                            Text(categoryName)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button("編集") {
                                            editingEntryID = entry.id
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                    .padding(.vertical, 4)
                                    .onAppear {
                                        triggerAutoLoadMoreIfNeeded(currentEntryID: entry.id)
                                    }
                                }
                            }
                            .onDelete { offsets in
                                deleteEntries(offsets.map { group.entries[$0] })
                            }
                            } header: {
                                if let title = group.title {
                                    YearDividerHeader(title: title)
                                }
                            }
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
#if os(iOS)
                        .refreshable {
                            await manualSync()
                        }
#endif
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func smallListRow(for entry: HistoryEntryModel) -> some View {
        let category = entry.category
        let categoryName = category?.name ?? "未分類"
        let details = displayTexts(for: entry, category: category).joined(separator: " ")
        HStack(alignment: .top, spacing: 12) {
            if let data = entry.photoDataList().first {
#if os(iOS)
                if let image = cachedUIImage(from: data, maxPixelSize: ImageDecode.editorThumbMaxPixel, kind: "small-list") {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 88, height: 88)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
#else
                if let image = cachedNSImage(from: data, maxPixelSize: ImageDecode.editorThumbMaxPixel, kind: "small-list") {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 88, height: 88)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
#endif
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.secondary.opacity(0.15))
                    .frame(width: 88, height: 88)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(entry.primaryText(category: category))
                    .font(.headline)
                Text(entry.dateRangeText())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if !details.isEmpty {
                    Text(details)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text(categoryName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("編集") {
                editingEntryID = entry.id
            }
            .buttonStyle(.bordered)
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button("編集") { editingEntryID = entry.id }
            if entry.category == nil {
                Button("カテゴリーを選択") { startAssignCategory(entry.id) }
            }
            Button("削除", role: .destructive) { deleteEntry(entry) }
        }
        .onTapGesture {
            previewEntry = entry
        }
    }

    @MainActor
    private func waitForInitialSync() async {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if defaultsReady() {
                isSyncing = false
                return
            }
            try? await Task.sleep(for: .seconds(1))
        }
        isSyncing = false
    }

    private func defaultsReady() -> Bool {
        let requiredKeys = Set(DefaultCategoryFactory.defaultCategories().compactMap { $0.defaultKey })
        let presentKeys = Set(categories.compactMap { $0.defaultKey })
        return requiredKeys.isSubset(of: presentKeys)
    }

    @MainActor
    private func manualSync() async {
        await waitForInitialSync()
        reloadEntries()
    }

    private func performListSearch() {
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        searchText = term
        appliedSearchText = term
        guard !term.isEmpty else { return }
        persistSearchHistory(term: term, in: modelContext)
    }

    private func startAssignCategory(_ entryID: UUID) {
        assigningEntryID = entryID
        assigningCategoryID = uniqueCategoriesForPicker(categories).first?.id
    }

    private func assignEntry(entryID: UUID, categoryID: UUID?) {
        guard let categoryID,
              let category = categories.first(where: { $0.id == categoryID }),
              let entry = fetchEntry(id: entryID) else {
            return
        }
        entry.category = category
    }

    private func deleteEntries(_ targets: [HistoryEntryModel]) {
        let idsToDelete = targets.map { $0.id }
        idsToDelete.compactMap(fetchEntry).forEach { modelContext.delete($0) }
        loadedEntries.removeAll { idsToDelete.contains($0.id) }
        totalMatchingCount = max(0, totalMatchingCount - idsToDelete.count)
    }

    private func deleteEntry(_ entry: HistoryEntryModel) {
        modelContext.delete(entry)
        loadedEntries.removeAll { $0.id == entry.id }
        totalMatchingCount = max(0, totalMatchingCount - 1)
    }
}

private struct TimelineView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    @Query private var appMeta: [AppMeta]
    @Query private var entries: [HistoryEntryModel]
    var categories: [CategoryModel]
    var birthDate: Date?

    /// Categories switched off with the category tags. Empty = every category is shown.
    @State private var hiddenCategoryIDs: Set<UUID> = []
    @State private var hidesUncategorized = false
    /// Year range filter (start year of entries / year of world events). `nil` = no limit.
    @State private var filterFromYear: Int?
    @State private var filterToYear: Int?
    @State private var monthScale: Double = 3
    private let monthScaleRange = 2.0...20.0
    private let monthScaleStep = 1.0
    @State private var previewEntry: HistoryEntryModel?
    @State private var photoSize: TimelinePhotoSize = .small
    @State private var addingEntry = false
    @State private var expandedEntryID: UUID?
    @State private var editingEntryID: UUID?
    @State private var timelineContainerWidth: CGFloat = 0
    @State private var timelineAvailableWidth: CGFloat = 0
    @State private var selectedEntryForPhotos: HistoryEntryModel?
    @State private var photoPanelAssets: [PHAsset] = []
    @State private var photoPanelMessage = "カードを選択すると写真を表示します。"
    @State private var photoPanelSubtitle: String?
    @State private var photoPermissionAlertMessage = "写真へのアクセスを許可してください。"
    @State private var showPhotoPermissionAlert = false
    @State private var isPhotoPanelVisible = true
    @State private var photoPanelThumbnailSize: PhotoPanelThumbnailSize = .medium
    @State private var previewPhotoAsset: PHAsset?
    @State private var visibleEntryCount: Int = 0
    @State private var isAutoLoadingMore = false
    @State private var lastAutoLoadAt: Date = .distantPast
    @State private var timelineSearchText: String = ""
    @State private var appliedTimelineSearchText: String = ""
    @State private var expandedWorldEventID: String?
    @State private var isMyHistoryFilterExpanded = false
    @State private var isWorldEventFilterExpanded = false
    @AppStorage(WorldEventFilterStorage.visibleKey) private var worldEventsVisible = true
    @AppStorage(WorldEventFilterStorage.scopesKey) private var worldEventScopesRaw = WorldEventFilterStorage.defaultScopes
    @AppStorage(WorldEventFilterStorage.genresKey) private var worldEventGenresRaw = WorldEventFilterStorage.defaultGenres

    private let labelWidth: CGFloat = 120

    // MARK: World events (世の中の動き)

    private var worldEventStore: WorldEventStockStore { .shared }

    private var worldEventFilter: WorldEventFilter {
        WorldEventFilter(
            isVisible: worldEventsVisible,
            scopes: Set(WorldEventFilterStorage.decode(worldEventScopesRaw).compactMap(WorldEventScope.init(rawValue:))),
            genreKeys: WorldEventFilterStorage.decode(worldEventGenresRaw)
        )
    }

    /// Years for which world events are shown. Follows the loaded personal entries so that
    /// paging still works, and extends up to this year and back to the birth year.
    /// Half-open so it can be empty when the selected year range excludes everything.
    private var worldEventYearRange: Range<Int> {
        let currentYear = entryYear(Date())
        let loadedYears = filteredEntries.map { entryYear($0.startDate) }
        let birthYear = birthDate.map { entryYear($0) }
        var lower: Int
        if canLoadMoreEntries, let minLoaded = loadedYears.min() {
            lower = minLoaded
            if let filterFromYear { lower = max(lower, filterFromYear) }
        } else if let filterFromYear {
            lower = filterFromYear
        } else {
            lower = [birthYear, loadedYears.min()].compactMap { $0 }.min() ?? (currentYear - 30)
        }
        let upper = min(filterToYear ?? currentYear, currentYear)
        lower = min(lower, upper + 1)
        return lower..<(upper + 1)
    }

    private func worldEventsForYear(_ year: Int) -> [WorldEvent] {
        let filter = worldEventFilter
        guard filter.isVisible, worldEventYearRange.contains(year) else { return [] }
        let keyword = normalizedSearchTerm(appliedTimelineSearchText)
        return (worldEventStore.eventsByYear[year] ?? [])
            .filter { filter.includes($0) && $0.matches(keyword: keyword) }
            .sorted { $0.sortKey > $1.sortKey }
    }

    private var hasVisibleWorldEvents: Bool {
        worldEventYearRange.contains { !worldEventsForYear($0).isEmpty }
    }
    private let rowSpacing: CGFloat = 12

    private var isCompactLayout: Bool {
#if os(iOS)
        horizontalSizeClass == .compact || (timelineContainerWidth > 0 && timelineContainerWidth < 960)
#else
        false
#endif
    }

    /// Entries with a known date inside the selected year range (category tags not applied).
    private var yearFilteredEntries: [HistoryEntryModel] {
        let from = filterFromYear
        let to = filterToYear
        return entries.filter { entry in
            guard !entry.dateUnknown else { return false }
            let year = entryYear(entry.startDate)
            if let from, year < from { return false }
            if let to, year > to { return false }
            return true
        }
    }

    private func isCategoryVisible(_ entry: HistoryEntryModel) -> Bool {
        guard let id = entry.category?.id else { return !hidesUncategorized }
        return !hiddenCategoryIDs.contains(id)
    }

    private var categoryFilteredEntries: [HistoryEntryModel] {
        yearFilteredEntries.filter { isCategoryVisible($0) }
    }

    /// Per-category counts for the tags, within the year range and applied keyword.
    private var categoryTagCounts: (byID: [UUID: Int], uncategorized: Int, total: Int) {
        let keyword = normalizedSearchTerm(appliedTimelineSearchText)
        var byID: [UUID: Int] = [:]
        var uncategorized = 0
        var total = 0
        for entry in yearFilteredEntries where keyword.isEmpty || matchesTimelineSearch(entry, keyword: keyword) {
            total += 1
            if let id = entry.category?.id {
                byID[id, default: 0] += 1
            } else {
                uncategorized += 1
            }
        }
        return (byID, uncategorized, total)
    }

    private var timelineSelectableYears: ClosedRange<Int> {
        let currentYear = entryYear(Date())
        let entryYears = entries.filter { !$0.dateUnknown }.map { entryYear($0.startDate) }
        let lower = [
            entryYears.min(),
            birthDate.map { entryYear($0) },
            worldEventStore.eventsByYear.keys.min()
        ].compactMap { $0 }.min() ?? (currentYear - 50)
        let upper = max(entryYears.max() ?? currentYear, currentYear)
        return min(lower, upper)...upper
    }

    private var hasYearFilter: Bool {
        filterFromYear != nil || filterToYear != nil
    }

    private var allFilteredEntries: [HistoryEntryModel] {
        let keyword = normalizedSearchTerm(appliedTimelineSearchText)
        guard !keyword.isEmpty else { return categoryFilteredEntries }
        return categoryFilteredEntries.filter { matchesTimelineSearch($0, keyword: keyword) }
    }

    private var categoryFilteredCount: Int {
        categoryFilteredEntries.count
    }

    private var initialEntryLimit: Int {
        let raw = appMeta.first(where: { $0.id == AppMeta.sharedID })?.initialEntryLimit ?? 20
        return max(5, min(raw, 200))
    }

    private var filteredEntries: [HistoryEntryModel] {
        let sorted = allFilteredEntries.sorted { $0.startDate > $1.startDate }
        let count = visibleEntryCount > 0 ? visibleEntryCount : initialEntryLimit
        return Array(sorted.prefix(count))
    }

    private var canLoadMoreEntries: Bool {
        filteredEntries.count < allFilteredEntries.count
    }

    private func resetVisibleEntryCount() {
        visibleEntryCount = min(initialEntryLimit, allFilteredEntries.count)
    }

    private func loadMoreEntries() {
        let current = max(visibleEntryCount, initialEntryLimit)
        visibleEntryCount = min(allFilteredEntries.count, current + initialEntryLimit)
    }

    private func triggerAutoLoadMoreIfNeeded() {
        guard canLoadMoreEntries else { return }
        guard !isAutoLoadingMore else { return }
        let now = Date()
        guard now.timeIntervalSince(lastAutoLoadAt) > 0.35 else { return }

        lastAutoLoadAt = now
        isAutoLoadingMore = true
        loadMoreEntries()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            isAutoLoadingMore = false
        }
    }

    private func performTimelineSearch() {
        let term = timelineSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        timelineSearchText = term
        appliedTimelineSearchText = term
        resetVisibleEntryCount()
        guard !term.isEmpty else { return }
        persistSearchHistory(term: term, in: modelContext)
    }

    private func matchesTimelineSearch(_ entry: HistoryEntryModel, keyword: String) -> Bool {
        guard !keyword.isEmpty else { return true }
        let category = entry.category
        var terms: [String] = []
        terms.append(entry.primaryText(category: category))
        terms.append(category?.name ?? "")
        terms.append(entry.tags)
        terms.append(entry.comment)
        terms.append(entry.url)
        terms.append(contentsOf: displayTexts(for: entry, category: category))
        let haystack = terms.joined(separator: " ").lowercased()
        return haystack.contains(keyword)
    }

    private var timelineCategories: [CategoryModel] {
        uniqueCategoriesForPicker(categories).sorted {
            if $0.orderIndex == $1.orderIndex {
                return $0.name < $1.name
            }
            return $0.orderIndex < $1.orderIndex
        }
    }

    private var visibleCategories: [CategoryModel] {
        categories
            .filter { category in
                filteredEntries.contains { $0.category?.id == category.id }
            }
            .sorted {
                if $0.orderIndex == $1.orderIndex {
                    return $0.name < $1.name
                }
                return $0.orderIndex < $1.orderIndex
            }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !isCompactLayout, isPhotoPanelVisible {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    inspectorBackgroundColor
                        .frame(width: 324)
                        .frame(maxHeight: .infinity)
                }
                .allowsHitTesting(false)
                .ignoresSafeArea()
            }

            VStack(spacing: 0) {
                timelineControlBar

                if allFilteredEntries.isEmpty && !hasVisibleWorldEvents {
                    VStack(spacing: 8) {
                        Image(systemName: "calendar.badge.exclamationmark")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("表示できるデータがありません。")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    timelineContent
                }
            }

            if let asset = previewPhotoAsset {
                PhotoPreviewOverlay(asset: asset) {
                    previewPhotoAsset = nil
                }
                .zIndex(1000)
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        timelineContainerWidth = proxy.size.width
                    }
                    .onChange(of: proxy.size.width) { _, newValue in
                        timelineContainerWidth = newValue
                    }
            }
        }
        .safeAreaPadding(.top, 6)
        .onAppear {
            resetVisibleEntryCount()
        }
        .task {
            // Fetch the latest world events each time the timeline is shown.
            await worldEventStore.refreshIfNeeded()
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Also when returning to the app with the timeline open.
            guard newPhase == .active else { return }
            Task { await worldEventStore.refreshIfNeeded() }
        }
        .onChange(of: hiddenCategoryIDs) { _, _ in
            resetVisibleEntryCount()
        }
        .onChange(of: hidesUncategorized) { _, _ in
            resetVisibleEntryCount()
        }
        .onChange(of: filterFromYear) { _, _ in
            resetVisibleEntryCount()
        }
        .onChange(of: filterToYear) { _, _ in
            resetVisibleEntryCount()
        }
        .onChange(of: appMeta.first(where: { $0.id == AppMeta.sharedID })?.initialEntryLimit ?? 20) { _, _ in
            resetVisibleEntryCount()
        }
        .navigationTitle("年表")
#if os(macOS)
        .toolbar {
            if !isCompactLayout {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) {
                            isPhotoPanelVisible.toggle()
                        }
                    } label: {
                        Image(systemName: "sidebar.right")
                    }
                    .help(isPhotoPanelVisible ? "写真パネルを非表示" : "写真パネルを表示")
                }
            }
        }
#endif
        .sheet(isPresented: $addingEntry) {
            NavigationStack {
                NewEntryView(categories: categories)
            }
        }
        .sheet(isPresented: Binding(get: { editingEntryID != nil }, set: { if !$0 { editingEntryID = nil } })) {
            if let entryID = editingEntryID,
               let entry = entries.first(where: { $0.id == entryID }) {
                NavigationStack {
                    EditEntrySheet(
                        categories: uniqueCategoriesForPicker(categories),
                        entry: entry
                    ) {
                        editingEntryID = nil
                    }
                }
            }
        }
        .sheet(item: $previewEntry) { entry in
            HistoryPreviewView(entry: entry)
        }
        .alert("写真へのアクセスが必要です", isPresented: $showPhotoPermissionAlert) {
#if os(iOS)
            Button("設定を開く") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
#endif
            Button("OK", role: .cancel) {}
        } message: {
            Text(photoPermissionAlertMessage)
        }
    }

    private var timelineControlBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            timelineSearchRow
            if isCompactLayout {
                // Narrow screens: the year range gets its own row.
                timelineYearRangeControl
            }
            timelineCategoryTagBar
        }
        .padding(.leading, 16)
        .padding(.trailing, isCompactLayout ? 16 : 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, (!isCompactLayout && isPhotoPanelVisible) ? 324 : 0)
    }

    private func timelineYearPicker(_ title: String, selection: Binding<Int?>) -> some View {
        Picker(title, selection: selection) {
            Text(title == "開始年" ? "指定なし（最初）" : "指定なし（最新）").tag(Int?.none)
            ForEach(Array(timelineSelectableYears.reversed()), id: \.self) { year in
                Text(verbatim: "\(year)年").tag(Int?.some(year))
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
        .accessibilityLabel(title)
    }

    private var timelineYearRangeControl: some View {
        HStack(spacing: 4) {
            Image(systemName: "calendar")
                .foregroundStyle(.secondary)
            timelineYearPicker("開始年", selection: Binding(
                get: { filterFromYear },
                set: { newValue in
                    filterFromYear = newValue
                    if let newValue, let to = filterToYear, newValue > to { filterToYear = newValue }
                }
            ))
            Text("〜")
                .foregroundStyle(.secondary)
            timelineYearPicker("終了年", selection: Binding(
                get: { filterToYear },
                set: { newValue in
                    filterToYear = newValue
                    if let newValue, let from = filterFromYear, newValue < from { filterFromYear = newValue }
                }
            ))
            if hasYearFilter {
                Button {
                    filterFromYear = nil
                    filterToYear = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("期間の指定を解除")
            }
        }
    }

    /// Two collapsible filter groups: the user's own history and world events.
    private var timelineCategoryTagBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            myHistoryFilterSection
            worldEventFilterSection
        }
    }

    // MARK: じぶん年表 filter

    private var myHistoryFilterSummary: String {
        let hiddenCount = timelineCategories.filter { hiddenCategoryIDs.contains($0.id) }.count
            + (hidesUncategorized ? 1 : 0)
        return hiddenCount == 0 ? "すべて表示" : "\(hiddenCount)カテゴリー非表示"
    }

    /// Category tags: tap to show / hide each category on the timeline. Counts reflect the
    /// year range and the applied keyword.
    private var myHistoryFilterSection: some View {
        let counts = categoryTagCounts
        let allVisible = hiddenCategoryIDs.isEmpty && !hidesUncategorized
        return CollapsibleFilterSection(
            title: "じぶん年表",
            systemImage: "person.crop.circle",
            summary: myHistoryFilterSummary,
            count: categoryFilteredCount,
            isExpanded: $isMyHistoryFilterExpanded
        ) {
            SearchTagFlowLayout(spacing: 6, lineSpacing: 6) {
                FilterTagButton(
                    title: "すべて",
                    count: counts.total,
                    color: .accentColor,
                    isOn: allVisible,
                    showsEye: true
                ) {
                    hiddenCategoryIDs = []
                    hidesUncategorized = false
                }
                ForEach(timelineCategories) { category in
                    FilterTagButton(
                        title: category.name,
                        count: counts.byID[category.id] ?? 0,
                        color: category.color,
                        isOn: !hiddenCategoryIDs.contains(category.id),
                        showsEye: true
                    ) {
                        if hiddenCategoryIDs.contains(category.id) {
                            hiddenCategoryIDs.remove(category.id)
                        } else {
                            hiddenCategoryIDs.insert(category.id)
                        }
                    }
                }
                if counts.uncategorized > 0 {
                    FilterTagButton(
                        title: "未分類",
                        count: counts.uncategorized,
                        color: .gray,
                        isOn: !hidesUncategorized,
                        showsEye: true
                    ) {
                        hidesUncategorized.toggle()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: 世の中の出来事 filter

    /// World events in the shown year range that match the keyword (genre / scope not applied).
    private var worldEventsInTimelineRange: [WorldEvent] {
        let keyword = normalizedSearchTerm(appliedTimelineSearchText)
        return worldEventYearRange.flatMap { worldEventStore.eventsByYear[$0] ?? [] }
            .filter { $0.matches(keyword: keyword) }
    }

    private var visibleWorldEventCount: Int {
        let filter = worldEventFilter
        guard filter.isVisible else { return 0 }
        return worldEventsInTimelineRange.filter { filter.includes($0) }.count
    }

    private var worldEventFilterSummary: String {
        let filter = worldEventFilter
        guard filter.isVisible else { return "非表示" }
        let names = worldEventStore.genres.filter { filter.genreKeys.contains($0.key) }.map(\.name)
        var text: String
        if names.isEmpty {
            text = "カテゴリー未選択"
        } else if names.count == worldEventStore.genres.count {
            text = "すべて"
        } else if names.count <= 2 {
            text = names.joined(separator: "・")
        } else {
            text = "\(names.prefix(2).joined(separator: "・")) 他\(names.count - 2)"
        }
        if filter.scopes.count == 1, let scope = filter.scopes.first {
            text += "（\(scope.displayName)）"
        } else if filter.scopes.isEmpty {
            text += "（地域未選択）"
        }
        return text
    }

    private func toggleWorldEventKey(_ key: String, in raw: inout String) {
        var values = WorldEventFilterStorage.decode(raw)
        if values.contains(key) {
            values.remove(key)
        } else {
            values.insert(key)
        }
        raw = WorldEventFilterStorage.encode(values)
    }

    /// Genre / scope tags for the world events overlaid on the timeline (stored in
    /// UserDefaults, as before). Counts reflect the year range and keyword.
    private var worldEventFilterSection: some View {
        let filter = worldEventFilter
        let rangeEvents = worldEventsInTimelineRange
        let scopeFiltered = rangeEvents.filter { filter.scopes.contains($0.scope) }
        var genreCounts: [String: Int] = [:]
        for event in scopeFiltered {
            for key in Set(event.genres) {
                genreCounts[key, default: 0] += 1
            }
        }
        let genreMatched = rangeEvents.filter { event in
            event.genres.contains(where: { filter.genreKeys.contains($0) })
        }
        let allGenreKeys = Set(worldEventStore.genres.map(\.key))

        return CollapsibleFilterSection(
            title: "世の中の出来事",
            systemImage: "globe.asia.australia",
            summary: worldEventFilterSummary,
            count: visibleWorldEventCount,
            tint: .purple,
            isExpanded: $isWorldEventFilterExpanded
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Toggle("年表に表示", isOn: $worldEventsVisible)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .fixedSize()
                    ForEach(WorldEventScope.allCases) { scope in
                        FilterTagButton(
                            title: scope.displayName,
                            count: genreMatched.filter { $0.scope == scope }.count,
                            color: .purple,
                            isOn: filter.scopes.contains(scope)
                        ) {
                            toggleWorldEventKey(scope.rawValue, in: &worldEventScopesRaw)
                        }
                    }
                    Spacer(minLength: 0)
                    Button {
                        Task { await worldEventStore.refresh() }
                    } label: {
                        if worldEventStore.isLoading {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .buttonStyle(.borderless)
                    .disabled(worldEventStore.isLoading)
                    .help("最新の出来事を取得")
                    .accessibilityLabel("最新の出来事を取得")
                }

                SearchTagFlowLayout(spacing: 6, lineSpacing: 6) {
                    FilterTagButton(
                        title: "すべて",
                        count: scopeFiltered.count,
                        color: .accentColor,
                        isOn: !allGenreKeys.isEmpty && allGenreKeys.isSubset(of: filter.genreKeys)
                    ) {
                        // Select all; tapping again when everything is selected clears.
                        if allGenreKeys.isSubset(of: filter.genreKeys) {
                            worldEventGenresRaw = ""
                        } else {
                            worldEventGenresRaw = WorldEventFilterStorage.encode(allGenreKeys)
                        }
                    }
                    ForEach(worldEventStore.genres) { genre in
                        FilterTagButton(
                            title: genre.name,
                            count: genreCounts[genre.key] ?? 0,
                            color: genre.color,
                            isOn: filter.genreKeys.contains(genre.key)
                        ) {
                            toggleWorldEventKey(genre.key, in: &worldEventGenresRaw)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(worldEventsVisible ? 1 : 0.5)
            }
        }
    }

    private var timelineSearchRow: some View {
        HStack(spacing: 12) {
            if !isCompactLayout {
                timelineYearRangeControl
            }

            Text("\(categoryFilteredCount)件")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(minWidth: 48, alignment: .leading)

            TextField("フリーワードで検索", text: $timelineSearchText)
                .textFieldStyle(.roundedBorder)
                .disableAutocorrection(true)
#if os(iOS)
                .textInputAutocapitalization(.never)
#endif
                .onSubmit {
                    performTimelineSearch()
                }

            Button("検索") {
                performTimelineSearch()
            }
            .buttonStyle(.borderedProminent)

            Button {
                addingEntry = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Color(red: 0.05, green: 0.43, blue: 0.99))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            if !isCompactLayout, !isPhotoPanelVisible {
                photoPanelVisibilityButton
                    .padding(.trailing, 12)
            }
        }
    }

    private var photoPanelVisibilityButton: some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) {
                isPhotoPanelVisible.toggle()
            }
        } label: {
            Image(systemName: "sidebar.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isPhotoPanelVisible ? .primary : .secondary)
                .frame(width: 30, height: 30)
                .background(Color.white)
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPhotoPanelVisible ? "写真パネルを非表示" : "写真パネルを表示")
    }

    private var photoPanelHeaderControls: some View {
        HStack(spacing: 8) {
            photoPanelSizeSelector
            photoPanelVisibilityButton
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.bottom, 4)
        .frame(width: 320, alignment: .top)
        .background(inspectorBackgroundColor)
    }

    private var photoPanelSizeSelector: some View {
        HStack(spacing: 0) {
            ForEach(PhotoPanelThumbnailSize.allCases) { size in
                Button {
                    photoPanelThumbnailSize = size
                } label: {
                    Text(size.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(photoPanelThumbnailSize == size ? .white : .primary)
                        .frame(maxWidth: .infinity, minHeight: 24)
                        .background {
                            if photoPanelThumbnailSize == size {
                                Capsule().fill(Color(red: 0.21, green: 0.60, blue: 0.98))
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.white)
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.05), radius: 4, x: 0, y: 2)
        .accessibilityLabel("写真サイズ")
    }

    @ViewBuilder
    private var timelineContent: some View {
        if isCompactLayout {
            verticalTimeline
        } else {
            HStack(alignment: .top, spacing: 0) {
                verticalTimeline
                    .frame(maxWidth: .infinity)
                    .layoutPriority(1)
                if isPhotoPanelVisible {
                    Rectangle()
                        .fill(inspectorBackgroundColor)
                        .frame(width: 4)
                    VStack(spacing: 0) {
                        photoPanelHeaderControls
                        timelinePhotoPanel
                    }
                    .frame(width: 320)
                    .background(inspectorBackgroundColor)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
    }

    private var verticalTimeline: some View {
        let content = LazyVStack(alignment: .leading, spacing: 24) {
            ForEach(sortedYears, id: \.self) { year in
                let items = entriesForYear(year)
                let worldItems = worldEventsForYear(year)
                if !items.isEmpty || !worldItems.isEmpty {
                    yearSection(year: year, entries: items, worldEvents: worldItems)
                }
            }
            if canLoadMoreEntries {
                HStack {
                    Spacer(minLength: 0)
                    ProgressView()
                    Spacer(minLength: 0)
                }
                .padding(.top, 8)
                .onAppear {
                    triggerAutoLoadMoreIfNeeded()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        timelineAvailableWidth = proxy.size.width
                    }
                    .onChange(of: proxy.size.width) { _, newValue in
                        timelineAvailableWidth = newValue
                    }
            }
        )

        return Group {
            if isCompactLayout {
                ScrollView {
                    content
                }
                .clipped()
            } else {
                ScrollView {
                    content
                }
                .clipped()
            }
        }
    }

    private func requestPhotoAuthorization(_ completion: @escaping (PHAuthorizationStatus) -> Void) {
#if os(iOS)
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { newStatus in
                DispatchQueue.main.async {
                    completion(newStatus)
                }
            }
        } else {
            completion(status)
        }
#else
        let status = PHPhotoLibrary.authorizationStatus()
        if status == .notDetermined {
            PHPhotoLibrary.requestAuthorization { newStatus in
                DispatchQueue.main.async {
                    completion(newStatus)
                }
            }
        } else {
            completion(status)
        }
#endif
    }

    private func loadTimelinePhotos(for entry: HistoryEntryModel) {
        photoPanelAssets = []
        photoPanelSubtitle = nil
        photoPanelMessage = "写真を検索中..."
        requestPhotoAuthorization { status in
#if os(iOS)
            let authorized = status == .authorized || status == .limited
#else
            let authorized = status == .authorized
#endif
            guard authorized else {
                photoPanelMessage = "写真へのアクセスを許可してください。"
                photoPermissionAlertMessage = status == .restricted
                    ? "このデバイスの制限により写真へアクセスできません。"
                    : "写真ライブラリへのアクセスが拒否されています。設定で許可してください。"
                showPhotoPermissionAlert = true
                return
            }
            let result = fetchPhotoAssets(for: entry.startDate)
            photoPanelAssets = result.assets
            photoPanelSubtitle = result.subtitle
            photoPanelMessage = result.assets.isEmpty ? "該当する写真がありません。" : ""
        }
    }

    private func fetchPhotoAssets(for date: Date) -> (assets: [PHAsset], subtitle: String?) {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay

        let dayAssets = fetchAssets(from: startOfDay, to: endOfDay)
        if !dayAssets.isEmpty {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            return (dayAssets, "同日: \(formatter.string(from: date))")
        }

        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? startOfDay
        let monthEnd = calendar.date(byAdding: .month, value: 1, to: monthStart) ?? endOfDay
        let monthAssets = fetchAssets(from: monthStart, to: monthEnd)
        if !monthAssets.isEmpty {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy年M月"
            return (monthAssets, "同月: \(formatter.string(from: date))")
        }
        return ([], nil)
    }

    private func fetchAssets(from startDate: Date, to endDate: Date) -> [PHAsset] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "creationDate >= %@ AND creationDate < %@",
            startDate as NSDate,
            endDate as NSDate
        )
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let results = PHAsset.fetchAssets(with: .image, options: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(results.count)
        results.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }
        return assets
    }

    @ViewBuilder
    private var timelinePhotoPanel: some View {
        let spacing: CGFloat = 2
        let columnsCount = photoPanelThumbnailSize.columnsCount
        let panelLeadingPadding: CGFloat = 12
        let panelTrailingPadding: CGFloat = 0
        let innerWidth: CGFloat = max(0, 320 - (panelLeadingPadding + panelTrailingPadding))
        let gapsWidth = spacing * CGFloat(max(0, columnsCount - 1))
        let availableThumbWidth = max(0, innerWidth - gapsWidth)
        let rawThumbSide = availableThumbWidth / CGFloat(max(1, columnsCount))
        let thumbSide = max(CGFloat(24), floor(rawThumbSide))
        let columns = Array(repeating: GridItem(.fixed(thumbSide), spacing: spacing), count: columnsCount)

        VStack(alignment: .leading, spacing: 8) {
            if let entry = selectedEntryForPhotos {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(entry.primaryText(category: entry.category))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let subtitle = photoPanelSubtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)
                }
                if photoPanelAssets.isEmpty {
                    Text(photoPanelMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: spacing) {
                            ForEach(photoPanelAssets, id: \.localIdentifier) { asset in
                                TimelinePhotoAssetThumbnail(asset: asset, size: thumbSide)
                                    .onTapGesture {
                                        previewPhotoAsset = asset
                                    }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .background(inspectorBackgroundColor)
                }
            } else {
                Text(photoPanelMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, panelLeadingPadding)
        .padding(.trailing, panelTrailingPadding)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(inspectorBackgroundColor)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(inspectorBackgroundColor)
                .frame(width: 1)
        }
    }

    private enum PhotoPanelThumbnailSize: String, CaseIterable, Identifiable {
        case small
        case medium
        case large

        var id: String { rawValue }

        var title: String {
            switch self {
            case .small:
                return "小"
            case .medium:
                return "中"
            case .large:
                return "大"
            }
        }

        var sideLength: CGFloat {
            switch self {
            case .small:
                return 92
            case .medium:
                return 160
            case .large:
                return 220
            }
        }

        var columnsCount: Int {
            switch self {
            case .large:
                return 1
            case .medium:
                return 2
            case .small:
                return 4
            }
        }
    }

    private var inspectorBackgroundColor: Color {
        Color(red: 0.82, green: 0.82, blue: 0.82)
    }

    private struct PhotoPreviewOverlay: View {
        let asset: PHAsset
        let onDismiss: () -> Void

        @State private var image: PlatformImage?
        @State private var metadata: PhotoMetadata?

        private var isLandscape: Bool {
            let width = metadata?.pixelWidth ?? asset.pixelWidth
            let height = metadata?.pixelHeight ?? asset.pixelHeight
            return width > height
        }

        var body: some View {
            GeometryReader { proxy in
                let maxWidth = proxy.size.width
                let maxHeight = proxy.size.height
                let contentWidth = min(maxWidth * 0.92, isLandscape ? 1200 : 900)
                let contentHeight = min(maxHeight * 0.92, 1000)

                ZStack {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .onTapGesture {
                            onDismiss()
                        }

                    VStack(spacing: 0) {
                        Group {
                            if let image {
#if os(iOS)
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
#else
                                Image(nsImage: image)
                                    .resizable()
                                    .scaledToFit()
#endif
                            } else {
                                ProgressView()
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 10)
                        .padding(.top, 10)
                        .padding(.bottom, 6)

                        photoInfoSection
                    }
                    .frame(width: contentWidth, height: contentHeight)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .shadow(color: .black.opacity(0.25), radius: 24, x: 0, y: 10)
                    .contentShape(Rectangle())
                    .onTapGesture { }
                }
                .task {
                    await loadImageAndMetadata()
                }
            }
        }

        private var photoInfoSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                if let metadata {
                    PhotoInfoGrid(metadata: metadata)
                } else {
                    Text("情報を読み込み中...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.black.opacity(0.05))
        }

        @MainActor
        private func loadImageAndMetadata() async {
            if image == nil {
                let options = PHImageRequestOptions()
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .highQualityFormat
                options.resizeMode = .none

                PHImageManager.default().requestImage(
                    for: asset,
                    targetSize: PHImageManagerMaximumSize,
                    contentMode: .aspectFit,
                    options: options
                ) { result, _ in
                    if let result {
                        image = result
                    }
                }
            }

            if metadata == nil {
                metadata = await loadMetadata(for: asset)
            }
        }

        private struct PhotoInfoGrid: View {
            let metadata: PhotoMetadata

            var body: some View {
                VStack(alignment: .leading, spacing: 6) {
                    if let filename = metadata.filename {
                        Text(filename)
                            .font(.headline)
                            .lineLimit(1)
                    }

                    if let capturedAt = metadata.capturedAt {
                        Text(Self.dateTimeText(capturedAt))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 4) {
                        if let cameraModel = metadata.cameraModel {
                            PhotoInfoRow(title: "カメラ", value: cameraModel)
                        }
                        if let dimensions = metadata.dimensionsText {
                            PhotoInfoRow(title: "サイズ", value: dimensions)
                        }
                        if let fNumber = metadata.fNumberText {
                            PhotoInfoRow(title: "絞り", value: fNumber)
                        }
                        if let exposureTime = metadata.exposureTimeText {
                            PhotoInfoRow(title: "シャッター", value: exposureTime)
                        }
                        if let iso = metadata.isoText {
                            PhotoInfoRow(title: "ISO", value: iso)
                        }
                        if let focalLength = metadata.focalLengthText {
                            PhotoInfoRow(title: "焦点距離", value: focalLength)
                        }
                        if let lensModel = metadata.lensModel {
                            PhotoInfoRow(title: "レンズ", value: lensModel)
                        }
                    }
                }
            }

            private static func dateTimeText(_ date: Date) -> String {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "ja_JP")
                formatter.dateFormat = "yyyy年M月d日  HH:mm:ss"
                return formatter.string(from: date)
            }
        }

        private struct PhotoInfoRow: View {
            let title: String
            let value: String

            var body: some View {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 64, alignment: .leading)
                    Text(value)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
            }
        }

        private struct PhotoMetadata {
            var filename: String?
            var capturedAt: Date?
            var pixelWidth: Int?
            var pixelHeight: Int?
            var cameraModel: String?
            var lensModel: String?
            var fNumber: Double?
            var exposureTime: Double?
            var iso: Int?
            var focalLength: Double?

            var dimensionsText: String? {
                guard let pixelWidth, let pixelHeight else { return nil }
                return "\(pixelWidth) × \(pixelHeight)"
            }

            var fNumberText: String? {
                guard let fNumber else { return nil }
                return "ƒ\(Self.trimmedNumber(fNumber))"
            }

            var exposureTimeText: String? {
                guard let exposureTime else { return nil }
                if exposureTime >= 1 {
                    return "\(Self.trimmedNumber(exposureTime)) s"
                }
                let denom = Int(round(1.0 / max(exposureTime, 0.000_001)))
                return "1/\(denom) s"
            }

            var isoText: String? {
                guard let iso else { return nil }
                return "\(iso)"
            }

            var focalLengthText: String? {
                guard let focalLength else { return nil }
                return "\(Self.trimmedNumber(focalLength)) mm"
            }

            private static func trimmedNumber(_ value: Double) -> String {
                let formatter = NumberFormatter()
                formatter.minimumFractionDigits = 0
                formatter.maximumFractionDigits = 2
                return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
            }
        }

        private func loadMetadata(for asset: PHAsset) async -> PhotoMetadata {
            var metadata = PhotoMetadata()
            metadata.capturedAt = asset.creationDate
            metadata.pixelWidth = asset.pixelWidth
            metadata.pixelHeight = asset.pixelHeight

            let resources = PHAssetResource.assetResources(for: asset)
            metadata.filename = resources.first?.filename

            let data = await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
                let options = PHImageRequestOptions()
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .highQualityFormat
                options.resizeMode = .none

                PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                    continuation.resume(returning: data)
                }
            }

            guard let data,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            else {
                return metadata
            }

            if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                metadata.cameraModel = tiff[kCGImagePropertyTIFFModel] as? String
            }

            if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                metadata.lensModel = exif[kCGImagePropertyExifLensModel] as? String
                metadata.fNumber = exif[kCGImagePropertyExifFNumber] as? Double
                metadata.exposureTime = exif[kCGImagePropertyExifExposureTime] as? Double
                if let isoValues = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int] {
                    metadata.iso = isoValues.first
                } else if let isoValues = exif[kCGImagePropertyExifISOSpeedRatings] as? [Double] {
                    metadata.iso = isoValues.first.map { Int($0) }
                }
                metadata.focalLength = exif[kCGImagePropertyExifFocalLength] as? Double
            }

            return metadata
        }
    }

    private struct TimelinePhotoAssetThumbnail: View {
        let asset: PHAsset
        let size: CGFloat

        var body: some View {
            TimelinePhotoAssetImage(asset: asset, size: size)
                .frame(width: size, height: size)
                .clipped()
        }
    }

    private struct TimelinePhotoAssetImage: View {
        let asset: PHAsset
        let size: CGFloat
        @State private var image: PlatformImage?
        @Environment(\.displayScale) private var displayScale

        var body: some View {
            Group {
                if let image {
#if os(iOS)
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
#else
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
#endif
                } else {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.secondary.opacity(0.2))
                        .overlay(
                            ProgressView()
                                .scaleEffect(0.7)
                        )
                }
            }
            .onAppear {
                guard image == nil else { return }
                let options = PHImageRequestOptions()
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .highQualityFormat
                options.resizeMode = .fast
                let targetSize = CGSize(width: size * displayScale, height: size * displayScale)
                PHImageManager.default().requestImage(
                    for: asset,
                    targetSize: targetSize,
                    contentMode: .aspectFill,
                    options: options
                ) { result, _ in
                    if let result {
                        image = result
                    }
                }
            }
        }
    }

    private var sortedYears: [Int] {
        var years = Set(filteredEntries.map { entryYear($0.startDate) })
        if worldEventFilter.isVisible {
            for year in worldEventYearRange where worldEventStore.eventsByYear[year] != nil {
                years.insert(year)
            }
        }
        return years.sorted(by: >)
    }

    private func entriesForYear(_ year: Int) -> [HistoryEntryModel] {
        filteredEntries
            .filter { entryYear($0.startDate) == year }
            .sorted { $0.startDate > $1.startDate }
    }

    private func entryYear(_ date: Date) -> Int {
        Calendar.current.component(.year, from: date)
    }

    private func timelineDateLine(for entry: HistoryEntryModel) -> String {
        if entry.dateUnknown {
            return "年月日不明"
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        if entry.isOngoing {
            return "\(formatter.string(from: entry.startDate)) 〜 継続中"
        }
        if Calendar.current.isDate(entry.startDate, inSameDayAs: entry.endDate) {
            return formatter.string(from: entry.startDate)
        }
        return "\(formatter.string(from: entry.startDate)) 〜 \(formatter.string(from: entry.endDate))"
    }

    @ViewBuilder
    private func yearSection(year: Int, entries: [HistoryEntryModel], worldEvents: [WorldEvent]) -> some View {
        let axisColumnWidth: CGFloat = isCompactLayout ? 72 : 90
        let axisInset = axisColumnWidth / 2
        let axisColor = Color.blue.opacity(0.6)
        // Wide layout: world events (世の中の動き) on the left, personal entries on the right.
        // Compact layout: everything on the right, world events first.
        let leftWorldEvents = isCompactLayout ? [] : worldEvents
        let rightWorldEvents = isCompactLayout ? worldEvents : []
        let rightEntries = entries
        let ageText = ageLabel(for: Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)))
        let totalWidth = max(0, timelineAvailableWidth - 32)
        let available = max(0, totalWidth - axisColumnWidth)
        let leftColumnWidth = isCompactLayout ? 0 : (available > 0 ? available * 0.4 : 360)
        let rightColumnWidth = isCompactLayout ? available : (available > 0 ? available * 0.6 : 0)
        let rightContentWidth = max(0, rightColumnWidth - 16)

        HStack(alignment: .top, spacing: 0) {
            if leftWorldEvents.isEmpty {
                Color.clear.frame(width: leftColumnWidth, height: 0)
            } else {
                VStack(spacing: 16) {
                    ForEach(leftWorldEvents) { event in
                        worldEventRowCard(event, side: .left, axisColor: axisColor, axisInset: axisInset)
                    }
                }
                .frame(width: leftColumnWidth, alignment: .trailing)
                .padding(.trailing, 12)
            }

            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Text("\(String(format: "%d", year))年")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            LinearGradient(
                                colors: [Color.blue, Color.purple],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .clipShape(Capsule())
                    if let ageText {
                        Text(ageText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .offset(x: 0, y: -16)
                    }
                }

                Rectangle()
                    .fill(axisColor)
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(width: axisColumnWidth, alignment: .top)

            if rightEntries.isEmpty && rightWorldEvents.isEmpty {
                Color.clear.frame(width: rightColumnWidth, height: 0)
            } else {
                VStack(spacing: 16) {
                    ForEach(rightWorldEvents) { event in
                        worldEventRowCard(event, side: .right, axisColor: axisColor, axisInset: axisInset)
                    }
                    ForEach(rightEntries) { entry in
                        timelineRowCard(
                            entry,
                            side: .right,
                            axisColor: axisColor,
                            axisInset: axisInset,
                            isExpanded: expandedEntryID == entry.id
                        ) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                expandedEntryID = expandedEntryID == entry.id ? nil : entry.id
                            }
                        }
                    }
                }
                .frame(width: rightColumnWidth > 0 ? rightContentWidth : nil, alignment: .leading)
                .padding(.leading, 12)
                .padding(.trailing, 16)
            }
        }
    }

    private enum TimelineSide {
        case left
        case right
    }

    /// Card for a world event (世の中の動き) from the published stock.
    @ViewBuilder
    private func worldEventRowCard(
        _ event: WorldEvent,
        side: TimelineSide,
        axisColor: Color,
        axisInset: CGFloat
    ) -> some View {
        let genres = event.genres.map { worldEventStore.genre(for: $0) }
        let accentColor = genres.first?.color ?? .purple
        let isExpanded = expandedWorldEventID == event.id
        let lineAlignment: Alignment = side == .left ? .trailing : .leading
        let lineOffset: CGFloat = side == .left ? axisInset : -axisInset

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(genres) { genre in
                            Text(genre.name)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(genre.color)
                                .clipShape(Capsule())
                        }
                        Text(event.scope.displayName)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .overlay(Capsule().stroke(Color.secondary.opacity(0.4), lineWidth: 1))
                    }

                    Text(event.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(isExpanded ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(event.dateText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                if !isExpanded, let imageURL = event.imageURL {
                    WorldEventImageView(url: imageURL)
                        .frame(width: 72, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        expandedWorldEventID = isExpanded ? nil : event.id
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isExpanded ? "閉じる" : "詳しく見る")
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    WorldEventExpandedImage(event: event)
                    if !event.summary.isEmpty {
                        Text(event.summary)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    let tags = event.tags.all
                    if !tags.isEmpty {
                        Text(tags.map { "#\($0)" }.joined(separator: " "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(event.sourceUrls, id: \.self) { urlString in
                        if let url = URL(string: urlString) {
                            HStack(spacing: 6) {
                                Image(systemName: "link")
                                    .foregroundStyle(.secondary)
                                Link(url.host() ?? urlString, destination: url)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(accentColor.opacity(0.06))
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
                .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(accentColor.opacity(0.35), lineWidth: 1)
        )
        .overlay(alignment: lineAlignment) {
            ZStack(alignment: lineAlignment) {
                Rectangle()
                    .fill(axisColor)
                    .frame(width: axisInset, height: 2)
                Circle()
                    .fill(accentColor)
                    .frame(width: 12, height: 12)
            }
            .offset(x: lineOffset)
        }
    }

    @ViewBuilder
    private func timelineRowCard(
        _ entry: HistoryEntryModel,
        side: TimelineSide,
        axisColor: Color,
        axisInset: CGFloat,
        isExpanded: Bool,
        onToggle: @escaping () -> Void
    ) -> some View {
        let category = entry.category
        let photoData = entry.photoDataList()
        let categoryName = category?.name ?? "未分類"
        let displayLines = displayTexts(for: entry, category: category)
        let categoryColor = category?.color ?? .gray

        let lineWidth: CGFloat = axisInset
        let cardAlignment: Alignment = side == .left ? .trailing : .leading
        let overlayAlignment: Alignment = side == .left ? .trailing : .leading
        let lineAlignment: Alignment = side == .left ? .trailing : .leading
        let lineOffset: CGFloat = side == .left ? axisInset : -axisInset
        let firstLine = displayLines.first ?? entry.primaryText(category: category)
        let secondLine = displayLines.dropFirst().first ?? ""

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(categoryName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(categoryColor)
                        .clipShape(Capsule())

                    timelineThumbnail(photoData)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(firstLine)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if !secondLine.isEmpty {
                        Text(secondLine)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    Text(timelineDateLine(for: entry))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if let url = URL(string: entry.url), !entry.url.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "globe")
                                .foregroundStyle(.secondary)
                            Link("リンク", destination: url)
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(.blue)
                    }
                }

                Spacer()

                Button(action: onToggle) {
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Spacer()
                        Button {
                            editingEntryID = entry.id
                        } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Color(red: 0.05, green: 0.43, blue: 0.99))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    let extraLines = displayLines.dropFirst(2)
                    if !extraLines.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(extraLines), id: \.self) { line in
                                Text(line)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if !entry.comment.isEmpty {
                        Text(entry.comment)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    timelineExpandedPhotoCarousel(photoData)
                }
                .padding(.top, 6)
            }
        }
        .padding(12)
        .frame(maxWidth: side == .left ? nil : .infinity, alignment: cardAlignment)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white)
                .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(categoryColor.opacity(0.35), lineWidth: 1)
        )
        .overlay(alignment: .leading) {
            Capsule()
                .fill(categoryColor)
                .frame(width: 3)
                .padding(.vertical, 4)
        }
        .overlay(alignment: overlayAlignment) {
            ZStack(alignment: lineAlignment) {
                Rectangle()
                    .fill(axisColor)
                    .frame(width: lineWidth, height: 2)
                Circle()
                    .stroke(categoryColor, lineWidth: 3)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Color.white))
            }
            .offset(x: lineOffset)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isCompactLayout else { return }
            selectedEntryForPhotos = entry
            loadTimelinePhotos(for: entry)
        }
    }

    @ViewBuilder
    private func timelineExpandedPhotoCarousel(_ photoData: [Data]) -> some View {
        if photoData.isEmpty {
            EmptyView()
        } else {
            TimelineExpandedCarousel(photoData: photoData)
        }
    }

    private struct TimelineExpandedCarousel: View {
        var photoData: [Data]
        @State private var selectedIndex = 0
        @State private var isHovering = false

        var body: some View {
            VStack(spacing: 8) {
                GeometryReader { proxy in
                    let size = proxy.size
                    ZStack {
                        if let current = imageView(at: selectedIndex) {
                            current
                                .frame(width: size.width)
                                .shadow(color: .black.opacity(0.22), radius: 14, x: 0, y: 8)
                        }

                        HStack {
                            Button {
                                move(-1)
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 32, height: 32)
                                    .background(Color.black.opacity(0.35))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .opacity(photoData.count > 1 && shouldShowArrows ? 1 : 0)

                            Spacer()

                            Button {
                                move(1)
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 32, height: 32)
                                    .background(Color.black.opacity(0.35))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .opacity(photoData.count > 1 && shouldShowArrows ? 1 : 0)
                        }
                        .padding(.horizontal, 12)
                    }
                    .frame(width: size.width, height: size.height)
                    .contentShape(Rectangle())
#if os(macOS)
                    .onHover { hovering in
                        isHovering = hovering
                    }
#endif
                    .gesture(
                        DragGesture(minimumDistance: 20)
                            .onEnded { value in
                                if value.translation.width < -30 {
                                    move(1)
                                } else if value.translation.width > 30 {
                                    move(-1)
                                }
                            }
                    )
                }
                .frame(height: 240)

                if photoData.count > 1 {
                    HStack(spacing: 6) {
                        ForEach(photoData.indices, id: \.self) { index in
                            if index == selectedIndex {
                                Capsule()
                                    .fill(Color.blue)
                                    .frame(width: 18, height: 6)
                            } else {
                                Circle()
                                    .fill(Color.gray.opacity(0.35))
                                    .frame(width: 6, height: 6)
                            }
                        }
                    }
                }
            }
            .onAppear {
                if selectedIndex >= photoData.count {
                    selectedIndex = 0
                }
            }
        }

        private var shouldShowArrows: Bool {
#if os(macOS)
            return isHovering
#else
            return true
#endif
        }

        private func imageView(at index: Int) -> AnyView? {
            guard let data = photoData[safe: index] else { return nil }
#if os(iOS)
            if let image = cachedUIImage(from: data, maxPixelSize: 1600, kind: "timeline-expanded") {
                return AnyView(
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                )
            }
#else
            if let image = cachedNSImage(from: data, maxPixelSize: 1600, kind: "timeline-expanded") {
                return AnyView(
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                )
            }
#endif
            return nil
        }

        private func move(_ delta: Int) {
            guard !photoData.isEmpty else { return }
            let next = (selectedIndex + delta + photoData.count) % photoData.count
            withAnimation(.easeInOut(duration: 0.2)) {
                selectedIndex = next
            }
        }
    }

    @ViewBuilder
    private func timelineThumbnail(_ photoData: [Data]) -> some View {
        if let data = photoData.first {
#if os(iOS)
            if let image = cachedUIImage(from: data, maxPixelSize: 140, kind: "timeline-vertical") {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                timelineThumbnailPlaceholder
            }
#else
            if let image = cachedNSImage(from: data, maxPixelSize: 140, kind: "timeline-vertical") {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                timelineThumbnailPlaceholder
            }
#endif
        } else {
            timelineThumbnailPlaceholder
        }
    }

    private var timelineThumbnailPlaceholder: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(Color.secondary.opacity(0.15))
            .frame(width: 54, height: 54)
            .overlay(
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            )
    }

    private var sliderWidth: CGFloat {
#if os(iOS)
        return horizontalSizeClass == .compact ? 120 : 200
#else
        return 200
#endif
    }

    private func timelineAxis(range: TimelineRange) -> some View {
        let totalMonths = max(1, range.totalMonths)
        let width = CGFloat(totalMonths) * CGFloat(monthScale)
        let stepMonths = timelineLabelStepMonths(totalMonths: totalMonths)
        let labels = stride(from: 0, to: totalMonths + 1, by: stepMonths)

        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Color.secondary.opacity(0.2))
                .frame(width: width, height: 1)
                .offset(y: 16)

            ForEach(Array(labels.enumerated()), id: \.offset) { _, offset in
                let labelDate = range.date(forMonthOffset: offset)
                let labelValue = range.dateValue(forMonthOffset: offset)
                let ageText = ageLabel(for: labelValue)
                VStack(spacing: 2) {
                    Text(labelDate)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.primary)
                    if let ageText {
                        Text(ageText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Rectangle()
                        .fill(Color.secondary.opacity(0.3))
                        .frame(width: 1, height: 8)
                }
                .offset(x: CGFloat(offset) * CGFloat(monthScale))
            }
        }
        .frame(height: 40)
        .background(timelineHeaderBackgroundColor.opacity(0.8))
        .padding(.leading, labelWidth + rowSpacing)
    }

    private func timelineLabelStepMonths(totalMonths: Int) -> Int {
        let minScale = monthScaleRange.lowerBound
        let maxScale = monthScaleRange.upperBound
        let clampedScale = max(minScale, min(maxScale, monthScale))
        let t = (clampedScale - minScale) / (maxScale - minScale)
        let years = 10.0 - (9.0 * t) // min scale: 10 years, max scale: 1 year
        let stepYears = max(1, min(10, Int(round(years))))
        let stepMonths = stepYears * 12
        return max(1, min(stepMonths, totalMonths))
    }

    private func timelineRow(category: CategoryModel, range: TimelineRange) -> some View {
        let rowEntries = filteredEntries.filter { $0.category?.id == category.id }
        let totalMonths = max(1, range.totalMonths)
        let width = CGFloat(totalMonths) * CGFloat(monthScale)
        let grouped = rowGroups(entries: rowEntries, range: range, monthScale: CGFloat(monthScale), itemWidth: timelineItemWidth)
        let overlapInfo = overlapIndexMap(entries: rowEntries, range: range)

        let rowHeight = rowHeight(for: grouped.count)
        return HStack(alignment: .center, spacing: rowSpacing) {
            Text(category.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(category.color)
                .clipShape(Capsule())
                .frame(width: labelWidth, height: rowHeight, alignment: .center)

            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color.clear)
                    .frame(width: width, height: rowHeight)
                    .overlay(alignment: .bottomLeading) {
                        Rectangle()
                            .fill(category.color)
                            .frame(height: 2)
                    }

                ForEach(Array(grouped.enumerated()), id: \.offset) { rowIndex, row in
                    let rowYOffset = CGFloat(rowIndex) * rowItemHeight + rowItemPadding
                    ForEach(Array(row.enumerated()), id: \.offset) { _, entry in
                        let offset = range.monthOffset(for: entry.startDate)
                        timelineItem(entry: entry)
                            .opacity(entryOpacity(for: entry, rowIndex: rowIndex, overlapInfo: overlapInfo, range: range))
                            .offset(x: CGFloat(offset) * CGFloat(monthScale) - timelineItemInset, y: rowYOffset)
                    }
                }
            }
            .frame(height: rowHeight)
        }
    }

    private func timelineItem(entry: HistoryEntryModel) -> some View {
        let title = entry.primaryText(category: entry.category)
        return HStack(spacing: 8) {
            timelineThumbnail(for: entry)
            Text(title)
                .font(.caption2)
                .lineLimit(1)
        }
        .onTapGesture {
            previewEntry = entry
        }
    }

    @ViewBuilder
    private func timelineThumbnail(for entry: HistoryEntryModel) -> some View {
        let size = timelineThumbnailSize
        if let data = entry.photoDataList().first {
#if os(iOS)
            if let image = cachedUIImage(from: data, maxPixelSize: 220, kind: "timeline") {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
#else
            if let image = cachedNSImage(from: data, maxPixelSize: 220, kind: "timeline") {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
#endif
        } else {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.secondary.opacity(0.2))
                .frame(width: size.width, height: size.height)
        }
    }

    private func monthRange(entries: [HistoryEntryModel]) -> TimelineRange {
        let dates = entries.map { $0.startDate }
        guard let minDate = dates.min() else {
            return TimelineRange(minMonth: 0, maxMonth: 0)
        }
        let latest = max(dates.max() ?? minDate, Date())
        return TimelineRange(minDate: minDate, maxDate: latest)
    }

    private func ageLabel(for date: Date?) -> String? {
        guard let birthDate, let date else { return nil }
        let years = Calendar.current.dateComponents([.year], from: birthDate, to: date).year ?? 0
        guard years >= 0 else { return nil }
        return "\(years)才"
    }

    private var rowItemHeight: CGFloat {
        timelineThumbnailSize.height + 14
    }

    private var rowItemPadding: CGFloat {
        8
    }

    private var timelineItemInset: CGFloat {
        4
    }

    private var timelineItemWidth: CGFloat {
        timelineThumbnailSize.width + 78
    }

    private var timelineThumbnailSize: CGSize {
        let base = CGSize(width: 72, height: 48)
        return CGSize(
            width: base.width * photoSize.scale,
            height: base.height * photoSize.scale
        )
    }

    private func rowHeight(for rows: Int) -> CGFloat {
        let count = max(rows, 1)
        return rowItemPadding * 2 + rowItemHeight * CGFloat(count)
    }

    private func overlapIndexMap(entries: [HistoryEntryModel], range: TimelineRange) -> [Int: [UUID]] {
        var map: [Int: [UUID]] = [:]
        for entry in entries {
            let offset = range.monthOffset(for: entry.startDate)
            map[offset, default: []].append(entry.id)
        }
        return map
    }

    private func entryOpacity(for entry: HistoryEntryModel, rowIndex: Int, overlapInfo: [Int: [UUID]], range: TimelineRange) -> Double {
        let offset = range.monthOffset(for: entry.startDate)
        guard let ids = overlapInfo[offset], ids.count > 1 else { return 1.0 }
        return 1.0
    }

    private var timelineHeaderBackgroundColor: Color {
#if os(macOS)
        return Color(nsColor: NSColor.windowBackgroundColor)
#else
        return Color(uiColor: UIColor.systemBackground)
#endif
    }

    private func rowGroups(entries: [HistoryEntryModel], range: TimelineRange, monthScale: CGFloat, itemWidth: CGFloat) -> [[HistoryEntryModel]] {
        let sorted = entries.sorted { $0.startDate < $1.startDate }
        var rows: [[HistoryEntryModel]] = []
        var rowRanges: [[ClosedRange<CGFloat>]] = []

        for entry in sorted {
            let offset = range.monthOffset(for: entry.startDate)
            let x = CGFloat(offset) * monthScale - timelineItemInset
            let span = x...(x + itemWidth)
            var placed = false
            for index in rows.indices {
                let overlaps = rowRanges[index].contains { existing in
                    existing.overlaps(span)
                }
                if !overlaps {
                    rows[index].append(entry)
                    rowRanges[index].append(span)
                    placed = true
                    break
                }
            }
            if !placed {
                rows.append([entry])
                rowRanges.append([span])
            }
        }
        return rows
    }
}

private struct TimelineRange {
    let minMonth: Int
    let maxMonth: Int

    init(minDate: Date, maxDate: Date) {
        let calendar = Calendar.current
        let minComp = calendar.dateComponents([.year, .month], from: minDate)
        let maxComp = calendar.dateComponents([.year, .month], from: maxDate)
        let minMonthValue = (minComp.year ?? 0) * 12 + (minComp.month ?? 1) - 1
        let maxMonthValue = (maxComp.year ?? 0) * 12 + (maxComp.month ?? 1) - 1
        self.minMonth = minMonthValue
        self.maxMonth = max(maxMonthValue, minMonthValue)
    }

    init(minMonth: Int, maxMonth: Int) {
        self.minMonth = minMonth
        self.maxMonth = maxMonth
    }

    var totalMonths: Int {
        maxMonth - minMonth + 1
    }

    func monthOffset(for date: Date) -> Int {
        let calendar = Calendar.current
        let comp = calendar.dateComponents([.year, .month], from: date)
        let monthValue = (comp.year ?? 0) * 12 + (comp.month ?? 1) - 1
        return max(0, monthValue - minMonth)
    }

    func date(forMonthOffset offset: Int) -> String {
        let value = minMonth + offset
        let year = value / 12
        let month = (value % 12) + 1
        return "\(year).\(month)"
    }

    func dateValue(forMonthOffset offset: Int) -> Date? {
        let value = minMonth + offset
        let year = value / 12
        let month = (value % 12) + 1
        return Calendar.current.date(from: DateComponents(year: year, month: month, day: 1))
    }
}

private enum TimelinePhotoSize: String, CaseIterable, Identifiable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small:
            return "小"
        case .medium:
            return "中"
        case .large:
            return "大"
        }
    }

    var scale: CGFloat {
        switch self {
        case .small:
            return 1.0
        case .medium:
            return 1.5
        case .large:
            return 3.0
        }
    }
}

/// A run of consecutive entries that share the same year (entries are already sorted by date).
private struct EntryYearGroup: Identifiable {
    let id: String
    /// nil = no header (year separators disabled).
    let title: String?
    let entries: [HistoryEntryModel]
}

/// Splits date-sorted entries into year sections for the list / card views.
private func entryYearGroups(_ entries: [HistoryEntryModel], enabled: Bool) -> [EntryYearGroup] {
    guard enabled else {
        return entries.isEmpty ? [] : [EntryYearGroup(id: "all", title: nil, entries: entries)]
    }
    let calendar = Calendar.current
    var groups: [EntryYearGroup] = []
    var currentKey: String?
    var currentTitle = ""
    var bucket: [HistoryEntryModel] = []

    func flush() {
        guard let key = currentKey, !bucket.isEmpty else { return }
        // Suffix with the index so ids stay unique even if a year appears twice.
        groups.append(EntryYearGroup(id: "\(key)-\(groups.count)", title: currentTitle, entries: bucket))
    }

    for entry in entries {
        let key: String
        let title: String
        if entry.dateUnknown {
            key = "unknown"
            title = "年月日不明"
        } else {
            let year = calendar.component(.year, from: entry.startDate)
            key = String(year)
            title = "\(year)年"
        }
        if key != currentKey {
            flush()
            currentKey = key
            currentTitle = title
            bucket = []
        }
        bucket.append(entry)
    }
    flush()
    return groups
}

/// Year separator shown above each year's entries.
/// Image of a world event, loaded from the URL delivered with the stock.
/// Thumbnails stay blank-free: a failed load shows a small placeholder.
private struct WorldEventImageView: View {
    var url: URL
    var contentMode: ContentMode = .fill

    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            case .failure:
                Image(systemName: "photo")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            default:
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.primary.opacity(0.06))
        .clipped()
        .accessibilityHidden(true)
    }
}

/// Large image with the credit (source page) shown when a world event is expanded.
private struct WorldEventExpandedImage: View {
    var event: WorldEvent

    var body: some View {
        if let url = event.imageURL {
            VStack(alignment: .leading, spacing: 4) {
                WorldEventImageView(url: url, contentMode: .fit)
                    .frame(maxWidth: 480, maxHeight: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                if let source = event.imageSourceURL {
                    Link(destination: source) {
                        Label("画像: \(source.host() ?? source.absoluteString)", systemImage: "photo")
                            .font(.caption2)
                            .lineLimit(1)
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A filter group that is collapsed by default: a header row (title, current selection
/// summary, count) that opens to reveal the filter controls.
private struct CollapsibleFilterSection<Content: View>: View {
    var title: String
    var systemImage: String
    var summary: String
    var count: Int?
    var tint: Color = .accentColor
    @Binding var isExpanded: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 12)
                    Label(title, systemImage: systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint)
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let count {
                        Text("\(count)件")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title) \(summary)")
            .accessibilityHint(isExpanded ? "タップで閉じる" : "タップで絞り込みを開く")

            if isExpanded {
                content()
                    .padding(.leading, 4)
                    .transition(.opacity)
            }
        }
    }
}

/// Tag used in the category / genre filters. Shows the count of matching items.
private struct FilterTagButton: View {
    var title: String
    var count: Int
    var color: Color
    var isOn: Bool
    var showsEye = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if showsEye {
                    Image(systemName: isOn ? "eye.fill" : "eye.slash")
                        .font(.caption2)
                } else if !isOn {
                    Circle()
                        .fill(color)
                        .frame(width: 7, height: 7)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(verbatim: "\(count)")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule().fill(isOn ? Color.white.opacity(0.25) : Color.primary.opacity(0.08))
                    )
            }
            .foregroundStyle(isOn ? Color.white : (showsEye ? Color.secondary : Color.primary))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(isOn ? color : color.opacity(0.07)))
            .overlay(Capsule().stroke(color.opacity(isOn ? 0 : 0.45), lineWidth: 1))
            .opacity(count == 0 && !isOn ? 0.45 : 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) \(count)件")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - 世の中の出来事 page

/// Browses the published world events (世の中の出来事) as a list.
///
/// Unlike the timeline (cards on both sides of a vertical axis), events are grouped into
/// compact year sections with sticky headers (year / 和暦 / age), and each year also shows
/// the user's own history from that year, so "what was happening around me" reads at a glance.
/// Filters: year range (from / to), genre, 国内/海外 and free word.
private struct WorldEventsPageView: View {
    @Environment(\.scenePhase) private var scenePhase
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    @Query private var entries: [HistoryEntryModel]
    var birthDate: Date?

    /// `nil` means "use the default" (birth year / newest year).
    @State private var fromYear: Int?
    @State private var toYear: Int?
    /// Empty means all genres.
    @State private var selectedGenreKeys: Set<String> = []
    @State private var scopeFilter: WorldEventScope?
    @State private var searchText = ""
    @State private var showsMyHistory = true
    @State private var newestFirst = true
    @State private var expandedEventIDs: Set<String> = []
    @State private var previewEntry: HistoryEntryModel?
    @State private var isGenreFilterExpanded = false

    private struct YearGroup: Identifiable {
        let year: Int
        let events: [WorldEvent]
        let myEntries: [HistoryEntryModel]
        var id: Int { year }
    }

    private var store: WorldEventStockStore { .shared }

    private var isCompactLayout: Bool {
#if os(iOS)
        horizontalSizeClass == .compact
#else
        false
#endif
    }

    // MARK: Year range

    private func year(of date: Date) -> Int {
        Calendar.current.component(.year, from: date)
    }

    private var currentYear: Int { year(of: Date()) }

    private var birthYear: Int? { birthDate.map { year(of: $0) } }

    /// Years selectable in the from / to pickers.
    private var selectableYears: ClosedRange<Int> {
        let eventYears = store.events.map(\.year)
        let upper = max(eventYears.max() ?? currentYear, currentYear)
        let lower = [eventYears.min(), birthYear].compactMap { $0 }.min() ?? (currentYear - 50)
        return min(lower, upper)...upper
    }

    private var effectiveFromYear: Int {
        let bounds = selectableYears
        let value = fromYear ?? birthYear ?? bounds.lowerBound
        return min(max(value, bounds.lowerBound), bounds.upperBound)
    }

    private var effectiveToYear: Int {
        let bounds = selectableYears
        let value = toYear ?? bounds.upperBound
        return min(max(value, bounds.lowerBound), bounds.upperBound)
    }

    private var yearRange: ClosedRange<Int> {
        min(effectiveFromYear, effectiveToYear)...max(effectiveFromYear, effectiveToYear)
    }

    private var fromYearBinding: Binding<Int> {
        Binding(
            get: { effectiveFromYear },
            set: { newValue in
                fromYear = newValue
                if newValue > effectiveToYear { toYear = newValue }
            }
        )
    }

    private var toYearBinding: Binding<Int> {
        Binding(
            get: { effectiveToYear },
            set: { newValue in
                toYear = newValue
                if newValue < effectiveFromYear { fromYear = newValue }
            }
        )
    }

    private var hasActiveFilters: Bool {
        fromYear != nil || toYear != nil || !selectedGenreKeys.isEmpty || scopeFilter != nil
            || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func resetFilters() {
        fromYear = nil
        toYear = nil
        selectedGenreKeys = []
        scopeFilter = nil
        searchText = ""
    }

    // MARK: Filtering

    /// Events matching every filter except the genre tags. Used for the per-tag counts.
    private var eventsBeforeGenreFilter: [WorldEvent] {
        let keyword = normalizedSearchTerm(searchText)
        let range = yearRange
        let scope = scopeFilter
        return store.events.filter { event in
            guard range.contains(event.year) else { return false }
            if let scope, event.scope != scope { return false }
            return event.matches(keyword: keyword)
        }
    }

    private func applyGenreFilter(_ events: [WorldEvent]) -> [WorldEvent] {
        let genres = selectedGenreKeys
        guard !genres.isEmpty else { return events }
        return events.filter { event in event.genres.contains(where: { genres.contains($0) }) }
    }

    /// Number of events per genre key within the current year / scope / keyword filter.
    private func genreCounts(in events: [WorldEvent]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for event in events {
            for key in Set(event.genres) {
                counts[key, default: 0] += 1
            }
        }
        return counts
    }

    private func isLegacyWorldEventEntry(_ entry: HistoryEntryModel) -> Bool {
        if let category = entry.category {
            return category.defaultKey == SyncIntegrity.worldEventsKey
        }
        return entry.categoryDefaultKeySnapshot == SyncIntegrity.worldEventsKey
    }

    private func endYear(of entry: HistoryEntryModel) -> Int {
        let start = year(of: entry.startDate)
        if entry.isOngoing { return max(start, currentYear) }
        return max(start, year(of: entry.endDate))
    }

    /// The user's entries whose period overlaps the selected year range.
    private var myEntriesInRange: [HistoryEntryModel] {
        let range = yearRange
        return entries.filter { entry in
            guard !entry.dateUnknown, !isLegacyWorldEventEntry(entry) else { return false }
            let start = year(of: entry.startDate)
            return start <= range.upperBound && endYear(of: entry) >= range.lowerBound
        }
    }

    /// Entries are listed under their start year; ones that began before the range are
    /// listed under the first year of the range.
    private func displayYear(for entry: HistoryEntryModel) -> Int {
        max(year(of: entry.startDate), yearRange.lowerBound)
    }

    private func makeYearGroups(from events: [WorldEvent]) -> [YearGroup] {
        let eventsByYear = Dictionary(grouping: events, by: \.year)
        let mineByYear: [Int: [HistoryEntryModel]] = showsMyHistory
            ? Dictionary(grouping: myEntriesInRange, by: { displayYear(for: $0) })
            : [:]
        let years = Set(eventsByYear.keys).union(mineByYear.keys)
            .sorted { newestFirst ? $0 > $1 : $0 < $1 }
        return years.map { year in
            YearGroup(
                year: year,
                events: (eventsByYear[year] ?? []).sorted {
                    newestFirst ? $0.sortKey > $1.sortKey : $0.sortKey < $1.sortKey
                },
                myEntries: (mineByYear[year] ?? []).sorted { $0.startDate < $1.startDate }
            )
        }
    }

    // MARK: Body

    var body: some View {
        let baseEvents = eventsBeforeGenreFilter
        let counts = genreCounts(in: baseEvents)
        let groups = makeYearGroups(from: applyGenreFilter(baseEvents))
        let eventCount = groups.reduce(0) { $0 + $1.events.count }
        let myCount = groups.reduce(0) { $0 + $1.myEntries.count }

        VStack(spacing: 0) {
            filterBar
            genreTagBar(counts: counts, totalCount: baseEvents.count)
            summaryBar(eventCount: eventCount, myCount: myCount)
            Divider()

            if store.events.isEmpty && store.isLoading {
                ProgressView("世の中の出来事を読み込み中…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.events.isEmpty {
                ContentUnavailableView {
                    Label("世の中の出来事を取得できませんでした", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(store.lastErrorMessage ?? "通信状況を確認して再読み込みしてください。")
                } actions: {
                    Button("再読み込み") {
                        Task { await store.refresh() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if groups.isEmpty {
                ContentUnavailableView {
                    Label("該当する出来事がありません", systemImage: "magnifyingglass")
                } description: {
                    Text("期間やカテゴリー、キーワードを変更してください。")
                } actions: {
                    if hasActiveFilters {
                        Button("条件をリセット") { resetFilters() }
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        ForEach(groups) { group in
                            Section {
                                yearBody(group)
                                    .padding(.horizontal, 16)
                                    .padding(.top, 10)
                                    .padding(.bottom, 20)
                            } header: {
                                yearHeader(group)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("世の中の出来事")
        .task {
            await store.refreshIfNeeded()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await store.refreshIfNeeded() }
        }
        .sheet(item: $previewEntry) { entry in
            HistoryPreviewView(entry: entry)
        }
    }

    // MARK: Filter bar

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("フリーワード（タイトル・概要・タグ）", text: $searchText)
                        .textFieldStyle(.plain)
                        .disableAutocorrection(true)
#if os(iOS)
                        .textInputAutocapitalization(.never)
#endif
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("キーワードを消去")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))

                Button {
                    Task { await store.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .disabled(store.isLoading)
                .help("最新の出来事を取得")
                .accessibilityLabel("最新の出来事を取得")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    yearRangeControl
                    Picker("国内・海外", selection: $scopeFilter) {
                        Text("国内・海外").tag(WorldEventScope?.none)
                        ForEach(WorldEventScope.allCases) { scope in
                            Text(scope.displayName).tag(WorldEventScope?.some(scope))
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()

                    Toggle(isOn: $showsMyHistory) {
                        Label("じぶん年表", systemImage: "person.crop.circle")
                    }
                    .toggleStyle(.button)
                    .help("同じ期間のじぶん年表を表示")

                    Button {
                        newestFirst.toggle()
                    } label: {
                        Label(newestFirst ? "新しい順" : "古い順", systemImage: "arrow.up.arrow.down")
                    }
                    .buttonStyle(.bordered)

                    if hasActiveFilters {
                        Button("リセット") { resetFilters() }
                            .buttonStyle(.borderless)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var yearRangeControl: some View {
        HStack(spacing: 4) {
            Image(systemName: "calendar")
                .foregroundStyle(.secondary)
            yearPicker("開始年", selection: fromYearBinding)
            Text("〜")
                .foregroundStyle(.secondary)
            yearPicker("終了年", selection: toYearBinding)
        }
    }

    private func yearPicker(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(Array(selectableYears.reversed()), id: \.self) { year in
                Text(verbatim: "\(year)年").tag(year)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
        .accessibilityLabel(title)
    }

    // MARK: Genre tags

    /// All genres as tags. Tap toggles a genre on/off; "すべて" clears the selection
    /// (no selection = every genre). Counts reflect the current year / scope / keyword filter.
    private var genreSelectionSummary: String {
        let names = store.genres.filter { selectedGenreKeys.contains($0.key) }.map(\.name)
        guard !names.isEmpty else { return "すべて" }
        if names.count <= 2 { return names.joined(separator: "・") }
        return "\(names.prefix(2).joined(separator: "・")) 他\(names.count - 2)"
    }

    /// Collapsed by default; opens to show every genre as a tag.
    private func genreTagBar(counts: [String: Int], totalCount: Int) -> some View {
        CollapsibleFilterSection(
            title: "カテゴリー",
            systemImage: "tag",
            summary: genreSelectionSummary,
            isExpanded: $isGenreFilterExpanded
        ) {
            SearchTagFlowLayout(spacing: 6, lineSpacing: 6) {
                FilterTagButton(
                    title: "すべて",
                    count: totalCount,
                    color: .accentColor,
                    isOn: selectedGenreKeys.isEmpty
                ) {
                    selectedGenreKeys = []
                }
                ForEach(store.genres) { genre in
                    FilterTagButton(
                        title: genre.name,
                        count: counts[genre.key] ?? 0,
                        color: genre.color,
                        isOn: selectedGenreKeys.contains(genre.key)
                    ) {
                        if selectedGenreKeys.contains(genre.key) {
                            selectedGenreKeys.remove(genre.key)
                        } else {
                            selectedGenreKeys.insert(genre.key)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func summaryBar(eventCount: Int, myCount: Int) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: "\(yearRange.lowerBound)年〜\(yearRange.upperBound)年")
                .font(.subheadline.weight(.semibold))
            Label("出来事 \(eventCount)件", systemImage: "globe.asia.australia")
            if showsMyHistory {
                Label("じぶん年表 \(myCount)件", systemImage: "person.crop.circle")
            }
            Spacer(minLength: 0)
            if store.isLoading {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: Year section

    private static let eraFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .japanese)
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "GGGGy年"
        return formatter
    }()

    /// e.g. "昭和60年". Uses mid-year so the era is the one covering most of the year.
    private func eraText(for year: Int) -> String? {
        var components = DateComponents()
        components.year = year
        components.month = 7
        components.day = 1
        guard let date = Calendar(identifier: .gregorian).date(from: components) else { return nil }
        return Self.eraFormatter.string(from: date)
    }

    private func ageText(for year: Int) -> String? {
        guard let birthYear else { return nil }
        let age = year - birthYear
        if age < 0 { return nil }
        return age == 0 ? "誕生" : "\(age)歳"
    }

    private func yearHeader(_ group: YearGroup) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: "\(group.year)")
                .font(.title2.weight(.bold))
                .monospacedDigit()
            if let era = eraText(for: group.year) {
                Text(era)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let age = ageText(for: group.year) {
                Text(age)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.12))
                    .clipShape(Capsule())
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                if !group.events.isEmpty {
                    Label("\(group.events.count)", systemImage: "globe.asia.australia")
                }
                if !group.myEntries.isEmpty {
                    Label("\(group.myEntries.count)", systemImage: "person.crop.circle")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    @ViewBuilder
    private func yearBody(_ group: YearGroup) -> some View {
        if isCompactLayout {
            VStack(alignment: .leading, spacing: 10) {
                if !group.myEntries.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(group.myEntries) { entry in
                                myEntryChip(entry, groupYear: group.year)
                                    .frame(width: 220)
                            }
                        }
                    }
                }
                if !group.events.isEmpty {
                    eventList(group.events)
                }
            }
        } else {
            // Wide layout: world events on the left, the user's own history on the right.
            HStack(alignment: .top, spacing: 16) {
                Group {
                    if group.events.isEmpty {
                        Text("この年の出来事はありません")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                            .padding(.vertical, 8)
                    } else {
                        eventList(group.events)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if showsMyHistory {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("じぶん年表")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        if group.myEntries.isEmpty {
                            Text("—")
                                .font(.subheadline)
                                .foregroundStyle(.tertiary)
                        } else {
                            ForEach(group.myEntries) { entry in
                                myEntryChip(entry, groupYear: group.year)
                            }
                        }
                    }
                    .frame(width: 280, alignment: .leading)
                }
            }
        }
    }

    // MARK: World event rows

    private func eventList(_ events: [WorldEvent]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                if index > 0 {
                    Divider()
                        .padding(.leading, 74)
                }
                eventRow(event)
            }
        }
        .background(Color.primary.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    /// "10/10" / "10月" / "—" (date column inside a year section).
    private func shortDateText(_ event: WorldEvent) -> String {
        guard let month = event.month else { return "—" }
        if let day = event.day { return "\(month)/\(day)" }
        return "\(month)月"
    }

    private func eventRow(_ event: WorldEvent) -> some View {
        let genres = event.genres.map { store.genre(for: $0) }
        let accentColor = genres.first?.color ?? .purple
        let isExpanded = expandedEventIDs.contains(event.id)
        let hasDetails = !event.summary.isEmpty || !event.tags.all.isEmpty || !event.sourceUrls.isEmpty
            || event.imageURL != nil

        return HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(accentColor)
                .frame(width: 4)
                .frame(maxHeight: .infinity)

            Text(shortDateText(event))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 48, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                Text(event.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    ForEach(genres) { genre in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(genre.color)
                                .frame(width: 7, height: 7)
                            Text(genre.name)
                                .lineLimit(1)
                        }
                    }
                    Text(event.scope.displayName)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .overlay(Capsule().stroke(Color.secondary.opacity(0.4), lineWidth: 1))
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if isExpanded {
                    eventDetails(event)
                        .padding(.top, 4)
                } else if !event.summary.isEmpty {
                    Text(event.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !isExpanded, let imageURL = event.imageURL {
                WorldEventImageView(url: imageURL)
                    .frame(width: isCompactLayout ? 64 : 88, height: isCompactLayout ? 48 : 66)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if hasDetails {
                Image(systemName: "chevron.down")
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
        }
        .padding(.vertical, 10)
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .contentShape(Rectangle())
        .onTapGesture {
            guard hasDetails else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                if isExpanded {
                    expandedEventIDs.remove(event.id)
                } else {
                    expandedEventIDs.insert(event.id)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(hasDetails ? (isExpanded ? "タップで閉じる" : "タップで詳細を表示") : "")
    }

    private func eventDetails(_ event: WorldEvent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            WorldEventExpandedImage(event: event)
            if !event.summary.isEmpty {
                Text(event.summary)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let tags = event.tags.all
            if !tags.isEmpty {
                Text(tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(event.sourceUrls, id: \.self) { urlString in
                if let url = URL(string: urlString) {
                    HStack(spacing: 6) {
                        Image(systemName: "link")
                            .foregroundStyle(.secondary)
                        Link(url.host() ?? urlString, destination: url)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    // MARK: My history

    private func myEntryDateText(_ entry: HistoryEntryModel, groupYear: Int) -> String {
        let startYear = year(of: entry.startDate)
        if startYear < groupYear {
            // Began before the selected range and continues into it.
            return "\(startYear)年〜"
        }
        let components = Calendar.current.dateComponents([.month, .day], from: entry.startDate)
        var text = ""
        if let month = components.month, let day = components.day {
            text = "\(month)/\(day)"
        }
        if entry.isOngoing {
            text += "〜継続中"
        } else if year(of: entry.endDate) > startYear {
            text += "〜\(year(of: entry.endDate))年"
        }
        return text
    }

    private func myEntryChip(_ entry: HistoryEntryModel, groupYear: Int) -> some View {
        let category = entry.category
        let color = category?.color ?? .gray
        let categoryName = category?.name ?? entry.categoryNameSnapshot
        let dateText = myEntryDateText(entry, groupYear: groupYear)

        return Button {
            previewEntry = entry
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                    .padding(.top, 5)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.primaryText(category: category))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text([categoryName, dateText].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(color.opacity(0.3), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct YearDividerHeader: View {
    var title: String

    var body: some View {
        // Transparent background: content scrolls underneath; only the year sits on glass
        // so the current year is always readable while pinned.
        HStack(spacing: 10) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
                .monospacedDigit()
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .glassEffect(.regular, in: .capsule)
            Rectangle()
                .fill(Color.secondary.opacity(0.3))
                .frame(height: 1)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textCase(nil)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct HistoryGridView: View {
    var categories: [CategoryModel]
    var entries: [HistoryEntryModel]
    @Binding var selectedFilter: CategoryFilter
    var isUnknownMode: Bool
    var listMode: ListMode
    var isCompact: Bool
    @Binding var searchText: String
    var filterCount: Int
    var onSearch: () -> Void
    var onEdit: (UUID) -> Void
    var onDelete: (HistoryEntryModel) -> Void
    var onPreview: (HistoryEntryModel) -> Void
    var onAssignCategory: (UUID) -> Void
    var onRefresh: () async -> Void
    var canLoadMore: Bool = false
    var onLoadMore: () -> Void = {}

    private func autoLoadMoreIfNeeded(currentEntryID: UUID) {
        guard canLoadMore else { return }
        guard currentEntryID == entries.last?.id else { return }
        onLoadMore()
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = gridLayout(for: proxy.size.width)
            let cardWidth = layout.cardWidth
            let columns = layout.columns

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        if isUnknownMode {
                            Text("じぶん年表（年月日不明）")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        } else {
                            Picker("カテゴリー", selection: $selectedFilter) {
                                Text("すべて").tag(CategoryFilter.all)
                                Text("未分類").tag(CategoryFilter.unassigned)
                                ForEach(categories) { category in
                                    Text(category.name).tag(CategoryFilter.category(category.id))
                                }
                            }
                            .pickerStyle(.menu)
                        }

                        Text("\(filterCount)件")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(minWidth: 48, alignment: .leading)

                        HStack(spacing: 8) {
                            TextField("フリーワードで検索", text: $searchText)
                                .textFieldStyle(.roundedBorder)
                                .disableAutocorrection(true)
#if os(iOS)
                                .textInputAutocapitalization(.never)
#endif
                                .onSubmit {
                                    onSearch()
                                }
                            Button("検索") {
                                onSearch()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)

                    // Year headers stay pinned at the top while the cards scroll underneath.
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 16, pinnedViews: [.sectionHeaders]) {
                        ForEach(entryYearGroups(entries, enabled: !isUnknownMode)) { group in
                        Section {
                        ForEach(group.entries, id: \.id) { entry in
                            let category = entry.category
                            let photoData = entry.photoDataList()
                            let categoryName = category?.name ?? "未分類"
                            let categoryColor = category?.color ?? .gray
                            if !photoData.isEmpty {
                                let compactCard = listMode == .smallCard
                                HistoryEntryCard(
                                    title: entry.primaryText(category: category),
                                    dateText: entry.dateRangeText(),
                                    details: displayTexts(for: entry, category: category),
                                    photoData: photoData,
                                    categoryName: categoryName,
                                    categoryColor: categoryColor,
                                    onEdit: { onEdit(entry.id) },
                                    cardWidth: cardWidth,
                                    showOnlyFirstPhoto: true,
                                    isCompactCard: compactCard
                                )
                                .frame(width: cardWidth)
                                .contextMenu {
                                    Button("編集") { onEdit(entry.id) }
                                    if entry.category == nil {
                                        Button("カテゴリーを選択") { onAssignCategory(entry.id) }
                                    }
                                    Button("削除", role: .destructive) { onDelete(entry) }
                                }
                                .onTapGesture {
                                    onPreview(entry)
                                }
                                .onAppear {
                                    autoLoadMoreIfNeeded(currentEntryID: entry.id)
                                }
                            } else {
                                HistoryTextCard(
                                    title: entry.primaryText(category: category),
                                    dateText: entry.dateRangeText(),
                                    details: displayTexts(for: entry, category: category),
                                    onEdit: { onEdit(entry.id) },
                                    cardWidth: cardWidth
                                )
                                .contextMenu {
                                    Button("編集") { onEdit(entry.id) }
                                    if entry.category == nil {
                                        Button("カテゴリーを選択") { onAssignCategory(entry.id) }
                                    }
                                    Button("削除", role: .destructive) { onDelete(entry) }
                                }
                                .onTapGesture {
                                    onPreview(entry)
                                }
                                .onAppear {
                                    autoLoadMoreIfNeeded(currentEntryID: entry.id)
                                }
                            }
                        }
                        } header: {
                            if let title = group.title {
                                YearDividerHeader(title: title)
                            }
                        }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.vertical, 8)
            }
#if os(iOS)
            .refreshable {
                await onRefresh()
            }
#endif
        }
    }

    private func gridLayout(for width: CGFloat) -> (cardWidth: CGFloat, columns: [GridItem]) {
        let safeWidth = width.isFinite ? max(0, width) : 0
#if os(macOS)
        let spacing: CGFloat = 12
        let padding: CGFloat = 32
        let targetWidth: CGFloat = listMode == .smallCard ? 180 : 280
        let available = max(0, safeWidth - padding)
        let count = max(1, Int((available + spacing) / (targetWidth + spacing)))
        let cardWidth = max(1, min(targetWidth, (available - (CGFloat(count - 1) * spacing)) / CGFloat(count)))
        let columns = Array(repeating: GridItem(.fixed(cardWidth), spacing: spacing), count: count)
        return (cardWidth, columns)
#else
        let spacing: CGFloat = 12
        let padding: CGFloat = 32
        let available = max(0, safeWidth - padding)
        if listMode == .smallCard {
            let count = isCompact ? 2 : 4
            let cardWidth = max(1, (available - (CGFloat(count - 1) * spacing)) / CGFloat(count))
            let columns = Array(repeating: GridItem(.fixed(cardWidth), spacing: spacing), count: count)
            return (cardWidth, columns)
        } else {
            let count = isCompact ? 2 : 3
            let cardWidth = max(1, (available - (CGFloat(count - 1) * spacing)) / CGFloat(count))
            let columns = Array(repeating: GridItem(.fixed(cardWidth), spacing: spacing), count: count)
            return (cardWidth, columns)
        }
#endif
    }
}

private struct CategoryAssignSheet: View {
    var categories: [CategoryModel]
    @Binding var selectedCategoryID: UUID?
    var onAssign: (UUID?) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Picker("カテゴリー", selection: $selectedCategoryID) {
                    ForEach(categories) { category in
                        Text(category.name).tag(category.id as UUID?)
                    }
                }
                .pickerStyle(.menu)
            }
            .navigationTitle("カテゴリーを選択")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { onAssign(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("設定") { onAssign(selectedCategoryID) }
                        .disabled(selectedCategoryID == nil)
                }
            }
        }
        .onAppear {
            if selectedCategoryID == nil {
                selectedCategoryID = categories.first?.id
            }
        }
    }
}

private struct EditCategoryAssignView: View {
    var categories: [CategoryModel]
    @Binding var selectedCategoryID: UUID?
    var onAssign: (UUID?) -> Void

    var body: some View {
        Form {
            Section {
                Text("カテゴリが未設定のため、編集するカテゴリを選択してください。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("カテゴリー", selection: $selectedCategoryID) {
                    ForEach(categories) { category in
                        Text(category.name).tag(category.id as UUID?)
                    }
                }
                .pickerStyle(.menu)
            }

            Button("編集を開始") {
                onAssign(selectedCategoryID)
            }
            .disabled(selectedCategoryID == nil)
        }
        .navigationTitle("カテゴリーを選択")
        .onAppear {
            if selectedCategoryID == nil {
                selectedCategoryID = categories.first?.id
            }
        }
    }
}

private struct EditEntrySheet: View {
    var categories: [CategoryModel]
    @Bindable var entry: HistoryEntryModel
    var onClose: () -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var selectedCategoryID: UUID?
    @State private var lastCategoryID: UUID?
    /// Original values, restored when the user closes without saving.
    @State private var originalSnapshot: EntryEditSnapshot?

    var body: some View {
        let resolvedEntry = fetchEntry(id: entry.id)
        let currentEntry = resolvedEntry ?? entry
        let fallbackCategory = categories.first
        let activeCategory = categories.first(where: { $0.id == (selectedCategoryID ?? currentEntry.category?.id) }) ?? currentEntry.category ?? fallbackCategory

        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("カテゴリー")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                // Wraps onto multiple lines so every category is reachable (also with a mouse).
                SearchTagFlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(categories) { category in
                            let isSelected = (selectedCategoryID ?? currentEntry.category?.id) == category.id
                            Button {
                                selectedCategoryID = category.id
                            } label: {
                                Text(category.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isSelected ? .white : .primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule()
                                            .fill(isSelected ? category.color : Color.secondary.opacity(0.15))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                }
                .padding(.vertical, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if let activeCategory, let resolvedEntry {
                EntryEditorView(
                    title: "履歴を編集",
                    category: activeCategory,
                    entry: resolvedEntry
                )
            } else {
                Text("カテゴリーを作成してください。")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("履歴を編集")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("キャンセル") {
                    if let originalSnapshot, let resolvedEntry {
                        originalSnapshot.restore(into: resolvedEntry)
                    }
                    try? modelContext.save()
                    onClose()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    try? modelContext.save()
                    onClose()
                }
            }
        }
        // Edits are applied live, so require an explicit キャンセル / 保存.
        .interactiveDismissDisabled()
        .onAppear {
            if originalSnapshot == nil, let resolvedEntry {
                originalSnapshot = EntryEditSnapshot(entry: resolvedEntry)
            }
            let currentID = currentEntry.category?.id ?? categories.first?.id
            selectedCategoryID = currentID
            lastCategoryID = currentID
            if let category = resolvedEntry?.category {
                resolvedEntry?.updateCategorySnapshot(category: category)
                resolvedEntry?.ensureValuesByNameBackfill(for: category)
            }
        }
        .onChange(of: selectedCategoryID) { _, newValue in
            guard let newID = newValue,
                  newID != lastCategoryID,
                  let resolvedEntry,
                  let newCategory = categories.first(where: { $0.id == newID }) else {
                return
            }
            if let oldCategory = resolvedEntry.category {
                let byName = resolvedEntry.valuesByName(from: oldCategory)
                resolvedEntry.category = newCategory
                resolvedEntry.applyValuesByName(byName, category: newCategory)
            } else {
                resolvedEntry.category = newCategory
                resolvedEntry.ensureValuesByNameBackfill(for: newCategory)
            }
            lastCategoryID = newID
        }
    }

    private func fetchEntry(id: UUID) -> HistoryEntryModel? {
        let descriptor = FetchDescriptor<HistoryEntryModel>(
            predicate: #Predicate<HistoryEntryModel> { $0.id == id }
        )
        return try? modelContext.fetch(descriptor).first
    }
}

/// Copy of an entry's editable values, used to undo edits when the editor is closed without saving.
private struct EntryEditSnapshot {
    let category: CategoryModel?
    let categoryNameSnapshot: String
    let categoryDefaultKeySnapshot: String?
    let dateUnknown: Bool
    let isOngoing: Bool
    let startDate: Date
    let endDate: Date
    let url: String
    let comment: String
    let tags: String
    let photos: String
    let isActive: Bool
    let customValuesData: Data
    let customValuesByNameData: Data
    let photosData: Data

    init(entry: HistoryEntryModel) {
        category = entry.category
        categoryNameSnapshot = entry.categoryNameSnapshot
        categoryDefaultKeySnapshot = entry.categoryDefaultKeySnapshot
        dateUnknown = entry.dateUnknown
        isOngoing = entry.isOngoing
        startDate = entry.startDate
        endDate = entry.endDate
        url = entry.url
        comment = entry.comment
        tags = entry.tags
        photos = entry.photos
        isActive = entry.isActive
        customValuesData = entry.customValuesData
        customValuesByNameData = entry.customValuesByNameData
        photosData = entry.photosData
    }

    /// Writes back only values that changed, so unchanged records are not re-uploaded to iCloud.
    func restore(into entry: HistoryEntryModel) {
        if entry.category?.id != category?.id { entry.category = category }
        if entry.categoryNameSnapshot != categoryNameSnapshot { entry.categoryNameSnapshot = categoryNameSnapshot }
        if entry.categoryDefaultKeySnapshot != categoryDefaultKeySnapshot { entry.categoryDefaultKeySnapshot = categoryDefaultKeySnapshot }
        if entry.dateUnknown != dateUnknown { entry.dateUnknown = dateUnknown }
        if entry.isOngoing != isOngoing { entry.isOngoing = isOngoing }
        if entry.startDate != startDate { entry.startDate = startDate }
        if entry.endDate != endDate { entry.endDate = endDate }
        if entry.url != url { entry.url = url }
        if entry.comment != comment { entry.comment = comment }
        if entry.tags != tags { entry.tags = tags }
        if entry.photos != photos { entry.photos = photos }
        if entry.isActive != isActive { entry.isActive = isActive }
        if entry.customValuesData != customValuesData { entry.customValuesData = customValuesData }
        if entry.customValuesByNameData != customValuesByNameData { entry.customValuesByNameData = customValuesByNameData }
        if entry.photosData != photosData { entry.photosData = photosData }
    }
}

private struct RestoringOverlayView: View {
    var message: String = "復元中…"

    var body: some View {
        ZStack {
            Color.black.opacity(0.25)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                Text(message)
                     .font(.headline)
                     .monospacedDigit()
            }
            .padding(24)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(radius: 12)
        }
    }
}

private struct SearchPageView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SearchHistoryModel.searchedAt, order: .reverse) private var searchHistory: [SearchHistoryModel]
    @Query private var entries: [HistoryEntryModel]

    @State private var searchText: String = ""
    @State private var selectedRankingPeriod: SearchRankingPeriod = .weekly
    @State private var previewEntry: HistoryEntryModel?

    private var searchableEntries: [HistoryEntryModel] {
        entries.sorted { lhs, rhs in
            if lhs.dateUnknown != rhs.dateUnknown {
                return !lhs.dateUnknown
            }
            return lhs.startDate > rhs.startDate
        }
    }

    private var normalizedText: String {
        normalizedSearchTerm(searchText)
    }

    private var recentSearchTerms: [String] {
        var seen = Set<String>()
        var result: [String] = []

        for item in searchHistory {
            guard !item.normalizedTerm.isEmpty else { continue }
            guard seen.insert(item.normalizedTerm).inserted else { continue }
            result.append(item.term)
            if result.count == 20 {
                break
            }
        }

        return result
    }

    private var searchResults: [HistoryEntryModel] {
        guard !normalizedText.isEmpty else { return [] }
        return searchableEntries.filter { matchesSearch($0, keyword: normalizedText) }
    }

    private var previousWeekRanking: [SearchKeywordRank] {
        keywordRanking(in: previousWeekInterval())
    }

    private var previousMonthRanking: [SearchKeywordRank] {
        keywordRanking(in: previousMonthInterval())
    }

    private var activeRankingItems: [SearchKeywordRank] {
        switch selectedRankingPeriod {
        case .weekly:
            return previousWeekRanking
        case .monthly:
            return previousMonthRanking
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    TextField("検索ワードを入力", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .disableAutocorrection(true)
#if os(iOS)
                        .textInputAutocapitalization(.never)
#endif
                        .onSubmit {
                            performSearch()
                        }

                    Button("検索") {
                        performSearch()
                    }
                    .buttonStyle(.borderedProminent)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("直近20件")
                        .font(.subheadline.weight(.semibold))

                    if recentSearchTerms.isEmpty {
                        Text("まだ検索履歴はありません。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        SearchTagFlowLayout(spacing: 4, lineSpacing: 4) {
                            ForEach(recentSearchTerms, id: \.self) { term in
                                Button(term) {
                                    applySearchTerm(term)
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.secondary.opacity(0.12))
                                .clipShape(Capsule())
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("検索ワードランキング")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Picker("ランキング", selection: $selectedRankingPeriod) {
                            ForEach(SearchRankingPeriod.allCases) { period in
                                Text(period.title).tag(period)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 220)
                    }

                    Text(selectedRankingPeriod == .weekly ? rankingLabel(for: previousWeekInterval()) : rankingLabel(for: previousMonthInterval()))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if activeRankingItems.isEmpty {
                        Text("対象期間の検索履歴はありません。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(Array(activeRankingItems.enumerated()), id: \.element.id) { index, item in
                                Button {
                                    applySearchTerm(item.term)
                                } label: {
                                    HStack(spacing: 10) {
                                        Text("\(index + 1)")
                                            .font(.subheadline.monospacedDigit().weight(.semibold))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 24, alignment: .leading)
                                        Text(item.term)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("\(item.count)")
                                            .font(.subheadline.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(Color.secondary.opacity(0.08))
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if !normalizedText.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("検索結果 \(searchResults.count)件")
                            .font(.subheadline.weight(.semibold))

                        if searchResults.isEmpty {
                            Text("一致する履歴はありません。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(searchResults.prefix(20), id: \.id) { entry in
                                searchResultRow(entry)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("検索")
        .sheet(item: $previewEntry) { entry in
            HistoryPreviewView(entry: entry)
        }
    }

    private func performSearch() {
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        searchText = term
        saveSearchTerm(term)
    }

    private func applySearchTerm(_ term: String) {
        searchText = term
        saveSearchTerm(term)
    }

    private func saveSearchTerm(_ term: String) {
        persistSearchHistory(term: term, in: modelContext)
    }

    private func matchesSearch(_ entry: HistoryEntryModel, keyword: String) -> Bool {
        guard !keyword.isEmpty else { return true }
        let category = entry.category
        var terms: [String] = []
        terms.append(entry.primaryText(category: category))
        terms.append(category?.name ?? "")
        terms.append(entry.tags)
        terms.append(entry.comment)
        terms.append(entry.url)
        terms.append(contentsOf: displayTexts(for: entry, category: category))
        let haystack = terms.joined(separator: " ").lowercased()
        return haystack.contains(keyword)
    }

    private func previousWeekInterval() -> DateInterval {
        let calendar = Calendar.current
        let now = Date()
        let currentWeek = calendar.dateInterval(of: .weekOfYear, for: now) ?? DateInterval(start: now, end: now)
        let previousWeekAnchor = calendar.date(byAdding: .day, value: -1, to: currentWeek.start) ?? currentWeek.start
        return calendar.dateInterval(of: .weekOfYear, for: previousWeekAnchor) ?? currentWeek
    }

    private func previousMonthInterval() -> DateInterval {
        let calendar = Calendar.current
        let now = Date()
        let currentMonth = calendar.dateInterval(of: .month, for: now) ?? DateInterval(start: now, end: now)
        let previousMonthAnchor = calendar.date(byAdding: .day, value: -1, to: currentMonth.start) ?? currentMonth.start
        return calendar.dateInterval(of: .month, for: previousMonthAnchor) ?? currentMonth
    }

    private func keywordRanking(in interval: DateInterval) -> [SearchKeywordRank] {
        var grouped: [String: SearchKeywordRank] = [:]

        for item in searchHistory where interval.contains(item.searchedAt) && !item.normalizedTerm.isEmpty {
            if var existing = grouped[item.normalizedTerm] {
                existing.count += 1
                if item.searchedAt > existing.lastSearchedAt {
                    existing.term = item.term
                    existing.lastSearchedAt = item.searchedAt
                }
                grouped[item.normalizedTerm] = existing
            } else {
                grouped[item.normalizedTerm] = SearchKeywordRank(
                    normalizedTerm: item.normalizedTerm,
                    term: item.term,
                    count: 1,
                    lastSearchedAt: item.searchedAt
                )
            }
        }

        return grouped.values
            .sorted { lhs, rhs in
                if lhs.count == rhs.count {
                    return lhs.lastSearchedAt > rhs.lastSearchedAt
                }
                return lhs.count > rhs.count
            }
            .prefix(10)
            .map { $0 }
    }

    private func searchResultRow(_ entry: HistoryEntryModel) -> some View {
        let category = entry.category
        let detailText = displayTexts(for: entry, category: category).joined(separator: " / ")

        return Button {
            previewEntry = entry
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(entry.primaryText(category: category))
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(category?.name ?? "未分類")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
                }

                Text(entry.dateRangeText())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if !detailText.isEmpty {
                    Text(detailText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.secondary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private func rankingLabel(for interval: DateInterval) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd"
        let endDate = Calendar.current.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        return "\(formatter.string(from: interval.start)) - \(formatter.string(from: endDate))"
    }
}

private struct SearchKeywordRank: Identifiable {
    var normalizedTerm: String
    var term: String
    var count: Int
    var lastSearchedAt: Date

    var id: String { normalizedTerm }
}

private func persistSearchHistory(term: String, in modelContext: ModelContext) {
    let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }

    modelContext.insert(SearchHistoryModel(term: trimmed))
    do {
        try modelContext.save()
    } catch {
        modelContext.rollback()
    }
}

private struct SearchTagFlowLayout: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0, currentX + size.width > maxWidth {
                usedWidth = max(usedWidth, currentX - spacing)
                currentX = 0
                currentY += rowHeight + lineSpacing
                rowHeight = 0
            }

            rowHeight = max(rowHeight, size.height)
            currentX += size.width + spacing
            usedWidth = max(usedWidth, currentX - spacing)
        }

        let totalHeight = subviews.isEmpty ? 0 : currentY + rowHeight
        return CGSize(width: usedWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX, currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += rowHeight + lineSpacing
                rowHeight = 0
            }

            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

private struct ResumeView: View {
    @Query private var appMeta: [AppMeta]
    @Query private var entries: [HistoryEntryModel]
    @State private var selectedRow: ResumeHistoryRow?
    @State private var exportErrorMessage: String?
#if os(iOS)
    @State private var shareURL: URL?
#endif

    private var meta: AppMeta {
        appMeta.first ?? AppMeta()
    }

    private var educationRows: [ResumeHistoryRow] {
        resumeRows(forDefaultKey: "education")
    }

    private var employmentRows: [ResumeHistoryRow] {
        resumeRows(forDefaultKey: "employment")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ResumeDocumentView(
                    meta: meta,
                    educationRows: educationRows,
                    employmentRows: employmentRows,
                    onShowDetail: { selectedRow = $0 }
                )
                .padding(.horizontal, 24)
            }
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
            .padding(.top, 18)
            .padding(.bottom, 24)
        }
        .navigationTitle("履歴書")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    exportResumePDF()
                } label: {
                    Label("履歴書（PDF）", systemImage: "arrow.down.doc")
                }
            }
        }
        .sheet(item: $selectedRow) { row in
            ResumeDetailSheet(row: row)
        }
        .alert("PDFの作成に失敗しました", isPresented: Binding(
            get: { exportErrorMessage != nil },
            set: { if !$0 { exportErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportErrorMessage ?? "")
        }
#if os(iOS)
        .sheet(isPresented: Binding(
            get: { shareURL != nil },
            set: { if !$0 { shareURL = nil } }
        )) {
            if let shareURL {
                ActivityShareView(items: [shareURL])
            }
        }
#endif
    }

    private func resumeRows(forDefaultKey key: String) -> [ResumeHistoryRow] {
        entries
            .filter { entry in
                entry.category?.defaultKey == key || entry.categoryDefaultKeySnapshot == key
            }
            .sorted { $0.startDate < $1.startDate }
            .map { entry in
                let category = entry.category
                let company = resumeValue("会社名", entry: entry, category: category)
                let school = resumeValue("学校名", entry: entry, category: category)
                let title = key == "employment" ? company : school
                let firstLine = [
                    key == "employment" ? resumeValue("支社名", entry: entry, category: category) : resumeValue("学校区分", entry: entry, category: category),
                    key == "employment" ? resumeValue("部署名", entry: entry, category: category) : "",
                    key == "employment" ? resumeValue("役職", entry: entry, category: category) : ""
                ]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "　")

                return ResumeHistoryRow(
                    kind: key == "employment" ? .employment : .education,
                    period: resumePeriodText(entry),
                    title: title.isEmpty ? entry.primaryText(category: category) : title,
                    firstLine: firstLine,
                    department: resumeValue("部署名", entry: entry, category: category),
                    position: resumeValue("役職", entry: entry, category: category),
                    summary: resumeValue("経歴（簡素）", entry: entry, category: category),
                    appeal: resumeValue("経歴付加情報・アピールポイント", entry: entry, category: category),
                    educationDetail: resumeValue("学校で学んだ事", entry: entry, category: category)
                )
            }
    }

    private func exportResumePDF() {
        guard let data = makeResumePDFData() else {
            exportErrorMessage = "PDFデータを作成できませんでした。"
            return
        }
#if os(macOS)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "MyHistory-Resume.pdf"
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url)
            } catch {
                exportErrorMessage = error.localizedDescription
            }
        }
#else
        do {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("MyHistory-Resume-\(Int(Date().timeIntervalSince1970)).pdf")
            try data.write(to: url, options: [.atomic])
            shareURL = url
        } catch {
            exportErrorMessage = error.localizedDescription
        }
#endif
    }

    @MainActor
    private func makeResumePDFData() -> Data? {
        let width: CGFloat = 794
        let renderer = ImageRenderer(
            content: ResumeDocumentView(
                meta: meta,
                educationRows: educationRows,
                employmentRows: employmentRows,
                onShowDetail: nil
            )
            .frame(width: width, alignment: .top)
            .background(Color.white)
        )
        renderer.scale = 2

        let data = NSMutableData()
        renderer.render { size, renderInContext in
            var mediaBox = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: data as CFMutableData),
                  let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
                return
            }
            context.beginPDFPage(nil)
            renderInContext(context)
            context.endPDFPage()
            context.closePDF()
        }
        return data as Data
    }

}

private struct ResumeDocumentView: View {
    var meta: AppMeta
    var educationRows: [ResumeHistoryRow]
    var employmentRows: [ResumeHistoryRow]
    var onShowDetail: ((ResumeHistoryRow) -> Void)?
    private let labelWidth: CGFloat = 115
    private let detailWidth: CGFloat = 70
    private let photoWidth: CGFloat = 170
    private let rowMinHeight: CGFloat = 38
    private let lineColor = Color.gray.opacity(0.35)

    var body: some View {
        VStack(spacing: 12) {
            Text("履歴書")
                .font(.title3.weight(.bold))
                .padding(.bottom, 4)

            resumeProfileTable
            ResumeSectionTable(title: "学歴", rows: educationRows, onShowDetail: onShowDetail)
            ResumeSectionTable(title: "職歴", rows: employmentRows, onShowDetail: onShowDetail)
            resumeTextSection(title: "自己PR", text: meta.selfPR)
            resumeTextSection(title: "資格・特技", text: meta.qualifications)
            resumeTextSection(title: "活かせる経験・知識・技術等", text: meta.experienceKnowledge)
        }
        .font(.system(size: 12))
        .foregroundStyle(.primary)
        .padding(16)
        .background(Color.white)
    }

    private var resumeProfileTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    resumeProfileRow(
                        title: "氏名",
                        value: [meta.lastName, meta.firstName].filter { !$0.isEmpty }.joined(separator: " ")
                    )
                    resumeProfileRow(
                        title: "ふりがな",
                        value: [meta.lastNameKana, meta.firstNameKana].filter { !$0.isEmpty }.joined(separator: " ")
                    )
                    resumeProfileRow(title: "メール", value: meta.email)
                    resumeProfileRow(
                        title: "生年月日・性別",
                        value: [
                            meta.birthDate.map { "生年月日：\(ResumeFormatters.date.string(from: $0))" } ?? "",
                            meta.gender == .unspecified ? "" : "性別：\(meta.gender.displayName)"
                        ].filter { !$0.isEmpty }.joined(separator: "\n")
                    )
                    resumeProfileRow(
                        title: "現住所",
                        value: [
                            meta.postalCode.isEmpty ? "" : "〒\(meta.postalCode)",
                            [meta.prefecture, meta.city, meta.streetAddress].filter { !$0.isEmpty }.joined()
                        ].filter { !$0.isEmpty }.joined(separator: "\n")
                    )
                    resumeProfileRow(
                        title: "電話番号",
                        value: [
                            meta.homePhone.isEmpty ? "" : "自宅: \(meta.homePhone)",
                            meta.mobilePhone.isEmpty ? "" : "携帯: \(meta.mobilePhone)"
                        ].filter { !$0.isEmpty }.joined(separator: "\n")
                    )
                }
                .frame(maxWidth: .infinity)
                resumePhotoCell
            }
        }
        .overlay(Rectangle().stroke(lineColor, lineWidth: 1))
    }

    private func resumeProfileRow(title: String, value: String) -> some View {
        HStack(spacing: 0) {
            resumeHeaderCell(title)
            resumeValueCell(value)
        }
        .frame(maxWidth: .infinity, minHeight: rowMinHeight)
        .overlay(Rectangle().stroke(lineColor, lineWidth: 1))
        .overlay {
            HStack(spacing: 0) {
                Color.clear.frame(width: labelWidth)
                Rectangle()
                    .fill(lineColor)
                    .frame(width: 1)
                Spacer(minLength: 0)
            }
        }
    }

    private var resumePhotoCell: some View {
        ZStack {
            Color.white
            if !meta.profilePhotoData.isEmpty {
#if os(iOS)
                if let image = cachedUIImage(from: meta.profilePhotoData, maxPixelSize: 480, kind: "resume-photo") {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 130, height: 170)
                }
#else
                if let image = cachedNSImage(from: meta.profilePhotoData, maxPixelSize: 480, kind: "resume-photo") {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 130, height: 170)
                }
#endif
            }
        }
        .frame(width: photoWidth, height: rowMinHeight * 6)
        .overlay(Rectangle().stroke(lineColor, lineWidth: 1))
    }

    private func resumeHeaderCell(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(minWidth: labelWidth, maxWidth: labelWidth, minHeight: rowMinHeight, alignment: .leading)
            .background(Color.gray.opacity(0.12))
    }

    private func resumeValueCell(_ text: String) -> some View {
        Text(text.isEmpty ? " " : text)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: rowMinHeight, alignment: .leading)
    }

    private func resumeTextSection(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(Color.gray.opacity(0.18))
            Text(text.isEmpty ? " " : text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct WorkHistoryDocumentPage: View {
    @Query private var appMeta: [AppMeta]
    @Query private var entries: [HistoryEntryModel]
    @State private var selectedRow: ResumeHistoryRow?
    @State private var exportErrorMessage: String?
#if os(iOS)
    @State private var shareURL: URL?
#endif

    private var meta: AppMeta {
        appMeta.first ?? AppMeta()
    }

    private var workRows: [ResumeHistoryRow] {
        entries
            .filter { $0.category?.defaultKey == "employment" || $0.categoryDefaultKeySnapshot == "employment" }
            .sorted { $0.startDate > $1.startDate }
            .map { entry in
                let category = entry.category
                let title = resumeValue("会社名", entry: entry, category: category)
                let firstLine = [
                    resumeValue("支社名", entry: entry, category: category),
                    resumeValue("部署名", entry: entry, category: category),
                    resumeValue("役職", entry: entry, category: category)
                ]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "　")

                return ResumeHistoryRow(
                    kind: .employment,
                    period: resumePeriodText(entry),
                    title: title.isEmpty ? entry.primaryText(category: category) : title,
                    firstLine: firstLine,
                    department: resumeValue("部署名", entry: entry, category: category),
                    position: resumeValue("役職", entry: entry, category: category),
                    summary: resumeValue("経歴（簡素）", entry: entry, category: category),
                    appeal: resumeValue("経歴付加情報・アピールポイント", entry: entry, category: category),
                    educationDetail: ""
                )
            }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                WorkHistoryDocumentView(
                    meta: meta,
                    rows: workRows,
                    onShowDetail: { selectedRow = $0 }
                )
                .padding(.horizontal, 24)
            }
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
            .padding(.top, 18)
            .padding(.bottom, 24)
        }
        .navigationTitle("職務履歴書")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    exportPDF()
                } label: {
                    Label("職務履歴書（PDF）", systemImage: "arrow.down.doc")
                }
            }
        }
        .sheet(item: $selectedRow) { row in
            ResumeDetailSheet(row: row)
        }
        .alert("PDFの作成に失敗しました", isPresented: Binding(
            get: { exportErrorMessage != nil },
            set: { if !$0 { exportErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportErrorMessage ?? "")
        }
#if os(iOS)
        .sheet(isPresented: Binding(
            get: { shareURL != nil },
            set: { if !$0 { shareURL = nil } }
        )) {
            if let shareURL {
                ActivityShareView(items: [shareURL])
            }
        }
#endif
    }

    private func exportPDF() {
        guard let data = makePDFData() else {
            exportErrorMessage = "PDFデータを作成できませんでした。"
            return
        }
#if os(macOS)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "MyHistory-WorkHistory.pdf"
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url)
            } catch {
                exportErrorMessage = error.localizedDescription
            }
        }
#else
        do {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("MyHistory-WorkHistory-\(Int(Date().timeIntervalSince1970)).pdf")
            try data.write(to: url, options: [.atomic])
            shareURL = url
        } catch {
            exportErrorMessage = error.localizedDescription
        }
#endif
    }

    @MainActor
    private func makePDFData() -> Data? {
        let width: CGFloat = 794
        let renderer = ImageRenderer(
            content: WorkHistoryDocumentView(
                meta: meta,
                rows: workRows,
                onShowDetail: nil
            )
            .frame(width: width, alignment: .top)
            .background(Color.white)
        )
        renderer.scale = 2

        let data = NSMutableData()
        renderer.render { size, renderInContext in
            var mediaBox = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: data as CFMutableData),
                  let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
                return
            }
            context.beginPDFPage(nil)
            renderInContext(context)
            context.endPDFPage()
            context.closePDF()
        }
        return data as Data
    }
}

private struct WorkHistoryDocumentView: View {
    var meta: AppMeta
    var rows: [ResumeHistoryRow]
    var onShowDetail: ((ResumeHistoryRow) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("職務経歴書")
                .font(.title3.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.bottom, 4)

            HStack {
                Spacer()
                Text([meta.lastName, meta.firstName].filter { !$0.isEmpty }.joined(separator: " "))
                    .font(.system(size: 12, weight: .semibold))
            }

            workSectionTitle("職務経歴")

            ForEach(rows, id: \.id) { row in
                WorkHistoryRowCard(row: row, onShowDetail: onShowDetail)
            }

            workSectionTitle("自己PR")
            workTextBlock(meta.selfPR)

            workSectionTitle("資格・特技")
            workTextBlock(meta.qualifications)

            workSectionTitle("活かせる経験・知識・技術等")
            workTextBlock(meta.experienceKnowledge)
        }
        .font(.system(size: 12))
        .padding(16)
        .background(Color.white)
    }

    private func workSectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.88))
    }

    private func workTextBlock(_ text: String) -> some View {
        Text(text.isEmpty ? " " : text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 6)
    }
}

private struct WorkHistoryRowCard: View {
    var row: ResumeHistoryRow
    var onShowDetail: ((ResumeHistoryRow) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title)
                        .font(.system(size: 13, weight: .bold))
                    Text(row.firstLine)
                        .font(.system(size: 11))
                    Text(row.period)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let onShowDetail {
                    Button("アピールポイント") {
                        onShowDetail(row)
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.bordered)
                }
            }

            if !row.summary.isEmpty {
                workDetailText(title: "職務内容", text: row.summary)
            }
        }
        .padding(10)
        .overlay(
            RoundedRectangle(cornerRadius: 2)
                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
        )
    }

    private func workDetailText(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(title)：")
                .font(.system(size: 11, weight: .bold))
            Text(text)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ResumeSectionTable: View {
    var title: String
    var rows: [ResumeHistoryRow]
    var onShowDetail: ((ResumeHistoryRow) -> Void)?
    private let periodWidth: CGFloat = 130
    private let detailWidth: CGFloat = 70
    private let rowMinHeight: CGFloat = 40
    private let lineColor = Color.gray.opacity(0.35)
    private var showsDetailColumn: Bool {
        onShowDetail != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.88))

            ForEach(rows, id: \.id) { row in
                HStack(spacing: 0) {
                    Text(row.period)
                        .padding(6)
                        .frame(minWidth: periodWidth, maxWidth: periodWidth, minHeight: rowMinHeight, alignment: .leading)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                        if !row.firstLine.isEmpty {
                            Text(row.firstLine)
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: rowMinHeight, alignment: .leading)
                    .padding(6)
                    if let onShowDetail {
                        Button("詳細") {
                            onShowDetail(row)
                        }
                        .font(.system(size: 11))
                        .buttonStyle(.bordered)
                        .frame(minWidth: detailWidth, maxWidth: detailWidth, minHeight: rowMinHeight)
                    }
                }
                .font(.system(size: 11))
                .frame(maxWidth: .infinity)
                .overlay(Rectangle().stroke(lineColor, lineWidth: 1))
                .overlay {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: periodWidth)
                        Rectangle()
                            .fill(lineColor)
                            .frame(width: 1)
                        Spacer(minLength: 0)
                        if showsDetailColumn {
                            Rectangle()
                                .fill(lineColor)
                                .frame(width: 1)
                            Color.clear.frame(width: detailWidth)
                        }
                    }
                }
            }
        }
    }
}

private struct ResumeDetailSheet: View {
    var row: ResumeHistoryRow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    resumeDetailLine("期間", row.period)
                    if row.kind == .employment {
                        resumeDetailLine("部署", [row.firstLine, row.department].filter { !$0.isEmpty }.joined(separator: "　"))
                        resumeDetailLine("役職", row.position)
                        resumeDetailBlock("職務内容", row.summary)
                        resumeDetailBlock("職務アピールポイント", row.appeal)
                    } else {
                        resumeDetailLine("学校", row.title)
                        resumeDetailLine("区分", row.firstLine)
                        resumeDetailBlock("学んだ事", row.educationDetail)
                    }
                }
                .padding()
            }
            .navigationTitle(row.kind == .employment ? "\(row.title) アピールポイント" : "\(row.title) 詳細")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }

    private func resumeDetailLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 4) {
            Text("\(title)：")
                .fontWeight(.bold)
            Text(value.isEmpty ? "-" : value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resumeDetailBlock(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(title)：")
                .fontWeight(.bold)
            Text(value.isEmpty ? "-" : value)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ResumeHistoryRow: Identifiable {
    enum Kind {
        case education
        case employment
    }

    var id = UUID()
    var kind: Kind
    var period: String
    var title: String
    var firstLine: String
    var department: String
    var position: String
    var summary: String
    var appeal: String
    var educationDetail: String
}

private enum ResumeFormatters {
    static let month: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM"
        return formatter
    }()

    static let date: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

private func resumePeriodText(_ entry: HistoryEntryModel) -> String {
    guard !entry.dateUnknown else { return "年月不明" }
    let start = ResumeFormatters.month.string(from: entry.startDate)
    let end = entry.isOngoing ? "継続中" : ResumeFormatters.month.string(from: entry.endDate)
    return "\(start)〜\(end)"
}

private func resumeValue(_ fieldName: String, entry: HistoryEntryModel, category: CategoryModel?) -> String {
    guard let category,
          let field = category.orderedFields().first(where: { $0.name == fieldName }),
          let value = displayValue(for: field, entry: entry) else {
        return entry.valuesByNameSnapshot()[fieldName]?.stringValue ?? ""
    }
    return value
}

private func displayTexts(for entry: HistoryEntryModel, category: CategoryModel?) -> [String] {
    guard let category else { return [] }
    let ids = category.displayFieldIDs()
    if ids.isEmpty { return [] }
    let fields = category.fields ?? []
    return ids.compactMap { id in
        guard let field = fields.first(where: { $0.id == id }) else { return nil }
        if let value = displayValue(for: field, entry: entry), !value.isEmpty {
            return value
        }
        return nil
    }
}

private func uniqueCategoriesForPicker(_ categories: [CategoryModel]) -> [CategoryModel] {
    let defaultKeys = Set(DefaultCategoryFactory.defaultCategories().compactMap { $0.defaultKey })
    var seenDefaultKeys = Set<String>()
    var result: [CategoryModel] = []

    for category in categories {
        if let key = category.defaultKey, defaultKeys.contains(key) {
            if seenDefaultKeys.contains(key) {
                continue
            }
            let sameKey = categories.filter { $0.defaultKey == key }
            let keep = sameKey.max { (lhs, rhs) in
                let leftScore = (lhs.isDefault ? 1 : 0, lhs.entries?.count ?? 0)
                let rightScore = (rhs.isDefault ? 1 : 0, rhs.entries?.count ?? 0)
                return leftScore < rightScore
            }
            if let keep {
                result.append(keep)
                seenDefaultKeys.insert(key)
            }
        } else {
            result.append(category)
        }
    }
    return result
}

private func displayValue(for field: FieldDefinitionModel, entry: HistoryEntryModel) -> String? {
    switch field.standardKey {
    case .startDate:
        return entry.dateUnknown ? nil : DateFormatter.short.string(from: entry.startDate)
        case .endDate:
        if entry.dateUnknown || entry.isOngoing {
            return nil
        }
        return DateFormatter.short.string(from: entry.endDate)
    case .url:
        return entry.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : entry.url
    case .comment:
        return entry.comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : entry.comment
    case .tags:
        return entry.tags.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : entry.tags
    case .photos:
        return entry.photoDataList().isEmpty ? nil : "写真あり"
    case .active:
        return entry.isActive ? "有効" : "無効"
    case nil:
        switch field.type {
        case .text, .textArea, .url, .comboBox:
            return entry.value(for: field)?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        case .number:
            if let number = entry.value(for: field)?.numberValue {
                return NumberFormatter.decimal.string(from: NSNumber(value: number))
            }
            return nil
        case .date:
            if let date = entry.value(for: field)?.dateValue {
                return DateFormatter.short.string(from: date)
            }
            return nil
        case .toggle:
            if let value = entry.value(for: field)?.toggleValue {
                return value ? "有効" : "無効"
            }
            return nil
        }
    }
}

private struct NewEntryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    var categories: [CategoryModel]

    @State private var selectedCategoryID: UUID?
    @State private var draftEntry = HistoryEntryModel()

    var body: some View {
        let pickerCategories = uniqueCategoriesForPicker(categories)
        VStack(alignment: .leading, spacing: 12) {
            Picker("カテゴリー", selection: $selectedCategoryID) {
                ForEach(pickerCategories) { category in
                    Text(category.name).tag(category.id as UUID?)
                }
            }
            .pickerStyle(.menu)

            if let category = pickerCategories.first(where: { $0.id == (selectedCategoryID ?? pickerCategories.first?.id) }) {
                EntryEditorView(
                    title: "新規History追加",
                    category: category,
                    entry: draftEntry,
                    onSave: {
                        draftEntry.category = category
                        modelContext.insert(draftEntry)
                        try? modelContext.save()
                        draftEntry = HistoryEntryModel()
                        dismiss()
                    }
                )
            } else {
                Text("カテゴリーを作成してください。")
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .navigationTitle("新規History追加")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("キャンセル") {
                    dismiss()
                }
            }
        }
        .onAppear {
            if selectedCategoryID == nil {
                selectedCategoryID = pickerCategories.first?.id
            }
            if draftEntry.category == nil {
                draftEntry = HistoryEntryModel()
            }
        }
    }
}

private struct CategorySettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var appMeta: [AppMeta]
    @Query private var entries: [HistoryEntryModel]
    @Query private var categories: [CategoryModel]
    /// Called when a restore / world-events update replaced data (main window returns to the list).
    var onDataReplaced: () -> Void = {}

    @State private var selectedTab: SettingsTab = .basic
    @State private var selectedCategoryID: UUID?
    @State private var editingCategory: CategoryModel?
    @State private var showingNewCategory = false
    @State private var pendingDeleteCategoryID: UUID?
    @State private var showingFirstDeleteAlert = false
    @State private var showingSecondDeleteAlert = false
    @State private var showingBackupResult = false
    @State private var backupResultMessage = ""
    @State private var showingFixIDAlert = false
    @State private var isRestoring = false
    @State private var showingRestoreCompleted = false
    @State private var restoreCompletedMessage = "復元が完了しました。"
    @State private var showingExportFile = false
    @State private var exportDocument = ExportFileDocument(data: Data())
    @State private var showingImportFile = false
    @State private var importPackage: ExportPackage?
    @State private var showingImportConfirm = false
    @State private var showingImportError = false
    @State private var importErrorMessage = ""
    @State private var showingWorldExportFile = false
    @State private var worldExportDocument = ExportFileDocument(data: Data())
    @State private var showingWorldImportError = false
    @State private var worldImportErrorMessage = ""
    @State private var showingLegacyWorldDeleteConfirm = false
    @State private var showingLegacyWorldDeleteError = false
    @State private var legacyWorldDeleteErrorMessage = ""
    @State private var didEnsureAppMeta = false
#if os(iOS)
    @State private var editMode: EditMode = .inactive
    @State private var showingExportShare = false
    @State private var exportShareURL: URL? = nil
    @State private var showingWorldExportShare = false
    @State private var worldExportShareURL: URL? = nil
    @State private var showingImportPicker = false
#endif
    private let protectedDefaultNames = Set(DefaultCategoryFactory.defaultCategories().map { $0.name })

    private var displayCategories: [CategoryModel] {
        uniqueCategoriesForPicker(categories).sorted {
            if $0.orderIndex == $1.orderIndex {
                return $0.name < $1.name
            }
            return $0.orderIndex < $1.orderIndex
        }
    }

    private var entryCountByID: [UUID: Int] {
        entries.reduce(into: [:]) { result, entry in
            if let id = entry.category?.id {
                result[id, default: 0] += 1
            }
        }
    }

    private var categoriesForList: [CategoryModel] {
        displayCategories
    }

    private func isProtectedCategory(_ category: CategoryModel) -> Bool {
        category.isDefault || protectedDefaultNames.contains(category.name)
    }

    var body: some View {
        settingsDecorators(tabbedContent)
            .onAppear { ensureAppMetaExists() }
    }

    @ViewBuilder
    private var tabbedContent: some View {
#if os(iOS)
        tabContent(for: selectedTab)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Floating tab bar at the bottom; content scrolls underneath it.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SettingsTabBar(selection: $selectedTab)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 4)
            }
            .navigationBarTitleDisplayMode(.inline)
        .environment(\.editMode, $editMode)
        .onChange(of: selectedTab) { _, _ in
            editMode = .inactive
        }
        .toolbar {
            if selectedTab == .category {
                ToolbarItem(placement: .automatic) {
                    Button(editMode == .active ? "完了" : "並び替え") {
                        editMode = (editMode == .active) ? .inactive : .active
                    }
                }
            }
        }
#else
        TabView(selection: $selectedTab) {
            ForEach(SettingsTab.allCases) { tab in
                tabContent(for: tab)
                    .tabItem { Label(tab.title, systemImage: tab.systemImage) }
                    .tag(tab)
            }
        }
        .frame(width: 680, height: 620)
#endif
    }

    @ViewBuilder
    private func tabContent(for tab: SettingsTab) -> some View {
        switch tab {
        case .basic:
            BasicSettingsView(
                meta: appMeta.first(where: { $0.id == AppMeta.sharedID }) ?? appMeta.first,
                onChangeInitialEntryLimit: { updateInitialEntryLimit($0) }
            )
        case .personal:
            PersonalSettingsView()
        case .category:
            CategorySettingsSectionView(
                categories: categoriesForList,
                entryCountByID: entryCountByID,
                isProtected: { isProtectedCategory($0) },
                onSelect: { selectCategory($0) },
                onMoveUp: { moveCategoryUp($0) },
                onMoveDown: { moveCategoryDown($0) },
                onMove: { moveCategories(from: $0, to: $1) },
                onAdd: { startAddCategory() },
                onRequestDelete: { requestDeleteCategory($0) }
            )
        case .data:
            DataManagementSectionView(
                legacyWorldEntryCount: legacyWorldEventEntries.count,
                hasLegacyWorldCategory: !legacyWorldEventCategories.isEmpty,
                onDeleteLegacyWorld: { showingLegacyWorldDeleteConfirm = true },
                onExportFile: { startExportFile() },
                onImportFile: { startImportFile() },
                onFixDuplicates: { showFixIDAlert() },
                onWorldExport: { startWorldExportFile() }
            )
        }
    }

    private func updateInitialEntryLimit(_ newValue: Int) {
        let clamped = max(5, min(newValue, 200))
        let meta: AppMeta
        if let existing = appMeta.first(where: { $0.id == AppMeta.sharedID }) {
            meta = existing
        } else {
            let created = AppMeta()
            modelContext.insert(created)
            meta = created
        }
        meta.initialEntryLimit = clamped
        try? modelContext.save()
    }

    private func settingsDecorators<Content: View>(_ content: Content) -> some View {
        let base = content.navigationTitle("設定")
        let withAlerts = settingsAlerts(base)
        let withFiles = settingsFileOperations(withAlerts)
        let withSheets = settingsSheets(withFiles)
        return settingsOverlay(withSheets)
    }

    private func ensureAppMetaExists() {
        guard !didEnsureAppMeta else { return }
        didEnsureAppMeta = true
        if appMeta.first(where: { $0.id == AppMeta.sharedID }) == nil {
            modelContext.insert(AppMeta())
            try? modelContext.save()
        }
    }

    private func settingsAlerts<Content: View>(_ content: Content) -> some View {
        content
            .alert("カテゴリーを削除しますか？", isPresented: $showingFirstDeleteAlert) {
                Button("キャンセル", role: .cancel) { }
                Button("削除する", role: .destructive) {
                    showingSecondDeleteAlert = true
                }
            } message: {
                Text("削除するとカテゴリーに紐づく履歴も削除されます。")
            }
            .alert("本当に削除しますか？", isPresented: $showingSecondDeleteAlert) {
                Button("キャンセル", role: .cancel) { }
                Button("削除を確定", role: .destructive) {
                    if let deleteID = pendingDeleteCategoryID {
                        if let category = categories.first(where: { $0.id == deleteID }) {
                            modelContext.delete(category)
                        }
                    }
                    pendingDeleteCategoryID = nil
                    editingCategory = nil
                }
            } message: {
                Text("この操作は取り消せません。")
            }
            .alert("重複データを削除しますか？", isPresented: $showingFixIDAlert) {
                Button("キャンセル", role: .cancel) { }
                Button("削除する", role: .destructive) {
                    let result = fixDuplicateEntryIDs()
                    backupResultMessage = result
                    showingBackupResult = true
                }
            } message: {
                Text("iCloud同期や復元で2重・3重になった履歴・カテゴリ・項目を1件にまとめます。1台の端末だけで実行し、他の端末に同期されるのを待ってください。")
            }
            .alert("復元が完了しました", isPresented: $showingRestoreCompleted) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(restoreCompletedMessage)
            }
            .alert("結果", isPresented: $showingBackupResult) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(backupResultMessage)
            }
            .alert("バックアップから復元しますか？", isPresented: $showingImportConfirm) {
                Button("キャンセル", role: .cancel) { }
                Button("復元する", role: .destructive) {
                    performImportRestore()
                }
            } message: {
                Text(importConfirmMessage())
            }
            .alert("処理に失敗しました", isPresented: $showingImportError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(importErrorMessage)
            }
            .alert("世の中の出来事の書き出しに失敗しました", isPresented: $showingWorldImportError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(worldImportErrorMessage)
            }
            .alert("旧「世の中の出来事」を削除しますか？", isPresented: $showingLegacyWorldDeleteConfirm) {
                Button("キャンセル", role: .cancel) { }
                Button("削除", role: .destructive) {
                    deleteLegacyWorldEvents()
                }
            } message: {
                Text("旧「世の中の出来事」カテゴリと、その履歴\(legacyWorldEventEntries.count)件を削除します。iCloudで同期している他の端末からも削除されます。世の中の動きは年表に自動で表示されます。")
            }
            .alert("削除に失敗しました", isPresented: $showingLegacyWorldDeleteError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(legacyWorldDeleteErrorMessage)
            }
    }

    private func settingsFileOperations<Content: View>(_ content: Content) -> some View {
        content
            .fileExporter(
                isPresented: $showingExportFile,
                document: exportDocument,
                contentType: .json,
                defaultFilename: "MyHistory-Export"
            ) { _ in }
            .fileExporter(
                isPresented: $showingWorldExportFile,
                document: worldExportDocument,
                contentType: .json,
                defaultFilename: "MyHistory-WorldEvents"
            ) { _ in }
            .fileImporter(
                isPresented: $showingImportFile,
                allowedContentTypes: [.json]
            ) { result in
                handleImportResult(result)
            }
    }

    private func settingsSheets<Content: View>(_ content: Content) -> some View {
        content
            .sheet(isPresented: $showingNewCategory) {
                NewCategorySheet { newCategory in
                    newCategory.orderIndex = (displayCategories.map { $0.orderIndex }.max() ?? -1) + 1
                    modelContext.insert(newCategory)
                    selectedCategoryID = newCategory.id
                }
            }
            .sheet(item: $editingCategory) { category in
                NavigationStack {
                    CategoryEditorView(
                        category: category,
                        onDelete: {
                            pendingDeleteCategoryID = category.id
                            showingFirstDeleteAlert = true
                        },
                        onDone: {
                            editingCategory = nil
                        }
                    )
                    .toolbar {
#if os(iOS)
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完了") {
                                editingCategory = nil
                            }
                        }
#endif
                    }
                }
            }
#if os(iOS)
            .sheet(isPresented: $showingExportShare) {
                if let url = exportShareURL {
                    ActivityShareView(items: [url])
                }
            }
            .sheet(isPresented: $showingWorldExportShare) {
                if let url = worldExportShareURL {
                    ActivityShareView(items: [url])
                }
            }
            .sheet(isPresented: $showingImportPicker) {
                DocumentPickerView(allowedTypes: [.json, .data]) { result in
                    handleImportResult(result)
                }
            }
#endif
    }

    private func settingsOverlay<Content: View>(_ content: Content) -> some View {
        content
            .onAppear {
                normalizeCategoryOrderIfNeeded()
            }
            .overlay {
                if isRestoring {
                    RestoringOverlayView()
                }
            }
    }

    private func startExportFile() {
#if os(macOS)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = exportFileName(prefix: "MyHistory")
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let data = try makeExportPackageData()
                try data.write(to: url)
            } catch {
                importErrorMessage = "書き出しに失敗しました: \(error.localizedDescription)"
                showingImportError = true
            }
        }
#else
        do {
            let data = try makeExportPackageData()
            let url = try writeTempExportFile(prefix: "MyHistory", data: data)
            exportShareURL = url
            showingExportShare = true
        } catch {
            importErrorMessage = "書き出しに失敗しました: \(error.localizedDescription)"
            showingImportError = true
        }
#endif
    }

    private func startImportFile() {
#if os(macOS)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let data = try Data(contentsOf: url)
                let package = try JSONDecoder().decode(ExportPackage.self, from: data)
                importPackage = package
                showingImportConfirm = true
            } catch {
                importErrorMessage = "復元に失敗しました: \(error.localizedDescription)"
                showingImportError = true
            }
        }
#else
        showingImportPicker = true
#endif
    }

    private func handleImportResult(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                let data = try Data(contentsOf: url)
                let package = try JSONDecoder().decode(ExportPackage.self, from: data)
                importPackage = package
                showingImportConfirm = true
            } catch {
                importErrorMessage = "復元に失敗しました: \(error.localizedDescription)"
                showingImportError = true
            }
        case .failure(let error):
            importErrorMessage = "復元に失敗しました: \(error.localizedDescription)"
            showingImportError = true
        }
    }

    private func startWorldExportFile() {
#if os(macOS)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = exportFileName(prefix: "MyHistory-WorldEvents")
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let data = try makeWorldEventsExportPackageData()
                try data.write(to: url)
            } catch {
                worldImportErrorMessage = "書き出しに失敗しました: \(error.localizedDescription)"
                showingWorldImportError = true
            }
        }
#else
        do {
            let data = try makeWorldEventsExportPackageData()
            let url = try writeTempExportFile(prefix: "MyHistory-WorldEvents", data: data)
            worldExportShareURL = url
            showingWorldExportShare = true
        } catch {
            worldImportErrorMessage = "書き出しに失敗しました: \(error.localizedDescription)"
            showingWorldImportError = true
        }
#endif
    }

    private func importConfirmMessage() -> String {
        guard let package = importPackage else {
            return "この端末のデータをバックアップの内容で上書きして復元します。よろしいですか？"
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        let dateText = formatter.string(from: package.createdAt)
        let uniqueCategoryCount = uniqueBackupCategoryCount(for: package.payload)
        return """
        書き出し日時: \(dateText)
        カテゴリ数: \(uniqueCategoryCount)
        履歴数: \(package.payload.entries.count)

        この端末のデータをバックアップの内容で上書きして復元します。よろしいですか？
        """
    }

    private func uniqueBackupCategoryCount(for payload: BackupPayload) -> Int {
        let defaultKeys = Set(DefaultCategoryFactory.defaultCategories().compactMap { $0.defaultKey })
        let entryCounts = Dictionary(grouping: payload.entries.compactMap { $0.categoryID }, by: { $0 })
            .mapValues { $0.count }
        var seenDefaultKeys = Set<String>()
        var result: [BackupCategory] = []

        for category in payload.categories {
            if let key = category.defaultKey, defaultKeys.contains(key) {
                if seenDefaultKeys.contains(key) {
                    continue
                }
                let sameKey = payload.categories.filter { $0.defaultKey == key }
                let keep = sameKey.max { lhs, rhs in
                    let leftScore = (lhs.isDefault ? 1 : 0, entryCounts[lhs.id] ?? 0)
                    let rightScore = (rhs.isDefault ? 1 : 0, entryCounts[rhs.id] ?? 0)
                    return leftScore < rightScore
                }
                if let keep {
                    result.append(keep)
                    seenDefaultKeys.insert(key)
                }
            } else {
                result.append(category)
            }
        }

        return result.count
    }

    private func performImportRestore() {
        guard let package = importPackage else { return }
        onDataReplaced()
        isRestoring = true

        Task { @MainActor in
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(200))
            do {
                try restoreFromPayload(package.payload, meta: package.appMeta)
                isRestoring = false
                restoreCompletedMessage = "バックアップからの復元が完了しました。"
                showingRestoreCompleted = true
            } catch {
                isRestoring = false
                importErrorMessage = "復元に失敗しました: \(error.localizedDescription)"
                showingImportError = true
            }
        }
    }

    // MARK: Retired "世の中の出来事" category

    private var legacyWorldEventCategories: [CategoryModel] {
        categories.filter { $0.defaultKey == SyncIntegrity.worldEventsKey }
    }

    private var legacyWorldEventEntries: [HistoryEntryModel] {
        entries.filter { entry in
            if let category = entry.category {
                return category.defaultKey == SyncIntegrity.worldEventsKey
            }
            return entry.categoryDefaultKeySnapshot == SyncIntegrity.worldEventsKey
        }
    }

    /// Deletes the retired world-events category and its entries. Run only on explicit
    /// user action: the deletion syncs to every device through iCloud.
    private func deleteLegacyWorldEvents() {
        onDataReplaced()
        let entriesToDelete = legacyWorldEventEntries
        let categoriesToDelete = legacyWorldEventCategories
        for entry in entriesToDelete {
            modelContext.delete(entry)
        }
        for category in categoriesToDelete {
            modelContext.delete(category)
        }
        do {
            try modelContext.save()
            AuditLogStore.append("LegacyWorldEventsDeleted entries=\(entriesToDelete.count) categories=\(categoriesToDelete.count)")
            restoreCompletedMessage = "旧「世の中の出来事」を削除しました（\(entriesToDelete.count)件）。"
            showingRestoreCompleted = true
        } catch {
            legacyWorldDeleteErrorMessage = error.localizedDescription
            showingLegacyWorldDeleteError = true
        }
    }

    private func moveCategories(from source: IndexSet, to destination: Int) {
        var ordered = displayCategories
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, category) in ordered.enumerated() {
            category.orderIndex = index
        }
        try? modelContext.save()
    }

    private func moveCategory(_ category: CategoryModel, direction: Int) {
        var ordered = displayCategories
        guard let index = ordered.firstIndex(where: { $0.id == category.id }) else { return }
        let newIndex = index + direction
        guard newIndex >= 0 && newIndex < ordered.count else { return }
        ordered.move(fromOffsets: IndexSet(integer: index), toOffset: newIndex > index ? newIndex + 1 : newIndex)
        for (index, category) in ordered.enumerated() {
            category.orderIndex = index
        }
        try? modelContext.save()
    }

    private func moveCategoryUp(_ category: CategoryModel) {
        moveCategory(category, direction: -1)
    }

    private func moveCategoryDown(_ category: CategoryModel) {
        moveCategory(category, direction: 1)
    }

    private func selectCategory(_ category: CategoryModel) {
        selectedCategoryID = category.id
        editingCategory = category
    }

    private func requestDeleteCategory(_ category: CategoryModel) {
        pendingDeleteCategoryID = category.id
        showingFirstDeleteAlert = true
    }

    private func startAddCategory() {
        showingNewCategory = true
    }

    private func showFixIDAlert() {
        showingFixIDAlert = true
    }

    private func normalizeCategoryOrderIfNeeded() {
        let ordered = displayCategories
        var needsUpdate = false
        for (index, category) in ordered.enumerated() {
            if category.orderIndex != index {
                category.orderIndex = index
                needsUpdate = true
            }
        }
        if needsUpdate {
            try? modelContext.save()
        }
    }

    private func makeExportPackageData() throws -> Data {
        let payload = makeBackupPayload()
        let meta = makeBackupAppMeta()
        let package = ExportPackage(version: 1, createdAt: Date(), appMeta: meta, payload: payload)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        return try encoder.encode(package)
    }

    private func makeWorldEventsExportPackageData() throws -> Data {
        let payload = makeWorldEventsPayload()
        if payload.categories.isEmpty && payload.entries.isEmpty {
            throw BackupStore.BackupError.backupNotFound
        }
        let meta = makeBackupAppMeta()
        let package = ExportPackage(version: 1, createdAt: Date(), appMeta: meta, payload: payload)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        return try encoder.encode(package)
    }

    private func makeBackupPayload() -> BackupPayload {
        BackupPayload(
            createdAt: Date(),
            deviceName: exportDeviceName(),
            devicePlatform: exportDevicePlatform(),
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
    }

    private func makeWorldEventsPayload() -> BackupPayload {
        let worldCategories = categories.filter { $0.defaultKey == "worldEvents" }
        let worldCategoryIDs = Set(worldCategories.map { $0.id })
        let worldEntries = entries.filter { entry in
            if let id = entry.category?.id, worldCategoryIDs.contains(id) {
                return true
            }
            if entry.categoryDefaultKeySnapshot == "worldEvents" {
                return true
            }
            return false
        }
        return BackupPayload(
            createdAt: Date(),
            deviceName: exportDeviceName(),
            devicePlatform: exportDevicePlatform(),
            categories: worldCategories.map { category in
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
            entries: worldEntries.map { entry in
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
    }

    private func makeBackupAppMeta() -> BackupAppMeta {
        if let meta = appMeta.first {
            return BackupAppMeta(
                didSeedDefaults: meta.didSeedDefaults,
                lastSeedAt: meta.lastSeedAt,
                ownerName: meta.ownerName,
                lastNameKana: meta.lastNameKana,
                firstNameKana: meta.firstNameKana,
                lastName: meta.lastName,
                firstName: meta.firstName,
                postalCode: meta.postalCode,
                prefecture: meta.prefecture,
                city: meta.city,
                streetAddress: meta.streetAddress,
                homePhone: meta.homePhone,
                mobilePhone: meta.mobilePhone,
                email: meta.email,
                genderRaw: meta.genderRaw,
                workSummary: meta.workSummary,
                qualifications: meta.qualifications,
                experienceKnowledge: meta.experienceKnowledge,
                selfPR: meta.selfPR,
                profilePhotoData: meta.profilePhotoData,
                birthDate: meta.birthDate,
                bloodTypeRaw: meta.bloodTypeRaw,
                customFieldTypeOptionsData: meta.customFieldTypeOptionsData
            )
        }
        return BackupAppMeta(
            didSeedDefaults: false,
            lastSeedAt: nil,
            ownerName: "",
            lastNameKana: "",
            firstNameKana: "",
            lastName: "",
            firstName: "",
            postalCode: "",
            prefecture: "",
            city: "",
            streetAddress: "",
            homePhone: "",
            mobilePhone: "",
            email: "",
            genderRaw: Gender.unspecified.rawValue,
            workSummary: "",
            qualifications: "",
            experienceKnowledge: "",
            selfPR: "",
            profilePhotoData: Data(),
            birthDate: nil,
            bloodTypeRaw: BloodType.unknown.rawValue,
            customFieldTypeOptionsData: Data()
        )
    }

    private func exportDeviceName() -> String {
#if os(iOS)
        return UIDevice.current.name
#else
        return Host.current().localizedName ?? "Mac"
#endif
    }

    private func exportDevicePlatform() -> String {
#if os(iOS)
        return "iOS"
#else
        return "macOS"
#endif
    }

    private func exportFileName(prefix: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmm"
        let stamp = formatter.string(from: Date())
        return "\(prefix)_\(stamp).json"
    }

    private func writeTempExportFile(prefix: String, data: Data) throws -> URL {
        let filename = exportFileName(prefix: prefix)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try data.write(to: url, options: [.atomic])
        return url
    }

    private func restoreFromPayload(_ payload: BackupPayload, meta: BackupAppMeta?) throws {
        if payload.categories.isEmpty {
            throw BackupStore.BackupError.backupNotFound
        }

        // Upsert by id instead of delete + re-insert so restores never create new CloudKit
        // records for items that already exist (prevents duplicates across devices).
        try SyncIntegrity.restore(payload, scope: .all, in: modelContext)

        if let meta {
            let target = appMeta.first ?? AppMeta(didSeedDefaults: meta.didSeedDefaults)
            if target.id != AppMeta.sharedID {
                target.id = AppMeta.sharedID
            }
            target.didSeedDefaults = meta.didSeedDefaults
            target.lastSeedAt = meta.lastSeedAt
            target.ownerName = meta.ownerName
            target.lastNameKana = meta.lastNameKana
            target.firstNameKana = meta.firstNameKana
            target.lastName = meta.lastName
            target.firstName = meta.firstName
            target.postalCode = meta.postalCode
            target.prefecture = meta.prefecture
            target.city = meta.city
            target.streetAddress = meta.streetAddress
            target.homePhone = meta.homePhone
            target.mobilePhone = meta.mobilePhone
            target.email = meta.email
            target.genderRaw = meta.genderRaw
            target.workSummary = meta.workSummary
            target.qualifications = meta.qualifications
            target.experienceKnowledge = meta.experienceKnowledge
            target.selfPR = meta.selfPR
            target.profilePhotoData = meta.profilePhotoData
            target.birthDate = meta.birthDate
            target.bloodTypeRaw = meta.bloodTypeRaw
            target.customFieldTypeOptionsData = meta.customFieldTypeOptionsData
            if appMeta.first == nil {
                modelContext.insert(target)
            }
        }

        try modelContext.save()
    }

    /// Removes copies created by iCloud sync / repeated restores.
    /// Duplicates are deleted (not re-numbered), so they cannot reappear as separate items.
    private func fixDuplicateEntryIDs() -> String {
        let removed: Int
        do {
            removed = try SyncIntegrity.removeDuplicates(in: modelContext, resolveTies: true)
        } catch {
            return "重複データの削除中にエラーが発生しました: \(error.localizedDescription)"
        }
        if removed == 0 {
            return "重複データは見つかりませんでした。"
        }
        return "重複データを \(removed) 件削除しました。"
    }
}

private struct PersonalSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var appMeta: [AppMeta]

    @State private var didEnsureMeta = false
    @State private var hasBirthDate = false
#if os(iOS)
    @State private var selectedProfilePhotoItem: PhotosPickerItem?
#endif

    private var meta: AppMeta? {
        appMeta.first
    }

    var body: some View {
        Group {
            if let meta {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(alignment: .top, spacing: 24) {
                            personalTextField("氏よみ", text: stringBinding(meta, \.lastNameKana))
                            personalTextField("名よみ", text: stringBinding(meta, \.firstNameKana))
                        }

                        HStack(alignment: .top, spacing: 24) {
                            personalTextField("氏", text: stringBinding(meta, \.lastName, syncOwnerName: true))
                            personalTextField("名", text: stringBinding(meta, \.firstName, syncOwnerName: true))
                        }

                        profilePhotoSection(meta: meta)

                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("生年月日を設定", isOn: $hasBirthDate)

                            DatePicker(
                                "生年月日",
                                selection: Binding(
                                    get: { meta.birthDate ?? Date() },
                                    set: {
                                        meta.birthDate = $0
                                        persistMeta()
                                    }
                                ),
                                displayedComponents: .date
                            )
                            .disabled(!hasBirthDate)
                        }

                        HStack(spacing: 12) {
                            Text("性別")
                                .font(.headline)
                            Picker("性別", selection: Binding(
                                get: { meta.gender },
                                set: {
                                    meta.gender = $0
                                    persistMeta()
                                }
                            )) {
                                ForEach(Gender.allCases) { gender in
                                    Text(gender.displayName).tag(gender)
                                }
                            }
                            .pickerStyle(.menu)

                            Text("血液型")
                                .font(.headline)
                            Picker("血液型", selection: Binding(
                                get: { meta.bloodType },
                                set: {
                                    meta.bloodType = $0
                                    persistMeta()
                                }
                            )) {
                                ForEach(BloodType.allCases) { type in
                                    Text(type.displayName).tag(type)
                                }
                            }
                            .pickerStyle(.menu)
                        }

                        personalTextField("郵便番号（自動入力対応）", text: stringBinding(meta, \.postalCode))
                        personalTextField("都道府県", text: stringBinding(meta, \.prefecture))
                        personalTextField("市区町村", text: stringBinding(meta, \.city))
                        personalTextField("それ以下の住所", text: stringBinding(meta, \.streetAddress))
                        personalTextField("自宅電話番号", text: stringBinding(meta, \.homePhone))
                        personalTextField("携帯電話番号", text: stringBinding(meta, \.mobilePhone))
                        personalTextField("メール", text: stringBinding(meta, \.email))
                        personalTextArea("職務要約", text: stringBinding(meta, \.workSummary), minHeight: 110)
                        personalTextArea("資格・特技", text: stringBinding(meta, \.qualifications), minHeight: 110)
                        personalTextArea("活かせる経験・知識・技術等", text: stringBinding(meta, \.experienceKnowledge), minHeight: 130)
                        personalTextArea("自己PR", text: stringBinding(meta, \.selfPR), minHeight: 130)
                    }
                    .frame(maxWidth: 980, alignment: .leading)
                    .padding(24)
                }
#if os(iOS)
                .onChange(of: selectedProfilePhotoItem) { _, newItem in
                    Task {
                        await loadProfilePhoto(newItem, into: meta)
                    }
                }
#endif
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            ensureMeta()
        }
        .onChange(of: hasBirthDate) { _, newValue in
            guard let meta else { return }
            if newValue {
                if meta.birthDate == nil {
                    meta.birthDate = Date()
                }
            } else {
                meta.birthDate = nil
            }
            persistMeta()
        }
    }

    private func ensureMeta() {
        guard !didEnsureMeta else { return }
        didEnsureMeta = true
        if meta == nil {
            let newMeta = AppMeta(didSeedDefaults: true)
            modelContext.insert(newMeta)
            persistMeta()
        }
        backfillSplitNameIfNeeded()
        hasBirthDate = meta?.birthDate != nil
    }

    private func backfillSplitNameIfNeeded() {
        guard let meta else { return }
        guard meta.lastName.isEmpty, meta.firstName.isEmpty, !meta.ownerName.isEmpty else { return }
        let parts = meta.ownerName.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if parts.count >= 2 {
            meta.lastName = parts[0]
            meta.firstName = parts.dropFirst().joined(separator: " ")
        } else {
            meta.lastName = meta.ownerName
        }
        persistMeta()
    }

    private func stringBinding(
        _ meta: AppMeta,
        _ keyPath: ReferenceWritableKeyPath<AppMeta, String>,
        syncOwnerName: Bool = false
    ) -> Binding<String> {
        Binding(
            get: { meta[keyPath: keyPath] },
            set: { newValue in
                meta[keyPath: keyPath] = newValue
                if syncOwnerName {
                    updateOwnerName(meta)
                }
                persistMeta()
            }
        )
    }

    private func updateOwnerName(_ meta: AppMeta) {
        meta.ownerName = [meta.lastName, meta.firstName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func personalTextField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func personalTextArea(_ title: String, text: Binding<String>, minHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
            TextEditor(text: text)
                .font(.body)
                .frame(minHeight: minHeight)
                .padding(4)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                )
        }
    }

    private func profilePhotoSection(meta: AppMeta) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("掲載用写真")
                .font(.headline)

            profilePhotoPreview(meta.profilePhotoData)

            HStack(spacing: 8) {
#if os(iOS)
                PhotosPicker(selection: $selectedProfilePhotoItem, matching: .images) {
                    Text("ファイルを選択")
                }
                .buttonStyle(.bordered)
#else
                Button("ファイルを選択") {
                    selectProfilePhoto(for: meta)
                }
                .buttonStyle(.bordered)
#endif
                Text(meta.profilePhotoData.isEmpty ? "選択されていません" : "選択済み")
                    .foregroundStyle(.secondary)

                if !meta.profilePhotoData.isEmpty {
                    Button("削除", role: .destructive) {
                        meta.profilePhotoData = Data()
                        persistMeta()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    @ViewBuilder
    private func profilePhotoPreview(_ data: Data) -> some View {
        if data.isEmpty {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.secondary.opacity(0.12))
                .frame(width: 160, height: 200)
                .overlay {
                    Image(systemName: "person.crop.rectangle")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
        } else {
#if os(iOS)
            if let image = cachedUIImage(from: data, maxPixelSize: 480, kind: "profile-photo") {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 160, height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
            }
#else
            if let image = cachedNSImage(from: data, maxPixelSize: 480, kind: "profile-photo") {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 160, height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
            }
#endif
        }
    }

#if os(iOS)
    @MainActor
    private func loadProfilePhoto(_ item: PhotosPickerItem?, into meta: AppMeta) async {
        guard let item,
              let data = try? await item.loadTransferable(type: Data.self) else {
            return
        }
        meta.profilePhotoData = compressImageData(data) ?? data
        persistMeta()
    }
#endif

#if os(macOS)
    private func selectProfilePhoto(for meta: AppMeta) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK,
                  let url = panel.url,
                  let data = try? Data(contentsOf: url) else {
                return
            }
            DispatchQueue.main.async {
                meta.profilePhotoData = compressImageData(data) ?? data
                persistMeta()
            }
        }
    }
#endif

    private func persistMeta() {
        do {
            try modelContext.save()
        } catch {
            // Non-blocking; CloudKit will retry.
        }
    }
}

private struct CategoryRowView: View {
    var category: CategoryModel
    var entryCount: Int
    var isProtected: Bool
    var onSelect: () -> Void

    var body: some View {
        Button {
            onSelect()
        } label: {
            HStack {
                Circle()
                    .fill(category.color)
                    .frame(width: 10, height: 10)
                Text(category.name)
                Spacer()
                if isProtected {
                    Text("デフォルト")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
                }
                Text("\(entryCount)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct CategorySettingsRow: View {
    var category: CategoryModel
    var entryCount: Int
    var isProtected: Bool
    var onSelect: () -> Void
    var onMoveUp: () -> Void
    var onMoveDown: () -> Void

    var body: some View {
        HStack {
#if os(macOS)
            VStack(spacing: 2) {
                Button(action: onMoveUp) {
                    Image(systemName: "chevron.up")
                        .font(.caption)
                }
                .buttonStyle(.borderless)

                Button(action: onMoveDown) {
                    Image(systemName: "chevron.down")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }
            .padding(.trailing, 8)
#endif
            CategoryRowView(
                category: category,
                entryCount: entryCount,
                isProtected: isProtected,
                onSelect: onSelect
            )
        }
    }
}

// MARK: - Settings (unified)

private enum SettingsTab: String, CaseIterable, Identifiable {
    case basic
    case personal
    case category
    case data

    var id: String { rawValue }

    var title: String {
        switch self {
        case .basic: return "基本設定"
        case .personal: return "個人設定"
        case .category: return "カテゴリー"
        case .data: return "データ管理"
        }
    }

    var systemImage: String {
        switch self {
        case .basic: return "gearshape"
        case .personal: return "person.crop.circle"
        case .category: return "square.grid.2x2"
        case .data: return "externaldrive"
        }
    }
}

/// Entry point for the unified settings screen. Used by the iOS detail view and the macOS Settings scene.
struct AppSettingsView: View {
    /// Called after a restore / world-events update replaced data, so the caller can return to the list.
    var onDataReplaced: () -> Void = {}

    var body: some View {
        CategorySettingsView(onDataReplaced: onDataReplaced)
    }
}

/// Pill-shaped segmented bar with an icon above each label (iOS).
private struct SettingsTabBar: View {
    @Binding var selection: SettingsTab
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SettingsTab.allCases) { tab in
                let isSelected = tab == selection
                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        selection = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 20, weight: .semibold))
                        Text(tab.title)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Color.accentColor.opacity(0.15))
                                .matchedGeometryEffect(id: "selected", in: highlight)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .glassEffect(.regular, in: .capsule)
    }
}

/// Circular profile image taken from 個人設定.
private struct ProfileAvatarView: View {
    var data: Data
    var size: CGFloat = 72

    var body: some View {
        Group {
            if !data.isEmpty, let image = platformImage {
                image
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 1))
    }

    private var platformImage: Image? {
#if os(iOS)
        cachedUIImage(from: data, maxPixelSize: 480, kind: "profile-photo").map { Image(uiImage: $0) }
#else
        cachedNSImage(from: data, maxPixelSize: 480, kind: "profile-photo").map { Image(nsImage: $0) }
#endif
    }
}

private struct BasicSettingsView: View {
    var meta: AppMeta?
    var onChangeInitialEntryLimit: (Int) -> Void

    @AppStorage(AppLockController.enabledKey) private var appLockEnabled = false
    @State private var lockErrorMessage = ""
    @State private var showingLockError = false

    private var displayName: String {
        guard let meta else { return "" }
        let name = [meta.lastName, meta.firstName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return name.isEmpty ? meta.ownerName : name
    }

    private var versionText: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
    }

    private var buildText: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
    }

    var body: some View {
        let biometry = BiometricAuth.biometryName()
        Form {
            Section("プロフィール") {
                HStack(spacing: 16) {
                    ProfileAvatarView(data: meta?.profilePhotoData ?? Data())
                    VStack(alignment: .leading, spacing: 4) {
                        Text(displayName.isEmpty ? "名前未設定" : displayName)
                            .font(.title3.weight(.semibold))
                        Text("写真と名前は「個人設定」で変更できます。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                let current = meta?.initialEntryLimit ?? 20
                Stepper(
                    value: Binding(get: { current }, set: { onChangeInitialEntryLimit($0) }),
                    in: 5...200,
                    step: 5
                ) {
                    LabeledContent("初期表示件数", value: "\(current)件")
                }
            } header: {
                Text("表示")
            } footer: {
                Text("年表/一覧の初期表示件数です。")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { appLockEnabled },
                    set: { newValue in setAppLock(newValue) }
                )) {
                    Label("\(biometry)でロック", systemImage: BiometricAuth.biometrySystemImage())
                }
            } header: {
                Text("セキュリティ")
            } footer: {
                Text("オンにすると、起動時とアプリに戻ったときに\(biometry)での解除が必要になります。")
            }

            Section("アプリ情報") {
                LabeledContent("バージョン", value: versionText)
                LabeledContent("ビルド", value: buildText)
            }
        }
        .formStyle(.grouped)
        .alert("ロックを設定できません", isPresented: $showingLockError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(lockErrorMessage)
        }
    }

    private func setAppLock(_ enabled: Bool) {
        guard enabled else {
            appLockEnabled = false
            return
        }
        guard BiometricAuth.canAuthenticate() else {
            lockErrorMessage = "この端末では\(BiometricAuth.biometryName())またはパスコードが設定されていません。"
            showingLockError = true
            return
        }
        // Confirm the user can actually unlock before turning the lock on.
        Task {
            if await BiometricAuth.authenticate(reason: "アプリのロックを有効にします") {
                appLockEnabled = true
            }
        }
    }
}

private struct CategorySettingsSectionView: View {
    var categories: [CategoryModel]
    var entryCountByID: [UUID: Int]
    var isProtected: (CategoryModel) -> Bool
    var onSelect: (CategoryModel) -> Void
    var onMoveUp: (CategoryModel) -> Void
    var onMoveDown: (CategoryModel) -> Void
    var onMove: (IndexSet, Int) -> Void
    var onAdd: () -> Void
    var onRequestDelete: (CategoryModel) -> Void

    var body: some View {
        Form {
            Section {
                ForEach(categories) { category in
                    let protected = isProtected(category)
                    CategorySettingsRow(
                        category: category,
                        entryCount: entryCountByID[category.id] ?? 0,
                        isProtected: protected,
                        onSelect: { onSelect(category) },
                        onMoveUp: { onMoveUp(category) },
                        onMoveDown: { onMoveDown(category) }
                    )
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if !protected {
                            Button(role: .destructive) {
                                onRequestDelete(category)
                            } label: {
                                Text("削除")
                            }
                        }
                    }
                }
#if os(iOS)
                .onMove(perform: onMove)
#endif
            } footer: {
                Text("カテゴリーをタップすると名前・色・項目を編集できます。")
            }

            Section {
                Button(action: onAdd) {
                    Label("新規カテゴリー追加", systemImage: "plus")
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct DataManagementSectionView: View {
    var legacyWorldEntryCount: Int
    var hasLegacyWorldCategory: Bool
    var onDeleteLegacyWorld: () -> Void
    var onExportFile: () -> Void
    var onImportFile: () -> Void
    var onFixDuplicates: () -> Void
    var onWorldExport: () -> Void

    private var worldEventStore: WorldEventStockStore { .shared }

    var body: some View {
        Form {
            Section {
                Button {
                    Task { await worldEventStore.refresh() }
                } label: {
                    HStack {
                        Label("世の中の動きを更新", systemImage: "globe.asia.australia")
                        if worldEventStore.isLoading {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(worldEventStore.isLoading)
            } header: {
                Text("世の中の動き")
            } footer: {
                Text(worldEventStatusText)
            }

            if hasLegacyWorldCategory || legacyWorldEntryCount > 0 {
                Section {
                    Button(role: .destructive, action: onDeleteLegacyWorld) {
                        Label("旧「世の中の出来事」を削除（\(legacyWorldEntryCount)件）", systemImage: "trash")
                    }
                } footer: {
                    Text("「世の中の出来事」カテゴリは廃止され、年表の「世の中の動き」に置き換わりました。旧データが不要になったら削除してください。")
                }
            }

            Section {
                Button(action: onExportFile) {
                    Label("データのバックアップ", systemImage: "square.and.arrow.up")
                }
                Button(action: onImportFile) {
                    Label("バックアップからの復元", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("バックアップ")
            } footer: {
                Text("すべてのデータをファイルに書き出し、そのファイルから復元できます。")
            }

            Section {
                Button(action: onFixDuplicates) {
                    Label("重複データを削除", systemImage: "wand.and.stars")
                }
#if DEBUG
                Button(action: onWorldExport) {
                    Label("旧「世の中の出来事」を書き出し（移行用）", systemImage: "globe.asia.australia.fill")
                }
#endif
            } header: {
                Text("メンテナンス")
            }
        }
        .formStyle(.grouped)
    }

    private var worldEventStatusText: String {
        if let message = worldEventStore.lastErrorMessage, worldEventStore.events.isEmpty {
            return "取得に失敗しました: \(message)"
        }
        guard let generatedAt = worldEventStore.generatedAt else {
            return "年表に表示する世の中の出来事を取得します。"
        }
        return "\(worldEventStore.events.count)件・\(generatedAt.formatted(date: .abbreviated, time: .shortened)) 更新"
    }
}

// MARK: - App lock (Face ID / Touch ID)

enum BiometricAuth {
    nonisolated static func biometryType() -> LABiometryType {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType
    }

    nonisolated static func biometryName() -> String {
        switch biometryType() {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "パスコード"
        }
    }

    nonisolated static func biometrySystemImage() -> String {
        switch biometryType() {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        default: return "lock"
        }
    }

    /// Biometrics with passcode fallback, so the user is never locked out.
    nonisolated static func canAuthenticate() -> Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    nonisolated static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}

@MainActor
@Observable
final class AppLockController {
    static let shared = AppLockController()
    static let enabledKey = "appLockEnabled"

    private(set) var isLocked: Bool
    private var needsPrompt: Bool
    private var isAuthenticating = false

    private init() {
        let enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        isLocked = enabled
        needsPrompt = enabled
    }

    private var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    func lockIfEnabled() {
        guard isEnabled else { return }
        isLocked = true
        needsPrompt = true
    }

    /// Prompts automatically only once per lock (avoids prompt loops after a cancel).
    func promptIfNeeded() async {
        guard needsPrompt else { return }
        needsPrompt = false
        await unlock()
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        // If the lock was turned off or authentication is no longer possible
        // (e.g. passcode removed), don't keep the user out of their data.
        guard isEnabled, BiometricAuth.canAuthenticate() else {
            isLocked = false
            return
        }
        isAuthenticating = true
        let success = await BiometricAuth.authenticate(reason: "じぶん年表のロックを解除します")
        isAuthenticating = false
        if success {
            isLocked = false
        }
    }
}

private struct AppLockGate: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    private let lock = AppLockController.shared

    func body(content: Content) -> some View {
        content
            .overlay {
                if lock.isLocked {
                    AppLockView {
                        Task { await lock.unlock() }
                    }
                    .transition(.opacity)
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                switch newPhase {
                case .background:
                    lock.lockIfEnabled()
                case .active:
                    Task { await lock.promptIfNeeded() }
                default:
                    break
                }
            }
            .task {
                await lock.promptIfNeeded()
            }
    }
}

extension View {
    /// Covers the view with a lock screen while the app is locked.
    func appLockGate() -> some View {
        modifier(AppLockGate())
    }
}

private struct AppLockView: View {
    var onUnlock: () -> Void

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.background)
                .ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                Text("じぶん年表はロックされています")
                    .font(.headline)
                Button {
                    onUnlock()
                } label: {
                    Label("\(BiometricAuth.biometryName())でロック解除", systemImage: BiometricAuth.biometrySystemImage())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
            }
        }
    }
}


private struct AuditLogShareView: View {
    var text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.footnote)
                    .textSelection(.enabled)
                    .padding()
            }
            .navigationTitle("監査ログ")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                }
#if os(iOS)
                ToolbarItem(placement: .secondaryAction) {
                    ShareLink(item: text) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
#endif
            }
        }
    }
}

private struct NewCategorySheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var color = Color.accentColor
    @State private var fieldName = ""
    @State private var fieldType: FieldType = .text
    @State private var customFields: [FieldDefinitionModel] = []

    var onSave: (CategoryModel) -> Void

    var body: some View {
        NavigationStack {
            Group {
                #if os(macOS)
                ScrollView {
                    newCategoryForm
                        .scrollDisabled(true)
                        .padding(20)
                        .frame(maxWidth: 720)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                #else
                newCategoryForm
                #endif
            }
            .navigationTitle("カテゴリー作成")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let newCategory = DefaultCategoryFactory.makeCustomCategory(name: name, color: color, customFields: customFields)
                        onSave(newCategory)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var newCategoryForm: some View {
        Form {
            Section("カテゴリー情報") {
                TextField("カテゴリー名", text: $name)
                ColorPicker("カテゴリー背景色", selection: $color, supportsOpacity: false)
            }

            Section("追加フィールド") {
                HStack {
                    TextField("フィールド名", text: $fieldName)
                    Picker("種類", selection: $fieldType) {
                        ForEach(FieldType.customCases) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    .pickerStyle(.menu)
                    Button("追加") {
                        guard !fieldName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                        customFields.append(
                            FieldDefinitionModel(
                                name: fieldName,
                                type: fieldType,
                                orderIndex: customFields.count
                            )
                        )
                        fieldName = ""
                        fieldType = .text
                    }
                }

                List {
                    ForEach(customFields) { field in
                        HStack {
                            Text(field.name)
                            Spacer()
                            Text(field.type.displayName)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { offsets in
                        customFields.remove(atOffsets: offsets)
                        for (index, field) in customFields.enumerated() {
                            field.orderIndex = index
                        }
                    }
                }
                .listStyle(.plain)
                .frame(minHeight: 200, maxHeight: 320)
            }
        }
    }
}

private struct CategoryEditorView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var category: CategoryModel
    var onDelete: () -> Void
    var onDone: () -> Void

    @State private var newFieldName = ""
    @State private var newFieldType: FieldType = .text

    var body: some View {
        Group {
            #if os(macOS)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(category.name)
                        .font(.title2)
                        .fontWeight(.semibold)
                    editorForm
                }
                .scrollDisabled(true)
                .padding(20)
                .frame(maxWidth: 720, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom) {
                if !category.isDefault {
                    VStack(spacing: 8) {
                        Divider()
                        HStack {
                            Button("カテゴリー削除") {
                                onDelete()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                            Spacer()
                            Button("完了") {
                                onDone()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 8) {
                        Divider()
                        HStack {
                            Text("デフォルトカテゴリーは編集できません。")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("完了") {
                                onDone()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
                }
            }
            #else
            editorForm
                .navigationTitle(category.name)
            #endif
        }
    }

    private var editorForm: some View {
#if os(macOS)
        macEditorForm
#else
        Form {
            Section {
                HStack {
                    Text("カテゴリー情報")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                TextField("カテゴリー名", text: $category.name)
                    .disabled(category.isDefault)
                ColorPicker(
                    "カテゴリー背景色",
                    selection: Binding(get: { category.color }, set: { category.setColor($0) }),
                    supportsOpacity: false
                )
                .disabled(false)
            }
            Divider()

            Section {
                HStack {
                    Text("フィールド一覧")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                List {
                    ForEach(category.orderedFields()) { field in
                        CategoryFieldRow(field: field, isDefaultCategory: category.isDefault)
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    }
                    .onDelete { offsets in
                        let ordered = category.orderedFields()
                        let deletable = offsets.compactMap { ordered[$0] }.filter { !$0.isStandard }
                        var current = category.fields ?? []
                        deletable.forEach { field in
                            if let index = current.firstIndex(where: { $0.id == field.id }) {
                                current.remove(at: index)
                            }
                            modelContext.delete(field)
                        }
                        category.fields = current
                        resetFieldOrder()
                    }
                    .onMove { source, destination in
                        var ordered = category.orderedFields()
                        ordered.move(fromOffsets: source, toOffset: destination)
                        for (index, field) in ordered.enumerated() {
                            field.orderIndex = index
                        }
                    }
                }
                .listStyle(.plain)
                .frame(minHeight: 240, maxHeight: 420)
            }
            Divider()

            Section {
                HStack {
                    Text("フィールド追加")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                TextField("", text: $newFieldName, prompt: Text("フィールド名"))
                Picker("", selection: $newFieldType) {
                    ForEach(FieldType.customCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .pickerStyle(.menu)
                Button("追加") {
                    guard !newFieldName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    let orderIndex = category.orderedFields().count
                    var current = category.fields ?? []
                    current.append(
                        FieldDefinitionModel(
                            name: newFieldName,
                            type: newFieldType,
                            orderIndex: orderIndex
                        )
                    )
                    category.fields = current
                    newFieldName = ""
                    newFieldType = .text
                }
            }
            Divider()

            Section {
                HStack {
                    Text("一覧に表示する項目")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                ForEach(category.orderedFields()) { field in
                    Button {
                        toggleDisplayField(field)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isDisplayField(field) ? "checkmark.square" : "square")
                                .foregroundStyle(isDisplayField(field) ? Color.accentColor : .secondary)
                            Text(field.name)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider()

            Section {
                if !category.isDefault {
                    HStack {
                        Spacer()
                        Button("カテゴリー削除", role: .destructive) {
                            onDelete()
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                } else {
                    Text("デフォルトカテゴリーは編集できません。")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .toolbar {
#if os(iOS)
            ToolbarItem(placement: .primaryAction) {
                EditButton()
            }
#endif
        }
#endif
    }

    #if os(macOS)
    private var macEditorForm: some View {
        let labelWidth: CGFloat = 120
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("カテゴリー情報")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("カテゴリー名")
                    .frame(width: labelWidth, alignment: .leading)
                TextField("", text: $category.name)
                    .disabled(category.isDefault)
            }

            HStack(alignment: .center, spacing: 12) {
                Text("カテゴリー背景色")
                    .frame(width: labelWidth, alignment: .leading)
                ColorPicker(
                    "",
                    selection: Binding(get: { category.color }, set: { category.setColor($0) }),
                    supportsOpacity: false
                )
                .labelsHidden()
                .disabled(false)
                Spacer()
            }

            Divider()

            HStack(alignment: .top, spacing: 12) {
                Text("フィールド一覧")
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .frame(width: labelWidth, alignment: .leading)
                Spacer()
            }

            HStack(alignment: .top, spacing: 12) {
                Text("")
                    .frame(width: labelWidth, alignment: .leading)
                List {
                    ForEach(category.orderedFields()) { field in
                        CategoryFieldRow(field: field, isDefaultCategory: category.isDefault)
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    }
                    .onDelete { offsets in
                        guard !category.isDefault else { return }
                        let ordered = category.orderedFields()
                        let deletable = offsets.compactMap { ordered[$0] }.filter { !$0.isStandard }
                        var current = category.fields ?? []
                        deletable.forEach { field in
                            if let index = current.firstIndex(where: { $0.id == field.id }) {
                                current.remove(at: index)
                            }
                            modelContext.delete(field)
                        }
                        category.fields = current
                        resetFieldOrder()
                    }
                    .onMove { source, destination in
                        var ordered = category.orderedFields()
                        ordered.move(fromOffsets: source, toOffset: destination)
                        for (index, field) in ordered.enumerated() {
                            field.orderIndex = index
                        }
                    }
                }
                .listStyle(.plain)
                .frame(minHeight: 240, maxHeight: 360)
            }

            Divider()

            HStack(alignment: .top, spacing: 12) {
                Text("フィールド追加")
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .frame(width: labelWidth, alignment: .leading)
                Spacer()
            }

            HStack(alignment: .top, spacing: 12) {
                Text("")
                    .frame(width: labelWidth, alignment: .leading)
                VStack(alignment: .leading, spacing: 8) {
                    TextField("", text: $newFieldName, prompt: Text("フィールド名"))
                    Picker("", selection: $newFieldType) {
                        ForEach(FieldType.customCases) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    .pickerStyle(.menu)
                    Button("追加") {
                        guard !newFieldName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                        let orderIndex = category.orderedFields().count
                        var current = category.fields ?? []
                        current.append(
                            FieldDefinitionModel(
                                name: newFieldName,
                                type: newFieldType,
                                orderIndex: orderIndex
                            )
                        )
                        category.fields = current
                        newFieldName = ""
                        newFieldType = .text
                    }
                }
            }

            Divider()

            HStack(alignment: .top, spacing: 12) {
                Text("一覧に表示する項目")
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .frame(width: labelWidth, alignment: .leading)
                Spacer()
            }

            HStack(alignment: .top, spacing: 12) {
                Text("")
                    .frame(width: labelWidth, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(category.orderedFields()) { field in
                        Button {
                            toggleDisplayField(field)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: isDisplayField(field) ? "checkmark.square" : "square")
                                    .foregroundStyle(isDisplayField(field) ? Color.accentColor : .secondary)
                                Text(field.name)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

        }
    }
    #endif

    private func resetFieldOrder() {
        let ordered = category.orderedFields()
        for (index, field) in ordered.enumerated() {
            field.orderIndex = index
        }
        category.fields = ordered
    }

    private func isDisplayField(_ field: FieldDefinitionModel) -> Bool {
        category.displayFieldIDs().contains(field.id)
    }

    private func toggleDisplayField(_ field: FieldDefinitionModel) {
        var ids = category.displayFieldIDs()
        if let index = ids.firstIndex(of: field.id) {
            ids.remove(at: index)
        } else {
            ids.append(field.id)
        }
        category.setDisplayFieldIDs(ids)
    }
}

private struct CategoryFieldRow: View {
    @Bindable var field: FieldDefinitionModel
    var isDefaultCategory: Bool

    var body: some View {
        HStack {
            TextField(field.name, text: $field.name)
                .textFieldStyle(.plain)
                .disabled(field.isStandard)
            Spacer()
            Picker("", selection: Binding(get: { field.type }, set: { field.typeRaw = $0.rawValue })) {
                ForEach(FieldType.customCases) { type in
                    Text(type.displayName).tag(type)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .disabled(field.isStandard)
            requiredToggle
            if field.isStandard {
                Text("標準")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .deleteDisabled(field.isStandard)
    }

    @ViewBuilder
    private var requiredToggle: some View {
#if os(iOS)
        Button {
            field.isRequired.toggle()
        } label: {
            Image(systemName: field.isRequired ? "checkmark.square" : "square")
                .foregroundStyle(field.isRequired ? Color.accentColor : .secondary)
        }
        .buttonStyle(.plain)
        .disabled(field.isStandard)
#else
        Toggle("", isOn: $field.isRequired)
            .labelsHidden()
            .toggleStyle(.checkbox)
            .disabled(field.isStandard)
#endif
    }
}

private struct HistoryPhotoCarousel: View {
    var photoData: [Data]
    @Binding var selection: Int

    var body: some View {
#if os(iOS)
        TabView(selection: $selection) {
            ForEach(Array(photoData.enumerated()), id: \.offset) { index, data in
                if let image = cachedUIImage(from: data, maxPixelSize: ImageDecode.cardMaxPixel, kind: "card") {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .tag(index)
                }
            }
        }
        .tabViewStyle(.page)
        .onAppear {
            if selection >= photoData.count {
                selection = 0
            }
        }
#else
        TabView(selection: $selection) {
            ForEach(Array(photoData.enumerated()), id: \.offset) { index, data in
                if let image = cachedNSImage(from: data, maxPixelSize: ImageDecode.cardMaxPixel, kind: "card") {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .tag(index)
                }
            }
        }
        .tabViewStyle(.automatic)
        .onAppear {
            if selection >= photoData.count {
                selection = 0
            }
        }
#endif
    }
}

private struct SinglePhotoView: View {
    var data: Data

    var body: some View {
#if os(iOS)
        if let image = cachedUIImage(from: data, maxPixelSize: ImageDecode.cardMaxPixel, kind: "card") {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
#else
        if let image = cachedNSImage(from: data, maxPixelSize: ImageDecode.cardMaxPixel, kind: "card") {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
#endif
    }
}

private struct HistoryPreviewView: View {
    @Environment(\.dismiss) private var dismiss
    var entry: HistoryEntryModel

    @State private var showingPhotoDetail = false
    @State private var selectedPhotoIndex = 0
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif

    var body: some View {
        ZStack {
#if os(iOS)
            if horizontalSizeClass == .compact {
                GeometryReader { proxy in
                    ScrollView {
                        previewContent
                            .padding(.vertical, 16)
                            .frame(width: proxy.size.width * 0.96)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            } else {
                ScrollView {
                    previewContent
                        .padding()
                }
            }
#else
            ScrollView {
                previewContent
                    .padding()
            }
#endif
            if showingPhotoDetail {
                ZStack {
                    Color.clear
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { showingPhotoDetail = false }
                    PhotoDetailOverlayContent(
                        photoData: entry.photoDataList(),
                        selectedIndex: $selectedPhotoIndex
                    )
                    .padding(12)
                }
            }
        }
        .navigationTitle("")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("閉じる") { dismiss() }
            }
        }
    }

    private var previewContent: some View {
        let photoData = entry.photoDataList()

        return VStack(alignment: .leading, spacing: 26) {
            Group {
                if !photoData.isEmpty {
                    PreviewPhotoMosaic(
                        photoData: photoData,
                        selectedIndex: $selectedPhotoIndex,
                        showingDetail: $showingPhotoDetail
                    )
                } else {
                    RoundedRectangle(cornerRadius: 28)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.secondary.opacity(0.12),
                                    Color.secondary.opacity(0.04)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 46, weight: .medium))
                                .foregroundStyle(.secondary.opacity(0.5))
                        )
                        .frame(height: 220)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 6)

            VStack(alignment: .leading, spacing: 14) {
                if let category = entry.category {
                    Text(category.name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Text(entry.primaryText(category: entry.category))
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                Text(entry.dateRangeText())
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                HistoryDetailListView(entry: entry)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 24)
                    .fill(previewBackgroundColor.opacity(0.96))
                    .shadow(color: .black.opacity(0.08), radius: 18, x: 0, y: 10)
            )
        }
    }

    private var previewBackgroundColor: Color {
#if os(macOS)
        return Color(nsColor: NSColor.windowBackgroundColor)
#else
        return Color(uiColor: UIColor.systemBackground)
#endif
    }

}

private struct PreviewPhotoMosaic: View {
    var photoData: [Data]
    @Binding var selectedIndex: Int
    @Binding var showingDetail: Bool
    @State private var measuredWidth: CGFloat = 0

    private struct TilePlacement: Identifiable {
        let index: Int
        let data: Data
        let height: CGFloat

        var id: Int { index }
    }

    private let spacing: CGFloat = 3

    var body: some View {
        GeometryReader { proxy in
            let columnCount = resolvedColumnCount(for: proxy.size.width)
            let columnWidth = ((proxy.size.width - (CGFloat(columnCount - 1) * spacing)) / CGFloat(columnCount)).rounded(.down)
            let layout = masonryLayout(columnCount: columnCount, columnWidth: columnWidth)

            HStack(alignment: .top, spacing: spacing) {
                ForEach(Array(layout.columns.enumerated()), id: \.offset) { _, column in
                    VStack(spacing: spacing) {
                        ForEach(column) { item in
                            mosaicTile(data: item.data, index: item.index, height: item.height)
                        }
                    }
                }
            }
            .frame(height: layout.maxHeight, alignment: .top)
            .onAppear {
                updateMeasuredWidth(proxy.size.width)
            }
            .onChange(of: proxy.size.width) { _, newWidth in
                updateMeasuredWidth(newWidth)
            }
        }
        .frame(height: totalHeight(forWidth: measuredWidth > 0 ? measuredWidth : idealMosaicWidth))
    }

    private var idealMosaicWidth: CGFloat {
#if os(iOS)
        360
#else
        900
#endif
    }

    private func resolvedColumnCount(for width: CGFloat) -> Int {
        if width >= 1200 { return 5 }
        if width >= 900 { return 4 }
        if width >= 640 { return 3 }
        return 2
    }

    private func masonryLayout(columnCount: Int, columnWidth: CGFloat) -> (columns: [[TilePlacement]], maxHeight: CGFloat) {
        guard columnCount > 0 else { return ([], 0) }

        var columns = Array(repeating: [TilePlacement](), count: columnCount)
        var columnHeights = Array(repeating: CGFloat.zero, count: columnCount)

        for (index, data) in photoData.enumerated() {
            let size = imagePixelSize(from: data)
            let ratio = size.width > 0 ? (size.height / size.width) : 1
            let rawHeight = max(120, columnWidth * ratio)
            let height = min(rawHeight, columnWidth * 1.75)
            let targetColumn = columnHeights.enumerated().min(by: { $0.element < $1.element })?.offset ?? 0
            columns[targetColumn].append(TilePlacement(index: index, data: data, height: height))
            columnHeights[targetColumn] += height + spacing
        }

        let maxHeight = max(0, (columnHeights.max() ?? 0) - spacing)
        return (columns, maxHeight)
    }

    private func totalHeight(forWidth width: CGFloat) -> CGFloat {
        let columns = resolvedColumnCount(for: width)
        let columnWidth = max(1, (width - (CGFloat(columns - 1) * spacing)) / CGFloat(columns))
        return masonryLayout(columnCount: columns, columnWidth: columnWidth).maxHeight
    }

    @ViewBuilder
    private func mosaicTile(data: Data, index: Int, height: CGFloat?) -> some View {
        let tileHeight = height ?? 420

        ZStack(alignment: .topTrailing) {
#if os(iOS)
            if let image = cachedUIImage(from: data, maxPixelSize: 1600, kind: "preview-mosaic") {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
#else
            if let image = cachedNSImage(from: data, maxPixelSize: 1600, kind: "preview-mosaic") {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
#endif
        }
        .frame(maxWidth: .infinity)
        .frame(height: tileHeight)
        .overlay {
            if index == selectedIndex {
                Rectangle()
                    .stroke(Color.white.opacity(0.9), lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            selectedIndex = index
            showingDetail = true
        }
        .contextMenu {
            Button {
                Task { await PhotoDownloader.download(data, index: index) }
            } label: {
                Label(PhotoDownloader.actionTitle, systemImage: "square.and.arrow.down")
            }
        }
    }

    private func updateMeasuredWidth(_ width: CGFloat) {
        let roundedWidth = width.rounded(.down)
        guard roundedWidth > 0, roundedWidth != measuredWidth else { return }
        measuredWidth = roundedWidth
    }
}

#if os(macOS)
private struct PreviewPhotoGrid: View {
    var photoData: [Data]
    @Binding var selectedIndex: Int
    @Binding var showingDetail: Bool

    private let columns = [GridItem(.adaptive(minimum: 180), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(Array(photoData.enumerated()), id: \.offset) { index, data in
                if let image = cachedNSImage(from: data, maxPixelSize: 600, kind: "preview-grid") {
                    Button {
                        selectedIndex = index
                        showingDetail = true
                    } label: {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 160)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
#endif

#if os(iOS)
private struct PreviewPhotoGridIOS: View {
    var photoData: [Data]
    @Binding var selectedIndex: Int
    @Binding var showingDetail: Bool

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(Array(photoData.enumerated()), id: \.offset) { index, data in
                if let image = cachedUIImage(from: data, maxPixelSize: 900, kind: "preview-grid") {
                    Button {
                        selectedIndex = index
                        showingDetail = true
                    } label: {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 120)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
#endif

/// Saves the original photo data: to the Photos library on iOS, to a user-chosen file on macOS.
private enum PhotoDownloader {
    enum Result {
        case saved
        case cancelled
        case failed(String)
    }

#if os(iOS)
    static let actionTitle = "写真に保存"
#else
    static let actionTitle = "画像をダウンロード"
#endif

    /// File extension / type detected from the image bytes (falls back to JPEG).
    static func fileType(for data: Data) -> UTType {
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let identifier = CGImageSourceGetType(source) as String?,
           let type = UTType(identifier) {
            return type
        }
        return .jpeg
    }

    @discardableResult
    static func download(_ data: Data, index: Int) async -> Result {
#if os(iOS)
        do {
            try await saveToPhotoLibrary(data)
            return .saved
        } catch {
            return .failed(error.localizedDescription)
        }
#else
        let type = fileType(for: data)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "じぶん年表_\(formatter.string(from: Date()))_\(index + 1).\(type.preferredFilenameExtension ?? "jpg")"
        guard panel.runModal() == .OK, let url = panel.url else { return .cancelled }
        do {
            try data.write(to: url, options: .atomic)
            return .saved
        } catch {
            return .failed(error.localizedDescription)
        }
#endif
    }

#if os(iOS)
    nonisolated private static func saveToPhotoLibrary(_ data: Data) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
        }
    }
#endif
}

private struct PhotoDownloadButton: View {
    var data: Data
    var index: Int

    @State private var resultMessage = ""
    @State private var showingResult = false

    var body: some View {
        Button {
            Task {
                switch await PhotoDownloader.download(data, index: index) {
                case .saved:
#if os(iOS)
                    resultMessage = "写真ライブラリに保存しました。"
#else
                    resultMessage = "画像を保存しました。"
#endif
                    showingResult = true
                case .cancelled:
                    break
                case .failed(let message):
                    resultMessage = "保存できませんでした: \(message)"
                    showingResult = true
                }
            }
        } label: {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .help(PhotoDownloader.actionTitle)
        .accessibilityLabel(PhotoDownloader.actionTitle)
        .alert(resultMessage, isPresented: $showingResult) {
            Button("OK", role: .cancel) { }
        }
    }
}

private struct PhotoDetailOverlayContent: View {
    var photoData: [Data]
    @Binding var selectedIndex: Int

    var body: some View {
        if photoData.isEmpty {
            Color.clear
        } else {
            photoContent
        }
    }

    @ViewBuilder
    private var photoContent: some View {
#if os(iOS)
        if let data = photoData[safe: selectedIndex],
           let image = cachedUIImage(from: data, maxPixelSize: 2400, kind: "preview-full") {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .contentShape(Rectangle())
                .onTapGesture { }
                .overlay(alignment: .topTrailing) {
                    PhotoDownloadButton(data: data, index: selectedIndex)
                        .padding(10)
                }
        }
#else
        if let data = photoData[safe: selectedIndex],
           let image = cachedNSImage(from: data, maxPixelSize: 2400, kind: "preview-full") {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .contentShape(Rectangle())
                .onTapGesture { }
                .overlay(alignment: .topTrailing) {
                    PhotoDownloadButton(data: data, index: selectedIndex)
                        .padding(10)
                }
        }
#endif
    }
}

private struct PreviewPhotoCarousel: View {
    var photoData: [Data]
    @Binding var selectedIndex: Int
    @Binding var showingDetail: Bool

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                if let data = photoData[safe: selectedIndex] {
                    previewImageView(for: data)
                        .onTapGesture {
                            showingDetail = true
                        }
                }

                HStack {
                    Button {
                        move(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Color.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .opacity(photoData.count > 1 ? 1 : 0)

                    Spacer()

                    Button {
                        move(1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Color.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .opacity(photoData.count > 1 ? 1 : 0)
                }
                .padding(.horizontal, 12)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 20)
                    .onEnded { value in
                        if value.translation.width < -30 {
                            move(1)
                        } else if value.translation.width > 30 {
                            move(-1)
                        }
                    }
            )

            if photoData.count > 1 {
                HStack(spacing: 6) {
                    ForEach(photoData.indices, id: \.self) { dotIndex in
                        Circle()
                            .fill(dotIndex == selectedIndex ? Color.white : Color.white.opacity(0.4))
                            .frame(width: 6, height: 6)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.25))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.white, lineWidth: 1.5)
                )
                .padding(.bottom, 2)
            }
        }
        .onAppear {
            if selectedIndex >= photoData.count {
                selectedIndex = 0
            }
        }
    }

    @ViewBuilder
    private func previewImageView(for data: Data) -> some View {
#if os(iOS)
        if let image = cachedUIImage(from: data, maxPixelSize: 1600, kind: "preview-carousel") {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
        }
#else
        if let image = cachedNSImage(from: data, maxPixelSize: 1600, kind: "preview-carousel") {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
        }
#endif
    }

    private func move(_ delta: Int) {
        guard !photoData.isEmpty else { return }
        let next = (selectedIndex + delta + photoData.count) % photoData.count
        selectedIndex = next
    }
}

private struct PhotoCropSheet: View {
    var data: Data
    var onCancel: () -> Void
    var onSave: (Data) -> Void

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var imageSize: CGSize = .zero
    @State private var baseImageSize: CGSize = .zero
    @State private var rotationDegrees: Int = 0

    private let frameSize = CGSize(width: 360, height: 245)

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ZStack {
                    cropImageView
                }
                .frame(width: frameSize.width, height: frameSize.height)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.white, lineWidth: 1)
                )
                .contentShape(Rectangle())
                .gesture(dragGesture.simultaneously(with: magnificationGesture))

                HStack(spacing: 16) {
                    Button("左回転") {
                        rotationDegrees = (rotationDegrees + 270) % 360
                        updateImageSizeForRotation(resetTransforms: true)
                    }
                    Button("右回転") {
                        rotationDegrees = (rotationDegrees + 90) % 360
                        updateImageSizeForRotation(resetTransforms: true)
                    }
                }

                Text("拡大縮小・位置調整")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .onAppear {
                baseImageSize = normalizedImageSize(from: data)
                updateImageSizeForRotation(resetTransforms: true)
            }
            .navigationTitle("トリミング")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { onCancel() }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button("リセット") {
                        scale = 1
                        lastScale = 1
                        offset = .zero
                        lastOffset = .zero
                        rotationDegrees = 0
                        updateImageSizeForRotation(resetTransforms: true)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let cropped = cropImageData(data, scale: scale, offset: offset, frameSize: frameSize, rotationDegrees: rotationDegrees) {
                            onSave(cropped)
                        } else {
                            onSave(data)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var cropImageView: some View {
#if os(iOS)
        if let image = makeRotatedUIImage(from: data, maxPixelSize: 2400, rotationDegrees: rotationDegrees) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: frameSize.width, height: frameSize.height)
                .scaleEffect(scale)
                .offset(offset)
        }
#else
        if let image = makeRotatedNSImage(from: data, maxPixelSize: 2400, rotationDegrees: rotationDegrees) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: frameSize.width, height: frameSize.height)
                .scaleEffect(scale)
                .offset(offset)
        }
#endif
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height)
                clampOffset()
            }
            .onEnded { _ in
                lastOffset = offset
            }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = max(1, min(lastScale * value, 5))
                clampOffset()
            }
            .onEnded { _ in
                lastScale = scale
            }
    }

    private func updateImageSizeForRotation(resetTransforms: Bool) {
        if rotationDegrees == 90 || rotationDegrees == 270 {
            imageSize = CGSize(width: baseImageSize.height, height: baseImageSize.width)
        } else {
            imageSize = baseImageSize
        }
        if resetTransforms {
            scale = 1
            lastScale = 1
            offset = .zero
            lastOffset = .zero
        }
        clampOffset()
    }

#if os(iOS)
    private func makeRotatedUIImage(from data: Data, maxPixelSize: Int, rotationDegrees: Int) -> UIImage? {
        guard let cgImage = normalizedCGImage(from: data, maxPixelSize: maxPixelSize) else {
            return nil
        }
        let rotated = rotateImageIfNeeded(cgImage, degrees: rotationDegrees) ?? cgImage
        return UIImage(cgImage: rotated)
    }
#else
    private func makeRotatedNSImage(from data: Data, maxPixelSize: Int, rotationDegrees: Int) -> NSImage? {
        guard let cgImage = normalizedCGImage(from: data, maxPixelSize: maxPixelSize) else {
            return nil
        }
        let rotated = rotateImageIfNeeded(cgImage, degrees: rotationDegrees) ?? cgImage
        let size = CGSize(width: rotated.width, height: rotated.height)
        return NSImage(cgImage: rotated, size: size)
    }
#endif

    private func clampOffset() {
        guard imageSize.width > 0, imageSize.height > 0 else { return }
        let baseScale = max(frameSize.width / imageSize.width, frameSize.height / imageSize.height)
        let totalScale = baseScale * scale
        let displayWidth = imageSize.width * totalScale
        let displayHeight = imageSize.height * totalScale
        let maxX = max(0, (displayWidth - frameSize.width) / 2)
        let maxY = max(0, (displayHeight - frameSize.height) / 2)
        offset.width = min(max(offset.width, -maxX), maxX)
        offset.height = min(max(offset.height, -maxY), maxY)
    }
}

private extension Array {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

private func imagePixelSize(from data: Data) -> CGSize {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
          let height = properties[kCGImagePropertyPixelHeight] as? CGFloat else {
        return .zero
    }
    return CGSize(width: width, height: height)
}

private func normalizedCGImage(from data: Data, maxPixelSize: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

private func normalizedImageSize(from data: Data) -> CGSize {
    guard let cgImage = normalizedCGImage(from: data, maxPixelSize: 4000) else { return .zero }
    return CGSize(width: cgImage.width, height: cgImage.height)
}

private func cropImageData(_ data: Data, scale: CGFloat, offset: CGSize, frameSize: CGSize, rotationDegrees: Int) -> Data? {
    guard let cgImage = normalizedCGImage(from: data, maxPixelSize: 5000) else {
        return nil
    }

    let resolvedImage = rotateImageIfNeeded(cgImage, degrees: rotationDegrees) ?? cgImage
    let imageSize = CGSize(width: resolvedImage.width, height: resolvedImage.height)
    let baseScale = max(frameSize.width / imageSize.width, frameSize.height / imageSize.height)
    let totalScale = baseScale * scale
    let cropSize = CGSize(width: frameSize.width / totalScale, height: frameSize.height / totalScale)
    var origin = CGPoint(
        x: (imageSize.width - cropSize.width) / 2 - offset.width / totalScale,
        y: (imageSize.height - cropSize.height) / 2 - offset.height / totalScale
    )
    origin.x = min(max(origin.x, 0), max(0, imageSize.width - cropSize.width))
    origin.y = min(max(origin.y, 0), max(0, imageSize.height - cropSize.height))

    let rect = CGRect(origin: origin, size: cropSize).integral
    guard let cropped = resolvedImage.cropping(to: rect) else { return nil }

    let output = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
        return nil
    }
    let options: [CFString: Any] = [
        kCGImageDestinationLossyCompressionQuality: ImageDecode.storageQuality
    ]
    CGImageDestinationAddImage(destination, cropped, options as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return output as Data
}

private func rotateImageIfNeeded(_ image: CGImage, degrees: Int) -> CGImage? {
    let normalized = ((degrees % 360) + 360) % 360
    guard normalized != 0 else { return image }
    let radians = CGFloat(normalized) * .pi / 180
    let width = CGFloat(image.width)
    let height = CGFloat(image.height)
    let rotatedSize = (normalized == 90 || normalized == 270)
        ? CGSize(width: height, height: width)
        : CGSize(width: width, height: height)
    let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: Int(rotatedSize.width),
        height: Int(rotatedSize.height),
        bitsPerComponent: image.bitsPerComponent,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: image.bitmapInfo.rawValue
    ) else {
        return nil
    }

    context.translateBy(x: rotatedSize.width / 2, y: rotatedSize.height / 2)
    context.rotate(by: radians)
    context.scaleBy(x: 1, y: -1)
    let drawRect = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
    context.draw(image, in: drawRect)
    return context.makeImage()
}

private struct HistoryDetailListView: View {
    var entry: HistoryEntryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(allDetails(), id: \.self) { detail in
                Text(detail)
                    .font(.body)
            }
        }
    }

    private func allDetails() -> [String] {
        let hiddenStandardKeys: Set<StandardFieldKey> = [
            .startDate,
            .endDate,
            .url,
            .comment,
            .photos,
            .active
        ]
        var items: [String] = []
        let category = entry.category
        if let category {
            for field in category.orderedFields() {
                if let key = field.standardKey, hiddenStandardKeys.contains(key) {
                    continue
                }
                if let value = displayValue(for: field, entry: entry), !value.isEmpty {
                    items.append("\(field.name)：\(value)")
                }
            }
        }
        return items
    }
}

private func dedupeCategoriesNow(categories: [CategoryModel], modelContext: ModelContext) -> Int {
    var removed = 0

    // 1) Deduplicate by identical IDs (CloudKit duplication with same id).
    let idGrouped = Dictionary(grouping: categories, by: { $0.id })
    for (id, items) in idGrouped where items.count > 1 {
        func score(_ category: CategoryModel) -> Int {
            (category.entries?.count ?? 0) + (category.fields?.count ?? 0)
        }
        guard let keep = items.max(by: { score($0) < score($1) }) else { continue }

        for item in items where item.id == id && item !== keep {
            mergeFieldsForDedup(into: keep, from: item)
            let reassign = item.entries ?? []
            reassign.forEach { entry in
                entry.category = keep
                entry.updateCategorySnapshot(category: keep)
            }
            modelContext.delete(item)
            removed += 1
        }
        sanitizeCategoryFieldsForDedup(keep)
    }

    // 2) Deduplicate by defaultKey for default categories.
    let defaultCategories = categories.filter { $0.defaultKey != nil }
    let defaultGrouped = Dictionary(grouping: defaultCategories) { category in
        category.defaultKey ?? ""
    }

    for (key, items) in defaultGrouped where items.count > 1 && !key.isEmpty {
        guard let keep = items.max(by: { (lhs, rhs) in
            let leftScore = (lhs.isDefault ? 1 : 0, lhs.entries?.count ?? 0, lhs.fields?.count ?? 0)
            let rightScore = (rhs.isDefault ? 1 : 0, rhs.entries?.count ?? 0, rhs.fields?.count ?? 0)
            return leftScore < rightScore
        }) else { continue }

        let keepOrder = items.map { $0.orderIndex }.min() ?? keep.orderIndex
        keep.orderIndex = keepOrder

        for item in items where item.id != keep.id {
            mergeFieldsForDedup(into: keep, from: item)
            let reassign = item.entries ?? []
            reassign.forEach { entry in
                entry.category = keep
                entry.updateCategorySnapshot(category: keep)
            }
            modelContext.delete(item)
            removed += 1
        }
        sanitizeCategoryFieldsForDedup(keep)
    }

    // 3) Deduplicate by name for custom categories.
    let customCategories = categories.filter { $0.defaultKey == nil }
    let grouped = Dictionary(grouping: customCategories) { category in
        category.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    for (nameKey, items) in grouped where items.count > 1 && !nameKey.isEmpty {
        guard let keep = items.max(by: { (lhs, rhs) in
            (lhs.entries?.count ?? 0) < (rhs.entries?.count ?? 0)
        }) else { continue }

        let keepOrder = items.map { $0.orderIndex }.min() ?? keep.orderIndex
        keep.orderIndex = keepOrder

        for item in items where item.id != keep.id {
            mergeFieldsForDedup(into: keep, from: item)
            let reassign = item.entries ?? []
            reassign.forEach { entry in
                entry.category = keep
                entry.updateCategorySnapshot(category: keep)
            }
            modelContext.delete(item)
            removed += 1
        }
        sanitizeCategoryFieldsForDedup(keep)
    }

    if removed > 0 {
        try? modelContext.save()
    }
    return removed
}

private func mergeFieldsForDedup(into target: CategoryModel, from source: CategoryModel) {
    guard let sourceFields = source.fields, !sourceFields.isEmpty else { return }
    var targetFields = target.fields ?? []

    for field in sourceFields {
        if field.isStandard {
            if let key = field.standardKeyRaw,
               targetFields.contains(where: { $0.standardKeyRaw == key }) {
                continue
            }
        } else if targetFields.contains(where: { $0.name == field.name }) {
            continue
        }
        let cloned = FieldDefinitionModel(
            name: field.name,
            type: field.type,
            customTypeName: field.customTypeName,
            standardKey: field.standardKey,
            isStandard: field.isStandard,
            isRequired: field.isRequired,
            orderIndex: targetFields.count
        )
        targetFields.append(cloned)
    }

    target.fields = targetFields
}

private func sanitizeCategoryFieldsForDedup(_ category: CategoryModel) {
    guard let fields = category.fields, !fields.isEmpty else { return }
    var seenIDs = Set<UUID>()
    var seenNames = Set<String>()
    var seenStandardKeys = Set<String>()
    var unique: [FieldDefinitionModel] = []
    for field in fields {
        if seenIDs.contains(field.id) { continue }
        if field.isStandard, let key = field.standardKeyRaw {
            if seenStandardKeys.contains(key) { continue }
            seenStandardKeys.insert(key)
        } else if seenNames.contains(field.name) {
            continue
        }
        seenIDs.insert(field.id)
        seenNames.insert(field.name)
        unique.append(field)
    }
    if unique.count != fields.count {
        category.fields = unique.sorted { $0.orderIndex < $1.orderIndex }
    }
}

private struct HistoryEntryCard: View {
    var title: String
    var dateText: String
    var details: [String]
    var photoData: [Data]
    var categoryName: String?
    var categoryColor: Color?
    var onEdit: () -> Void
    var cardWidth: CGFloat? = nil
    var showOnlyFirstPhoto: Bool = false
    var isCompactCard: Bool = false

    @State private var currentIndex = 0

    var body: some View {
        let imageHeight = cardWidth.map { $0 * 0.68 } ?? 260
        let detailsHeight: CGFloat = 22
        let visiblePhotos = showOnlyFirstPhoto ? Array(photoData.prefix(1)) : photoData
        let resolvedWidth = cardWidth

        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if showOnlyFirstPhoto, let first = visiblePhotos.first {
                    SinglePhotoView(data: first)
                        .frame(width: resolvedWidth, height: imageHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                } else {
                    HistoryPhotoCarousel(photoData: visiblePhotos, selection: $currentIndex)
                        .frame(width: resolvedWidth, height: imageHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                if let name = categoryName {
                    Text(name)
                        .font((isCompactCard ? Font.caption2 : Font.caption).weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, isCompactCard ? 8 : 10)
                        .padding(.vertical, isCompactCard ? 4 : 6)
                        .background((categoryColor ?? .gray).opacity(0.85))
                        .clipShape(Capsule())
                        .padding(isCompactCard ? 8 : 10)
                }

                if !showOnlyFirstPhoto, !photoData.isEmpty {
                    ThumbnailStrip(photoData: photoData, currentIndex: currentIndex, availableWidth: cardWidth)
                        .padding(.top, 44)
                        .padding(.leading, 10)
                }

                VStack {
                    HStack {
                        Spacer()
                        Button {
                            onEdit()
                        } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Color(red: 0.05, green: 0.43, blue: 0.99))
                                .clipShape(Circle())
                                .shadow(color: .black.opacity(0.15), radius: 3, x: 0, y: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(12)
                    }
                    Spacer()
                }

                VStack {
                    Spacer()
                    HStack {
                        Text(dateText)
                            .font((isCompactCard ? Font.caption : Font.subheadline).weight(.semibold))
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                        Spacer()
                    }
                    .padding(isCompactCard ? 8 : 12)
                }
            }
            .frame(height: imageHeight)

            if !details.isEmpty {
                Text(details.joined(separator: " "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Color.clear
                    .frame(height: detailsHeight)
            }
        }
        .frame(width: cardWidth, height: imageHeight + detailsHeight + 8, alignment: .topLeading)
        .contentShape(Rectangle())
        .clipped()
    }
}

private struct ThumbnailStrip: View {
    var photoData: [Data]
    var currentIndex: Int
    var availableWidth: CGFloat?

    var body: some View {
        let visibleWidth = availableWidth.map { min($0 * 0.6, 210) } ?? 210
        let indices = thumbnailIndices()

        HStack(spacing: -24) {
            ForEach(indices, id: \.self) { index in
                thumbnail(for: index)
                    .zIndex(index == currentIndex ? 3 : (index < currentIndex ? 2 : 1))
            }
        }
        .frame(width: visibleWidth, height: 44, alignment: .leading)
    }

    private func thumbnailIndices() -> [Int] {
        guard !photoData.isEmpty else { return [] }
        let left = max(currentIndex - 1, 0)
        let right = min(currentIndex + 1, photoData.count - 1)
        if left == right { return [left] }
        if left == currentIndex { return [left, right] }
        if right == currentIndex { return [left, right] }
        return [left, currentIndex, right]
    }

    @ViewBuilder
    private func thumbnail(for index: Int) -> some View {
#if os(iOS)
        if let image = cachedUIImage(from: photoData[index], maxPixelSize: ImageDecode.thumbMaxPixel, kind: "thumb") {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 72, height: 44)
                .clipped()
                .cornerRadius(9)
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(Color.white.opacity(0.95), lineWidth: 1.5)
                )
                .shadow(color: .black.opacity(0.18), radius: 5, x: 0, y: 3)
        }
#else
        if let image = cachedNSImage(from: photoData[index], maxPixelSize: ImageDecode.thumbMaxPixel, kind: "thumb") {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 72, height: 44)
                .clipped()
                .cornerRadius(9)
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(Color.white.opacity(0.95), lineWidth: 1.5)
                )
                .shadow(color: .black.opacity(0.18), radius: 5, x: 0, y: 3)
        }
#endif
    }
}

private struct HistoryTextCard: View {
    var title: String
    var dateText: String
    var details: [String]
    var onEdit: () -> Void
    var cardWidth: CGFloat? = nil

    var body: some View {
        let imageHeight = cardWidth.map { $0 * 0.68 } ?? 160
        let detailsHeight: CGFloat = 22
        let resolvedWidth = cardWidth

        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.secondary.opacity(0.15))
                    .frame(width: resolvedWidth, height: imageHeight)

                VStack {
                    HStack {
                        Spacer()
                        editButton
                            .padding(12)
                    }
                    Spacer()
                }

                Text(dateText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(12)
            }
            .frame(height: imageHeight)
            Color.clear
                .frame(height: detailsHeight)
        }
        .frame(width: cardWidth, height: imageHeight + detailsHeight + 8, alignment: .topLeading)
        .contentShape(Rectangle())
        .clipped()
    }

    private var editButton: some View {
        Button {
            onEdit()
        } label: {
            Image(systemName: "pencil")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color(red: 0.05, green: 0.43, blue: 0.99))
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.15), radius: 3, x: 0, y: 2)
        }
        .buttonStyle(.plain)
    }
}

private extension DateFormatter {
    static let short: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        return formatter
    }()
}

private extension NumberFormatter {
    static let decimal: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()
}

private struct EntryEditorView: View {
    var title: String
    var category: CategoryModel
    @Bindable var entry: HistoryEntryModel
    var onSave: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil
    @Query private var allEntries: [HistoryEntryModel]

    #if os(iOS)
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    #endif
    @State private var selectedPhotoData: [Data] = []
    @State private var showingRequiredAlert = false
    @State private var missingRequiredNames: [String] = []
    @State private var showingFileImporter = false
    @State private var editingPhotoIndex: Int?

    private let numberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("基本情報")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)

                    ForEach(category.orderedFields()) { field in
                        fieldView(field)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }

            if onSave != nil || onCancel != nil {
                Divider()
                HStack {
                    if let onCancel {
                        Button("キャンセル") {
                            onCancel()
                        }
                    }
                    Spacer()
                    if let onSave {
                        Button("保存") {
                            let missing = missingRequiredFields()
                            if missing.isEmpty {
                                onSave()
                            } else {
                                missingRequiredNames = missing.map { $0.name }
                                showingRequiredAlert = true
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .navigationTitle(title)
#if os(macOS)
        .frame(minWidth: 920, idealWidth: 1040, maxWidth: 1200, minHeight: 720)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
#endif
        .onAppear {
            entry.ensureValuesByNameBackfill(for: category)
        }
        .alert("必須項目が未入力です", isPresented: $showingRequiredAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(missingRequiredNames.joined(separator: "\n"))
        }
        .sheet(isPresented: Binding(get: { editingPhotoIndex != nil }, set: { if !$0 { editingPhotoIndex = nil } })) {
            if let index = editingPhotoIndex,
               let data = selectedPhotoData[safe: index] {
                PhotoCropSheet(
                    data: data,
                    onCancel: { editingPhotoIndex = nil },
                    onSave: { cropped in
                        replacePhoto(at: index, with: cropped)
                        editingPhotoIndex = nil
                    }
                )
            }
        }
        .onAppear {
            let saved = entry.photoDataList()
            if !saved.isEmpty {
                selectedPhotoData = saved
            }
        }
    }

    @ViewBuilder
    private func fieldView(_ field: FieldDefinitionModel) -> some View {
        switch field.standardKey {
        case .startDate:
            VStack(alignment: .leading, spacing: 8) {
                Toggle("年月日不明", isOn: $entry.dateUnknown)
                DatePicker(requiredLabel(for: field), selection: $entry.startDate, displayedComponents: .date)
                    .disabled(entry.dateUnknown)
            }
        case .endDate:
            VStack(alignment: .leading, spacing: 8) {
                Toggle("継続中", isOn: $entry.isOngoing)
                    .disabled(entry.dateUnknown)
                DatePicker(requiredLabel(for: field), selection: $entry.endDate, displayedComponents: .date)
                    .disabled(entry.dateUnknown || entry.isOngoing)
            }
        case .url:
            TextField(requiredLabel(for: field), text: $entry.url)
                .disableAutocapitalizeIfAvailable()
                .urlKeyboardIfAvailable()
        case .comment:
            VStack(alignment: .leading, spacing: 8) {
                Text(requiredLabel(for: field))
                    .font(.subheadline)
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
#if os(macOS)
                    MacTextEditor(text: $entry.comment, lineSpacing: 4, inset: CGSize(width: 6, height: 8))
#else
                    TextEditor(text: $entry.comment)
                        .lineSpacing(4)
                        .textEditorStyle(.plain)
                        .padding(.top, 8)
                        .padding(.bottom, 8)
                        .padding(.horizontal, 6)
#endif
                }
                .frame(minHeight: 100)
            }
        case .tags:
            TextField(requiredLabel(for: field), text: $entry.tags)
        case .photos:
#if os(iOS)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(requiredLabel(for: field))
                    Spacer()
                    PhotosPicker(
                        selection: $selectedPhotoItems,
                        maxSelectionCount: 10,
                        matching: .images
                    ) {
                        Text(selectedPhotoItems.isEmpty ? "写真を選択" : "\(selectedPhotoItems.count) 枚")
                    }
                }
                if !selectedPhotoData.isEmpty {
                    ScrollView(.horizontal, showsIndicators: true) {
                        HStack(spacing: 8) {
                            ForEach(Array(selectedPhotoData.enumerated()), id: \.offset) { index, data in
                                if let image = cachedUIImage(from: data, maxPixelSize: ImageDecode.editorThumbMaxPixel, kind: "editor") {
                                    ZStack(alignment: .topTrailing) {
                                        Image(uiImage: image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 108, height: 72)
                                            .clipped()
                                            .cornerRadius(8)
                                        HStack(spacing: 4) {
                                            Button {
                                                editingPhotoIndex = index
                                            } label: {
                                                Image(systemName: "crop")
                                            }
                                            Button {
                                                movePhoto(from: index, to: index - 1)
                                            } label: {
                                                Image(systemName: "chevron.left.circle.fill")
                                            }
                                            .disabled(index == 0)

                                            Button {
                                                movePhoto(from: index, to: index + 1)
                                            } label: {
                                                Image(systemName: "chevron.right.circle.fill")
                                            }
                                            .disabled(index == selectedPhotoData.count - 1)

                                            Button {
                                                removePhoto(at: index)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                            }
                                        }
                                        .foregroundStyle(.white)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.55)))
                                        .padding(4)
                                        .offset(x: 6, y: -6)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .onChange(of: selectedPhotoItems) { _, newItems in
                let identifiers = newItems.compactMap { $0.itemIdentifier }
                if identifiers.isEmpty {
                    entry.photos = "\(newItems.count)"
                } else {
                    entry.photos = identifiers.joined(separator: ",")
                }
                Task {
                    var loaded: [Data] = []
                    for item in newItems {
                        if let data = try? await item.loadTransferable(type: Data.self) {
                            loaded.append(data)
                        }
                    }
                    let compressed = loaded.compactMap { compressImageData($0) }
                    await MainActor.run {
                        appendPhotos(with: compressed, alreadyCompressed: true)
                    }
                }
            }
#else
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(requiredLabel(for: field))
                    Spacer()
                    Button("ファイルを選択") {
                        showingFileImporter = true
                    }
                }

                if !selectedPhotoData.isEmpty {
                    ScrollView(.horizontal, showsIndicators: true) {
                        HStack(spacing: 8) {
                            ForEach(Array(selectedPhotoData.enumerated()), id: \.offset) { index, data in
                                if let image = cachedNSImage(from: data, maxPixelSize: ImageDecode.editorThumbMaxPixel, kind: "editor") {
                                    ZStack(alignment: .topTrailing) {
                                        Image(nsImage: image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 108, height: 72)
                                            .clipped()
                                            .cornerRadius(8)
                                        HStack(spacing: 4) {
                                            Button {
                                                editingPhotoIndex = index
                                            } label: {
                                                Image(systemName: "crop")
                                            }
                                            Button {
                                                movePhoto(from: index, to: index - 1)
                                            } label: {
                                                Image(systemName: "chevron.left.circle.fill")
                                            }
                                            .disabled(index == 0)

                                            Button {
                                                movePhoto(from: index, to: index + 1)
                                            } label: {
                                                Image(systemName: "chevron.right.circle.fill")
                                            }
                                            .disabled(index == selectedPhotoData.count - 1)

                                            Button {
                                                removePhoto(at: index)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                            }
                                        }
                                        .foregroundStyle(.white)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.55)))
                                        .padding(4)
                                        .offset(x: 6, y: -6)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [6]))
                    .frame(height: 70)
                    .overlay(
                        Text("ここに写真をドロップ")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    )
                    .onDrop(of: [UTType.image, UTType.fileURL], isTargeted: nil) { providers in
                        Task {
                            let loaded = await loadDroppedImages(providers: providers)
                            await MainActor.run {
                            appendPhotos(with: loaded)
                            }
                        }
                        return true
                    }
            }
            .fileImporter(
                isPresented: $showingFileImporter,
                allowedContentTypes: [.image],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    let loaded = urls.compactMap { try? Data(contentsOf: $0) }
                    appendPhotos(with: loaded)
                case .failure:
                    break
                }
            }
#endif
        case .active:
            Toggle(requiredLabel(for: field), isOn: $entry.isActive)
        case nil:
            switch field.type {
            case .text:
                TextField(requiredLabel(for: field), text: bindingText(for: field, category: category))
            case .textArea:
                VStack(alignment: .leading, spacing: 8) {
                    Text(requiredLabel(for: field))
                        .font(.subheadline)
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
#if os(macOS)
                        MacTextEditor(text: bindingTextArea(for: field, category: category), lineSpacing: 4, inset: CGSize(width: 6, height: 8))
#else
                        TextEditor(text: bindingTextArea(for: field, category: category))
                            .lineSpacing(4)
                            .textEditorStyle(.plain)
                            .padding(.top, 8)
                            .padding(.bottom, 8)
                            .padding(.horizontal, 6)
#endif
                    }
                    .frame(minHeight: 100)
                }
            case .date:
                DatePicker(requiredLabel(for: field), selection: bindingDate(for: field, category: category), displayedComponents: .date)
            case .number:
                TextField(requiredLabel(for: field), value: bindingNumber(for: field, category: category), formatter: numberFormatter)
                    .numberKeyboardIfAvailable()
            case .url:
                TextField(requiredLabel(for: field), text: bindingURL(for: field, category: category))
                    .disableAutocapitalizeIfAvailable()
                    .urlKeyboardIfAvailable()
            case .toggle:
                Toggle(requiredLabel(for: field), isOn: bindingToggle(for: field, category: category))
        case .comboBox:
                VStack(alignment: .leading, spacing: 8) {
                    Text(requiredLabel(for: field))
                        .font(.subheadline)
                    ComboBoxInputView(
                        text: bindingText(for: field, category: category),
                        placeholder: requiredLabel(for: field),
                        suggestions: comboBoxOptions(for: field)
                    )
                    let options = comboBoxOptions(for: field)
                    if !options.isEmpty {
                        // Wraps onto multiple lines so every option is reachable (also with a mouse).
                        SearchTagFlowLayout(spacing: 6, lineSpacing: 6) {
                                ForEach(options, id: \.self) { option in
                                    Button {
                                        entry.setValue(.text(option), for: field, category: category)
                                    } label: {
                                        Text(option)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(Color.secondary.opacity(0.15))
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func requiredLabel(for field: FieldDefinitionModel) -> String {
        field.isRequired ? "\(field.name) *" : field.name
    }

    private func missingRequiredFields() -> [FieldDefinitionModel] {
        category.orderedFields().filter { field in
            guard field.isRequired else { return false }
            return !isFieldFilled(field)
        }
    }

    private func isFieldFilled(_ field: FieldDefinitionModel) -> Bool {
        switch field.standardKey {
        case .startDate, .endDate:
            return true
        case .url:
            return !entry.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .comment:
            return !entry.comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .tags:
            return !entry.tags.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .photos:
            return !entry.photos.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .active:
            return true
        case nil:
            switch field.type {
            case .text, .textArea, .url, .comboBox:
                return !(entry.value(for: field)?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            case .number, .date:
                return entry.value(for: field) != nil
            case .toggle:
                return true
            }
        }
    }

    private func bindingText(for field: FieldDefinitionModel, category: CategoryModel?) -> Binding<String> {
        Binding(
            get: { entry.value(for: field)?.stringValue ?? "" },
            set: { entry.setValue(.text($0), for: field, category: category) }
        )
    }

    private func comboBoxOptions(for field: FieldDefinitionModel) -> [String] {
        let values = allEntries.compactMap { item -> String? in
            guard item.category?.id == category.id else { return nil }
            let value = item.value(for: field)?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? nil : value
        }
        let unique = Array(Set(values)).sorted()
        return unique
    }

    private func bindingTextArea(for field: FieldDefinitionModel, category: CategoryModel?) -> Binding<String> {
        Binding(
            get: { entry.value(for: field)?.stringValue ?? "" },
            set: { entry.setValue(.textArea($0), for: field, category: category) }
        )
    }

    private func bindingURL(for field: FieldDefinitionModel, category: CategoryModel?) -> Binding<String> {
        Binding(
            get: { entry.value(for: field)?.stringValue ?? "" },
            set: { entry.setValue(.url($0), for: field, category: category) }
        )
    }

    private func bindingNumber(for field: FieldDefinitionModel, category: CategoryModel?) -> Binding<Double> {
        Binding(
            get: { entry.value(for: field)?.numberValue ?? 0 },
            set: { entry.setValue(.number($0), for: field, category: category) }
        )
    }

    private func bindingDate(for field: FieldDefinitionModel, category: CategoryModel?) -> Binding<Date> {
        Binding(
            get: { entry.value(for: field)?.dateValue ?? Date() },
            set: { entry.setValue(.date($0), for: field, category: category) }
        )
    }

    private func bindingToggle(for field: FieldDefinitionModel, category: CategoryModel?) -> Binding<Bool> {
        Binding(
            get: { entry.value(for: field)?.toggleValue ?? false },
            set: { entry.setValue(.toggle($0), for: field, category: category) }
        )
    }

    private func updatePhotos(with data: [Data]) {
        let compressed = data.compactMap { compressImageData($0) }
        selectedPhotoData = Array(compressed.prefix(10))
        entry.setPhotos(selectedPhotoData)
        entry.photos = "\(selectedPhotoData.count)"
    }

    private func appendPhotos(with data: [Data], alreadyCompressed: Bool = false) {
        let incoming = alreadyCompressed ? data : data.compactMap { compressImageData($0) }
        let merged = selectedPhotoData + incoming
        selectedPhotoData = Array(merged.prefix(10))
        entry.setPhotos(selectedPhotoData)
        entry.photos = "\(selectedPhotoData.count)"
    }

    private func removePhoto(at index: Int) {
        guard selectedPhotoData.indices.contains(index) else { return }
        var updated = selectedPhotoData
        updated.remove(at: index)
        updatePhotos(with: updated)
    }

    private func movePhoto(from index: Int, to newIndex: Int) {
        guard selectedPhotoData.indices.contains(index),
              selectedPhotoData.indices.contains(newIndex) else {
            return
        }
        var updated = selectedPhotoData
        let item = updated.remove(at: index)
        updated.insert(item, at: newIndex)
        updatePhotos(with: updated)
    }

    private func replacePhoto(at index: Int, with data: Data) {
        guard selectedPhotoData.indices.contains(index) else { return }
        var updated = selectedPhotoData
        updated[index] = data
        updatePhotos(with: updated)
    }

#if os(macOS)

    private func loadDroppedImages(providers: [NSItemProvider]) async -> [Data] {
        var loaded: [Data] = []
        for provider in providers {
            if provider.canLoadObject(ofClass: NSImage.self) {
                if let image = await loadNSImage(from: provider),
                   let data = image.pngData() ?? image.tiffRepresentation {
                    loaded.append(data)
                }
                continue
            }

            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                if let urlData = await loadData(from: provider, typeIdentifier: UTType.fileURL.identifier),
                   let url = URL(dataRepresentation: urlData, relativeTo: nil),
                   let data = try? Data(contentsOf: url) {
                    loaded.append(data)
                }
                continue
            }

            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                if let data = await loadData(from: provider, typeIdentifier: UTType.image.identifier) {
                    loaded.append(data)
                }
            }
        }
        return Array(loaded.prefix(10))
    }

    private func loadNSImage(from provider: NSItemProvider) async -> NSImage? {
        await withCheckedContinuation { continuation in
            provider.loadObject(ofClass: NSImage.self) { object, _ in
                continuation.resume(returning: object as? NSImage)
            }
        }
    }

    private func loadData(from provider: NSItemProvider, typeIdentifier: String) async -> Data? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }
#endif
}

private struct ComboBoxInputView: View {
    @Binding var text: String
    var placeholder: String
    var suggestions: [String]

    private var filteredSuggestions: [String] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return suggestions }
        return suggestions.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(placeholder, text: $text)
        }
    }
}

private struct ExportFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

#if os(iOS)
private struct ActivityShareView: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct DocumentPickerView: UIViewControllerRepresentable {
    var allowedTypes: [UTType]
    var onResult: (Result<URL, Error>) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onResult: onResult)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: allowedTypes, asCopy: true)
        controller.allowsMultipleSelection = false
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onResult: (Result<URL, Error>) -> Void

        init(onResult: @escaping (Result<URL, Error>) -> Void) {
            self.onResult = onResult
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first {
                onResult(.success(url))
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onResult(.failure(CancellationError()))
        }
    }
}
#endif

#if os(macOS)
private struct MacTextEditor: NSViewRepresentable {
    @Binding var text: String
    var lineSpacing: CGFloat
    var inset: CGSize

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false

        let textView = NSTextView()
        textView.isRichText = false
        textView.importsGraphics = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = inset
        textView.textContainer?.lineFragmentPadding = 0
        textView.delegate = context.coordinator
        textView.string = text
        applyParagraphStyle(to: textView)

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? NSTextView else { return }
        if textView.string != text {
            textView.string = text
        }
        if textView.textContainerInset != inset {
            textView.textContainerInset = inset
        }
        if textView.textContainer?.lineFragmentPadding != 0 {
            textView.textContainer?.lineFragmentPadding = 0
        }
        applyParagraphStyle(to: textView)
    }

    private func applyParagraphStyle(to textView: NSTextView) {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        textView.defaultParagraphStyle = style
        textView.typingAttributes[.paragraphStyle] = style
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        private let parent: MacTextEditor

        init(_ parent: MacTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }
    }
}
#endif

#if os(iOS)
private enum ImageDecode {
    static let cardMaxPixel: Int = 1400
    static let thumbMaxPixel: Int = 320
    static let editorThumbMaxPixel: Int = 360
    static let storageMaxPixel: Int = 1200
    static let storageQuality: CGFloat = 0.65
}

private func makeUIImage(from data: Data, maxPixelSize: Int) -> UIImage? {
    guard let cgImage = makeCGImage(from: data, maxPixelSize: maxPixelSize) else { return nil }
    return UIImage(cgImage: cgImage)
}
#else
private enum ImageDecode {
    static let cardMaxPixel: Int = 1600
    static let thumbMaxPixel: Int = 360
    static let editorThumbMaxPixel: Int = 420
    static let storageMaxPixel: Int = 1200
    static let storageQuality: CGFloat = 0.65
}

private func makeNSImage(from data: Data, maxPixelSize: Int) -> NSImage? {
    guard let cgImage = makeCGImage(from: data, maxPixelSize: maxPixelSize) else { return nil }
    return NSImage(cgImage: cgImage, size: .zero)
}
#endif

private func makeCGImage(from data: Data, maxPixelSize: Int) -> CGImage? {
    let options: [CFString: Any] = [
        kCGImageSourceShouldCache: false,
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        kCGImageSourceShouldCacheImmediately: false
    ]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

private func imageCacheKey(for data: Data, maxPixelSize: Int, kind: String) -> NSString {
    var prefix: UInt64 = 0
    var suffix: UInt64 = 0
    if data.count >= 8 {
        data.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                prefix = readUInt64(from: base)
                suffix = readUInt64(from: base.advanced(by: max(0, data.count - 8)))
            }
        }
    }
    let key = "\(kind)-\(maxPixelSize)-\(data.count)-\(prefix)-\(suffix)"
    return key as NSString
}

private func readUInt64(from pointer: UnsafeRawPointer) -> UInt64 {
    var value: UInt64 = 0
    memcpy(&value, pointer, MemoryLayout<UInt64>.size)
    return value
}

#if os(iOS)
private final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 80
        cache.totalCostLimit = 64 * 1024 * 1024
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.cache.removeAllObjects()
        }
    }

    func image(for key: NSString) -> UIImage? {
        cache.object(forKey: key)
    }

    func set(_ image: UIImage, for key: NSString, cost: Int) {
        cache.setObject(image, forKey: key, cost: cost)
    }
}

private func cachedUIImage(from data: Data, maxPixelSize: Int, kind: String) -> UIImage? {
    let key = imageCacheKey(for: data, maxPixelSize: maxPixelSize, kind: kind)
    if let cached = ImageCache.shared.image(for: key) {
        return cached
    }
    guard let cgImage = makeCGImage(from: data, maxPixelSize: maxPixelSize) else { return nil }
    let image = UIImage(cgImage: cgImage)
    let cost = cgImage.bytesPerRow * cgImage.height
    ImageCache.shared.set(image, for: key, cost: cost)
    return image
}
#else
private final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 300
        cache.totalCostLimit = 512 * 1024 * 1024
    }

    func image(for key: NSString) -> NSImage? {
        cache.object(forKey: key)
    }

    func set(_ image: NSImage, for key: NSString, cost: Int) {
        cache.setObject(image, forKey: key, cost: cost)
    }
}

private func cachedNSImage(from data: Data, maxPixelSize: Int, kind: String) -> NSImage? {
    let key = imageCacheKey(for: data, maxPixelSize: maxPixelSize, kind: kind)
    if let cached = ImageCache.shared.image(for: key) {
        return cached
    }
    guard let cgImage = makeCGImage(from: data, maxPixelSize: maxPixelSize) else { return nil }
    let image = NSImage(cgImage: cgImage, size: .zero)
    let cost = cgImage.bytesPerRow * cgImage.height
    ImageCache.shared.set(image, for: key, cost: cost)
    return image
}
#endif

private func compressImageData(_ data: Data) -> Data? {
    guard let cgImage = makeCGImage(from: data, maxPixelSize: ImageDecode.storageMaxPixel) else {
        return nil
    }
    let output = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
        return nil
    }
    let options: [CFString: Any] = [
        kCGImageDestinationLossyCompressionQuality: ImageDecode.storageQuality
    ]
    CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return output as Data
}

#if os(macOS)
private extension NSImage {
    func pngData() -> Data? {
        guard let tiff = tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return rep.representation(using: .png, properties: [:])
    }
}
#endif

private extension View {
    @ViewBuilder
    func numberKeyboardIfAvailable() -> some View {
#if os(iOS)
        self.keyboardType(.decimalPad)
#else
        self
#endif
    }

    @ViewBuilder
    func urlKeyboardIfAvailable() -> some View {
#if os(iOS)
        self.keyboardType(.URL)
#else
        self
#endif
    }

    @ViewBuilder
    func disableAutocapitalizeIfAvailable() -> some View {
#if os(iOS)
        self.textInputAutocapitalization(.never)
#else
        self
#endif
    }
}
