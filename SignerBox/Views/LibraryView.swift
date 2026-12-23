import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var store: AppStoreManager
    let onSignedSuccess: () -> Void

    @State private var showingImporter = false
    @State private var isImporting = false
    @State private var ipaToSign: IPAItem?

    private var ipaTypes: [UTType] {
        var types: [UTType] = [.zip, .data]
        if let ipa = UTType(filenameExtension: "ipa") {
            types.insert(ipa, at: 0)
        }
        return types
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.importedIPAs.isEmpty {
                    emptyStateView
                } else {
                    List {
                        if store.certificates.isEmpty {
                            Section {
                                Label {
                                    Text("ยังไม่ได้เพิ่มใบรับรอง — ไปที่แท็บ \"ใบรับรอง\" เพื่อนำเข้า .p12 และ .mobileprovision ของคุณก่อนเซ็นแอป")
                                        .font(.footnote)
                                } icon: {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundColor(.orange)
                                }
                            }
                        }

                        Section("ไฟล์ .ipa ที่นำเข้าแล้ว (\(store.importedIPAs.count))") {
                            ForEach(store.importedIPAs) { item in
                                ipaRow(item)
                            }
                            .onDelete { offsets in
                                for idx in offsets {
                                    store.deleteIPA(store.importedIPAs[idx])
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("คลัง .ipa")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingImporter = true
                    } label: {
                        if isImporting {
                            ProgressView()
                        } else {
                            Label("นำเข้า .ipa", systemImage: "plus")
                        }
                    }
                    .disabled(isImporting)
                }
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: ipaTypes,
                allowsMultipleSelection: false
            ) { result in
                handleImportResult(result)
            }
            .sheet(item: $ipaToSign) { item in
                SignSheetView(ipa: item) {
                    ipaToSign = nil
                    onSignedSuccess()
                }
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.down.doc.fill")
                .font(.system(size: 52))
                .foregroundColor(.accentColor)
            Text("ยังไม่มีไฟล์ .ipa ในคลัง")
                .font(.title3.weight(.semibold))
            Text("กดปุ่มด้านล่างเพื่อเลือกไฟล์ .ipa จากแอป Files แล้วเซ็นด้วยใบรับรองของคุณเอง")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                showingImporter = true
            } label: {
                Label("นำเข้าไฟล์ .ipa", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isImporting)
        }
        .padding()
    }

    private func ipaRow(_ item: IPAItem) -> some View {
        HStack(spacing: 12) {
            AppIconThumbnail(image: store.iconImage(for: item), fallbackName: item.name)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(item.bundleId)
                    .font(.caption.monospaced())
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(item.versionDisplay) • \(item.formattedSize)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if let prov = item.provision {
                    HStack(spacing: 6) {
                        if prov.isExpired {
                            StatusPill(text: "โปรไฟล์เดิมหมดอายุ", color: .red)
                        } else if !item.bundleIdMatchesProfile {
                            StatusPill(text: "Bundle ID ไม่ตรงโปรไฟล์", color: .orange)
                        } else {
                            StatusPill(text: prov.shortTypeBadge, color: .green)
                        }
                    }
                } else {
                    StatusPill(text: "ยังไม่เซ็น / ไม่มีโปรไฟล์", color: .secondary)
                }
            }

            Spacer()

            Button("เซ็น") {
                ipaToSign = item
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.vertical, 4)
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            isImporting = true
            Task {
                defer { isImporting = false }
                do {
                    _ = try await store.importIPA(from: url)
                } catch {
                    store.alertMessage = "นำเข้า .ipa ไม่สำเร็จ: \(error.localizedDescription)"
                }
            }
        case .failure(let error):
            store.alertMessage = "เลือกไฟล์ไม่สำเร็จ: \(error.localizedDescription)"
        }
    }
}
