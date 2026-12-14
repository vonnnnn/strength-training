//
//  SettingsView.swift
//  strength-training
//
//  Created by Daniel Kuhlwein on 2026-02-21.
//

import SwiftUI
import SwiftData
import UIKit
internal import UniformTypeIdentifiers
import CloudKit

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    var healthKitService: HealthKitWorkoutService
    var cloudKitSyncService: CloudKitSyncService

    @State private var isImporting = false
    @State private var pendingRestoreData: Data?
    @State private var showRestoreConfirmation = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showSuccess = false
    @State private var successMessage = ""

    @AppStorage("progressionAggressiveness")
    private var aggressiveness: String = ProgressionAggressiveness.moderate.rawValue

    /// Weight display unit: kilograms (default) or pounds. Storage stays
    /// in pounds; only display and input convert.
    @AppStorage("weightUnit")
    private var weightUnit: String = WeightUnit.kg.rawValue

    /// Rest length between sets, in seconds. Read by WorkoutViewModel
    /// (same UserDefaults key); defaults to 90.
    @AppStorage("restDurationSeconds")
    private var restDurationSeconds: Int = 90

    /// Repeat the rest-end buzz 10 times like the Watch timer
    /// (default on). Read by RestNotificationService (same key).
    @AppStorage("restRepeatBuzz")
    private var restRepeatBuzz: Bool = true

    /// Whether the user picked the custom rest length. Stored
    /// separately from the seconds: deriving the segment from the
    /// seconds alone made "自定义" unselectable, because tapping it
    /// changed no seconds, the getter kept returning the preset and
    /// the selection snapped back before the stepper could appear.
    @AppStorage("restDurationIsCustom")
    private var restDurationIsCustom: Bool = false

    /// Segmented-control selection for the rest length. Custom mode
    /// (flag set, or a legacy non-preset value) shows "custom".
    private var restSelectionBinding: Binding<String> {
        Binding(
            get: {
                if restDurationIsCustom || ![60, 90, 120].contains(restDurationSeconds) {
                    return "custom"
                }
                return "\(restDurationSeconds)"
            },
            set: { newValue in
                if newValue == "custom" {
                    // Keep the current seconds as the starting point
                    // for the slider/stepper below.
                    restDurationIsCustom = true
                } else if let value = Int(newValue) {
                    restDurationIsCustom = false
                    restDurationSeconds = value
                }
            }
        )
    }

    /// Slider binding for the custom rest length (30–300s, 5s steps);
    /// dragging beats tapping the stepper dozens of times.
    private var customRestSliderBinding: Binding<Double> {
        Binding(
            get: { Double(restDurationSeconds) },
            set: { restDurationSeconds = Int($0.rounded()) }
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if healthKitService.isAvailable {
                        switch healthKitService.authorizationStatus {
                        case .none:
                            Button {
                                Task {
                                    await healthKitService.requestAuthorization()
                                }
                            } label: {
                                Label("连接 Apple 健康", systemImage: "heart.fill")
                            }
                        case true?:
                            Label("Apple 健康已连接", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(Color.uplift.ahGreen)
                        case false?:
                            VStack(alignment: .leading, spacing: 4) {
                                Label("Apple 健康未授权", systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(Color.uplift.customBadge)
                                Text("请前往“设置 > 隐私与安全性 > 健康”授予权限。重签安装的版本需在重签工具中勾选 HealthKit 权限，否则无法授权，心率和热量也不会显示。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Label("Apple 健康不可用", systemImage: "heart.slash")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    sectionHeader("健康")
                } footer: {
                    sectionFooter("连接后，训练会保存到 Apple 健康，用于活动圆环和健身记录。未连接时训练时间仍按本地计时显示，心率和热量不显示。重签安装时需在重签工具中勾选 HealthKit 权限。")
                }
                .listRowBackground(Color.uplift.surface1)

                Section {
                    UpliftSegmentedControl(
                        segments: WeightUnit.allCases.map { unit in
                            UpliftSegment(id: unit.rawValue, label: unit.displayName)
                        },
                        selection: $weightUnit
                    )
                    .listRowInsets(EdgeInsets())
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                } header: {
                    sectionHeader("重量单位")
                } footer: {
                    sectionFooter("公斤模式步进 2.5 公斤，磅模式步进 5 磅。切换后所有重量显示和输入都会跟着变，已有数据不受影响。")
                }
                .listRowBackground(Color.uplift.surface1)

                Section {
                    UpliftSegmentedControl(
                        segments: [
                            UpliftSegment(id: "60", label: "60 秒"),
                            UpliftSegment(id: "90", label: "90 秒"),
                            UpliftSegment(id: "120", label: "120 秒"),
                            UpliftSegment(id: "custom", label: "自定义"),
                        ],
                        selection: restSelectionBinding
                    )
                    .listRowInsets(EdgeInsets())
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                    if restSelectionBinding.wrappedValue == "custom" {
                        VStack(alignment: .leading, spacing: 8) {
                            Stepper("自定义：\(restDurationSeconds) 秒", value: $restDurationSeconds, in: 30...300, step: 5)
                            Slider(value: customRestSliderBinding, in: 30...300, step: 5)
                        }
                    }
                    Toggle("休息结束连续震动", isOn: $restRepeatBuzz)
                } header: {
                    sectionHeader("组间休息")
                } footer: {
                    sectionFooter("每组记完后自动开始休息倒计时，剩余时间会显示在灵动岛和锁屏上；倒计时结束时手表连续震动提醒开始下一组，记下一组或跳过休息即停，也可以随时跳过。")
                }
                .listRowBackground(Color.uplift.surface1)

                Section {
                    UpliftSegmentedControl(
                        segments: ProgressionAggressiveness.allCases.map { mode in
                            UpliftSegment(id: mode.rawValue, label: mode.displayName)
                        },
                        selection: $aggressiveness
                    )
                    .listRowInsets(EdgeInsets())
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                } header: {
                    sectionHeader("渐进超负荷")
                } footer: {
                    sectionFooter("适中：连续 2 次达标后建议加重量；保守：需要连续 3 次。")
                }
                .listRowBackground(Color.uplift.surface1)

                iCloudSyncSection

                Section {
                    Button(action: exportBackup) {
                        Label("导出备份", systemImage: "square.and.arrow.up")
                            .foregroundStyle(Color.uplift.accent)
                    }

                    Button {
                        isImporting = true
                    } label: {
                        Label("从备份恢复", systemImage: "square.and.arrow.down")
                            .foregroundStyle(Color.uplift.customBadge)
                    }
                } header: {
                    sectionHeader("数据管理")
                } footer: {
                    sectionFooter("将全部数据导出为 JSON 文件备份，或用于转移到另一台设备。恢复备份会替换当前所有数据。")
                }
                .listRowBackground(Color.uplift.surface1)
            }
            .scrollContentBackground(.hidden)
            .background(Color.uplift.bgElev)
            .navigationTitle("设置")
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                handleImportResult(result)
            }
            .confirmationDialog(
                "从备份恢复？",
                isPresented: $showRestoreConfirmation,
                titleVisibility: .visible
            ) {
                Button("替换全部数据", role: .destructive) {
                    if let data = pendingRestoreData {
                        performRestore(data: data)
                    }
                }
                Button("取消", role: .cancel) {
                    pendingRestoreData = nil
                }
            } message: {
                Text("这将永久替换当前所有训练数据，无法撤销。")
            }
            .alert("出错了", isPresented: $showError) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
            .alert("成功", isPresented: $showSuccess) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(successMessage)
            }
        }
    }

    // MARK: - iCloud Sync Section

    @ViewBuilder
    private var iCloudSyncSection: some View {
        Section {
            switch cloudKitSyncService.accountStatus {
            case .available:
                if cloudKitSyncService.isSyncing {
                    HStack {
                        Label("同步中", systemImage: "arrow.triangle.2.circlepath.icloud")
                        Spacer()
                        ProgressView()
                    }
                } else if let error = cloudKitSyncService.syncError {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("同步出错", systemImage: "exclamationmark.icloud")
                            .foregroundStyle(Color.uplift.customBadge)
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack {
                        Label("iCloud 同步已开启", systemImage: "checkmark.icloud.fill")
                            .foregroundStyle(Color.uplift.ahGreen)
                        Spacer()
                        if let lastSync = cloudKitSyncService.lastSyncDate {
                            Text(lastSync, style: .relative)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

            case .noAccount:
                VStack(alignment: .leading, spacing: 4) {
                    Label("未登录 iCloud", systemImage: "icloud.slash")
                        .foregroundStyle(Color.uplift.customBadge)
                    Text("请在“设置”中登录 iCloud，以在设备间同步训练数据。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

            case .restricted:
                Label("iCloud 受限", systemImage: "exclamationmark.icloud")
                    .foregroundStyle(.secondary)

            case .temporarilyUnavailable:
                Label("iCloud 暂时不可用", systemImage: "exclamationmark.icloud")
                    .foregroundStyle(.secondary)

            case .couldNotDetermine:
                Label("正在检查 iCloud 状态…", systemImage: "icloud")
                    .foregroundStyle(.secondary)

            @unknown default:
                Label("iCloud 不可用", systemImage: "icloud.slash")
                    .foregroundStyle(.secondary)
            }
        } header: {
            sectionHeader("iCloud 同步")
        } footer: {
            sectionFooter("训练数据会自动同步到 iCloud，在所有设备上可用；即使卸载 App，数据也会保留。")
        }
        .listRowBackground(Color.uplift.surface1)
    }

    // MARK: - Section text styling

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .textCase(.uppercase)
            .font(.uplift.text(11, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(Color.uplift.fgMuted)
    }

    private func sectionFooter(_ text: String) -> some View {
        Text(text)
            .font(.uplift.text(12, weight: .medium))
            .foregroundStyle(Color.uplift.fgDim)
    }

    // MARK: - Actions

    private func exportBackup() {
        do {
            let data = try BackupService.export(context: modelContext)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            let filename = "strength-training-backup-\(formatter.string(from: .now)).json"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try data.write(to: url)

            // Present UIActivityViewController directly from root — embedding it in a
            // SwiftUI .sheet causes a nested modal that renders blank.
            guard let rootVC = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first?.windows.first?.rootViewController else { return }

            let activityVC = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            rootVC.present(activityVC, animated: true)
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.startAccessingSecurityScopedResource() else {
                errorMessage = "无法访问所选文件。"
                showError = true
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            do {
                pendingRestoreData = try Data(contentsOf: url)
                showRestoreConfirmation = true
            } catch {
                errorMessage = error.localizedDescription
                showError = true
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func performRestore(data: Data) {
        do {
            try BackupService.restore(from: data, context: modelContext)
            successMessage = "备份恢复成功。"
            showSuccess = true
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}
