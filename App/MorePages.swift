import SwiftUI
import UniformTypeIdentifiers
import IMECore

/// 更多：常用詞管理、備份與還原、關於。
struct MorePage: View {
    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    PhrasesPage()
                } label: {
                    Label("常用詞", systemImage: "text.quote")
                }
                NavigationLink {
                    CustomCodesPage()
                } label: {
                    Label("自訂字根", systemImage: "character.book.closed")
                }
                NavigationLink {
                    BackupPage()
                } label: {
                    Label("備份與還原", systemImage: "externaldrive.badge.icloud")
                }
                NavigationLink {
                    AboutPage()
                } label: {
                    Label("關於與授權", systemImage: "info.circle")
                }
            }
            .navigationTitle("更多")
        }
    }
}

/// 常用詞管理（FR-A06）：檢視、刪除、清空學來的詞、手動新增。
struct PhrasesPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var newPhrase = ""
    @State private var showInvalid = false
    @State private var confirmClear = false

    var body: some View {
        List {
            Section {
                Toggle("記錄常用詞", isOn: $model.settings.phraseLearning)
            } footer: {
                Text("常用詞只用來建議你打完一個字後常接的詞，不會改變碼表的候選字順序，也不會離開這台裝置。")
            }

            Section {
                HStack {
                    TextField("例如：嘸蝦米", text: $newPhrase)
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button("新增", action: add)
                        .disabled(newPhrase.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("手動新增")
            } footer: {
                Text("至少兩個中文字。手動新增的詞會優先建議，也不會被自動淘汰。")
            }

            Section("已記錄（\(model.phrases.count)）") {
                if model.phrases.isEmpty {
                    Text("還沒有常用詞。多打一些字之後，常接的詞會出現在這裡。")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.phrases, id: \.text) { record in
                    HStack {
                        Text(record.text)
                        Spacer()
                        if record.source == .manual {
                            Text("手動").font(.caption).foregroundStyle(.tint)
                        } else {
                            Text("\(record.count) 次").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button("刪除", role: .destructive) { model.removePhrase(record.text) }
                    }
                }
            }

            if !model.hiddenPhrases.isEmpty {
                Section {
                    ForEach(model.hiddenPhrases, id: \.self) { phrase in
                        Text(phrase)
                            .foregroundStyle(.secondary)
                            .swipeActions {
                                Button("恢復") { model.unhidePhrase(phrase) }.tint(.blue)
                            }
                    }
                } header: {
                    Text("已隱藏（\(model.hiddenPhrases.count)）")
                } footer: {
                    Text("在鍵盤候選列長按建議詞刪除的詞會列在這裡，不會再被建議。往左滑可恢復。")
                }
            }

            if model.phrases.contains(where: { $0.source == .learned }) {
                Section {
                    Button("清除學來的詞", role: .destructive) { confirmClear = true }
                } footer: {
                    Text("手動新增的詞會保留。")
                }
            }
        }
        .navigationTitle("常用詞")
        .onChange(of: model.settings) { _, _ in model.saveSettings() }
        .alert("這不是有效的詞", isPresented: $showInvalid) {
            Button("好") {}
        } message: {
            Text("請輸入至少兩個中文字。")
        }
        .confirmationDialog("清除所有學來的詞？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清除", role: .destructive) { model.clearLearnedPhrases() }
            Button("取消", role: .cancel) {}
        }
    }

    private func add() {
        let text = newPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if model.addPhrase(text) {
            newPhrase = ""
        } else {
            showInvalid = true
        }
    }
}

/// 自訂字根（FR-K18）：補充碼表沒有的字，或自訂常用詞的縮寫碼。
struct CustomCodesPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var newCode = ""
    @State private var newText = ""
    @State private var search = ""
    @State private var editing: CustomCodeEntry?
    @State private var message: String?
    @State private var showImporter = false
    @State private var shareURL: URL?

    private var filtered: [CustomCodeEntry] {
        let keyword = search.trimmingCharacters(in: .whitespaces).lowercased()
        let entries = model.customCodes.entries.reversed()  // 最新的在上面
        guard !keyword.isEmpty else { return Array(entries) }
        return entries.filter { $0.code.contains(keyword) || $0.text.localizedCaseInsensitiveContains(keyword) }
    }

    var body: some View {
        List {
            if !model.customCodesWritable {
                Section {
                    Text("自訂字根檔比這版 App 新，只能檢視、不能修改。請更新 App。").foregroundStyle(.orange)
                }
            }

            Section {
                TextField("字根，例如 xyz", text: $newCode)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                TextField("要出的字或詞，例如 堃", text: $newText)
                    .submitLabel(.done)
                    .onSubmit(add)
                Button("新增", action: add)
                    .disabled(newCode.trimmingCharacters(in: .whitespaces).isEmpty
                        || newText.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: {
                Text("新增")
            } footer: {
                let existing = model.tableCandidates(for: newCode)
                if existing.isEmpty {
                    Text("字根可用英文字母和 , .，最多 \(CustomCodeTable.maxCodeLength) 碼；字詞最多 \(CustomCodeTable.maxTextLength) 字。")
                } else {
                    Text("碼表裡這個字根已經有：\(existing.prefix(8).joined(separator: " "))\(existing.count > 8 ? " …" : "")。自訂的字會排在它們\(model.settings.customCodesFirst ? "前面" : "後面")。")
                }
            }

            Section {
                Toggle("自訂的字排在碼表前面", isOn: $model.settings.customCodesFirst)
            } footer: {
                Text("開啟時按空白直接送出自訂的字；關閉時接在碼表的候選字後面。")
            }

            Section("已自訂（\(model.customCodes.entries.count)）") {
                if model.customCodes.isEmpty {
                    Text("還沒有自訂字根。也可以從右上角匯入文字檔（每行「字根<Tab>字詞」）。")
                        .foregroundStyle(.secondary)
                }
                ForEach(filtered) { entry in
                    Button {
                        editing = entry
                    } label: {
                        HStack {
                            Text(entry.code).font(.body.monospaced()).foregroundStyle(.secondary)
                            Spacer()
                            Text(entry.text).foregroundStyle(.primary).lineLimit(1)
                        }
                    }
                    .swipeActions {
                        Button("刪除", role: .destructive) { model.removeCustomCode(entry) }
                    }
                }
            }
        }
        .navigationTitle("自訂字根")
        .searchable(text: $search, prompt: "搜尋字根或字詞")
        .onChange(of: model.settings) { _, _ in model.saveSettings() }
        .toolbar {
            Menu {
                Button("匯入文字檔…") { showImporter = true }
                Button("匯出文字檔…") {
                    do {
                        shareURL = try model.exportCustomCodesFile()
                    } catch {
                        message = "匯出失敗：\(error.localizedDescription)"
                    }
                }
                .disabled(model.customCodes.isEmpty)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.plainText, .text]) { result in
            switch result {
            case .success(let url): message = model.importCustomCodes(from: url)
            case .failure(let error): message = "選取失敗：\(error.localizedDescription)"
            }
        }
        .sheet(item: $editing) { entry in
            CustomCodeEditor(entry: entry)
        }
        .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
            if let shareURL { ShareSheet(url: shareURL) }
        }
        .alert("自訂字根", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") {}
        } message: {
            Text(message ?? "")
        }
    }

    private func add() {
        if let error = model.addCustomCode(code: newCode, text: newText) {
            message = error
        } else {
            newCode = ""
            newText = ""
        }
    }
}

/// 修改一筆自訂字根。
private struct CustomCodeEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let entry: CustomCodeEntry
    @State private var code = ""
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("字根") {
                    TextField("字根", text: $code)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                }
                Section("字詞") {
                    TextField("字詞", text: $text)
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
                Section {
                    Button("刪除這筆", role: .destructive) {
                        model.removeCustomCode(entry)
                        dismiss()
                    }
                }
            }
            .navigationTitle("修改自訂字根")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        if let message = model.updateCustomCode(entry, code: code, text: text) {
                            error = message
                        } else {
                            dismiss()
                        }
                    }
                }
            }
            .onAppear {
                code = entry.code
                text = entry.text
            }
        }
    }
}

/// 備份與還原（FR-A12、D04、D05）。
struct BackupPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var backup: BackupService

    @State private var showFolderPicker = false
    @State private var showRestorePicker = false
    @State private var shareURL: URL?
    @State private var pendingRestore: RestoreResult?
    @State private var resultMessage: String?

    var body: some View {
        Form {
            Section {
                Toggle("開啟 App 時自動備份", isOn: $model.settings.backup.enabled)
                LabeledContent("備份資料夾", value: backup.folderName ?? "尚未選擇")
                Button("選擇資料夾…") { showFolderPicker = true }
                if backup.folderName != nil {
                    Button("立即備份") { backup.backupNow(model: model) }
                    Button("不再使用這個資料夾", role: .destructive) { backup.clearFolder() }
                }
                Stepper("保留最近 \(model.settings.backup.keep) 份", value: $model.settings.backup.keep, in: 1...30)
            } header: {
                Text("自動備份")
            } footer: {
                Text("備份存在你在「檔案」App 選的資料夾（例如 iCloud Drive），重裝後可以一鍵還原。備份內容是設定、常用詞與自訂字根，**不含碼表**，也不含剪貼簿。")
            }

            if !backup.backups.isEmpty {
                Section("資料夾內的備份") {
                    ForEach(backup.backups, id: \.self) { name in
                        Button {
                            if let result = backup.readBackup(named: name) {
                                pendingRestore = result
                            } else {
                                resultMessage = "無法讀取這份備份。"
                            }
                        } label: {
                            Text(name).font(.footnote)
                        }
                    }
                }
            }

            Section {
                Button("匯出備份檔…") {
                    do {
                        shareURL = try backup.exportFile(from: model)
                    } catch {
                        resultMessage = "匯出失敗：\(error.localizedDescription)"
                    }
                }
                Button("從檔案還原…") { showRestorePicker = true }
            } header: {
                Text("手動")
            } footer: {
                Text("還原會用備份取代目前的設定、常用詞與自訂字根（舊備份沒有自訂字根時保留目前的）。")
            }
        }
        .navigationTitle("備份與還原")
        .onChange(of: model.settings) { _, _ in model.saveSettings() }
        .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { backup.chooseFolder(url) }
        }
        .fileImporter(isPresented: $showRestorePicker, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                do {
                    pendingRestore = try backup.readBackup(from: url)
                } catch BackupError.notABackup {
                    resultMessage = "這不是 MyIME 的備份檔。"
                } catch BackupError.newerVersion {
                    resultMessage = "這份備份來自更新版本的 MyIME，請先更新 App。"
                } catch {
                    resultMessage = "無法讀取：\(error.localizedDescription)"
                }
            case .failure(let error):
                resultMessage = "選取失敗：\(error.localizedDescription)"
            }
        }
        .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
            if let shareURL { ShareSheet(url: shareURL) }
        }
        .confirmationDialog(
            "還原會取代目前的設定、常用詞與自訂字根", isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            titleVisibility: .visible
        ) {
            Button("還原", role: .destructive) {
                if let result = pendingRestore { resultMessage = backup.apply(result, to: model) }
                pendingRestore = nil
            }
            Button("取消", role: .cancel) { pendingRestore = nil }
        }
        .alert("備份與還原", isPresented: Binding(get: { resultMessage != nil }, set: { if !$0 { resultMessage = nil } })) {
            Button("好") {}
        } message: {
            Text(resultMessage ?? "")
        }
        .onChange(of: backup.message) { _, message in
            if let message { resultMessage = message; backup.message = nil }
        }
    }
}

/// 關於與授權（FR-A08）。
struct AboutPage: View {
    var body: some View {
        List {
            Section("MyIME") {
                Text("個人用的 iOS / iPadOS 形碼輸入法，相容 .cin 碼表。")
                Text("版權所有 © 2026 watan_yukan。保留一切權利（All Rights Reserved）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Text("本 App 與其原始碼**不包含任何商業輸入法碼表**。碼表需由你自行合法取得，並由你在「碼表」頁匯入；匯入的碼表只存在這台裝置上，不會上傳，也不會放進備份。")
            } header: {
                Text("關於碼表")
            }

            Section {
                Text("MyIME 不連網，不收集你輸入的內容。日誌只記錄事件與數量，絕不記錄你打的字或剪貼簿內容。")
            } header: {
                Text("隱私")
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("內建詞庫（聯想詞）").font(.headline)
                    Text("取自小麥注音輸入法（McBopomofo）的詞頻資料 phrase.occ，僅保留 2～4 字的詞。")
                    Text(Self.mcBopomofoLicense)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("第三方授權")
            }
        }
        .navigationTitle("關於與授權")
    }

    /// McBopomofo 的 MIT 授權全文（須隨資料一併附上）；與 Shared/Lexicon/LICENSE-McBopomofo.txt 相同。
    private static let mcBopomofoLicense = """
        MIT License

        Copyright (c) 2011-2026 Mengjuei Hsieh et al.

        Permission is hereby granted, free of charge, to any person obtaining a copy \
        of this software and associated documentation files (the "Software"), to deal \
        in the Software without restriction, including without limitation the rights \
        to use, copy, modify, merge, publish, distribute, sublicense, and/or sell \
        copies of the Software, and to permit persons to whom the Software is \
        furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all \
        copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR \
        IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, \
        FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
        AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER \
        LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, \
        OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE \
        SOFTWARE.
        """
}
