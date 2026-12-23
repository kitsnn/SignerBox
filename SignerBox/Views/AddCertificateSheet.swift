import SwiftUI
import UniformTypeIdentifiers

struct AddCertificateSheet: View {
    @EnvironmentObject private var store: AppStoreManager
    @Environment(\.dismiss) private var dismiss

    @State private var nickname = ""
    @State private var password = ""
    @State private var p12URL: URL?
    @State private var provisionURL: URL?
    @State private var previewSummary: ProvisioningSummary?
    @State private var pickingP12 = false
    @State private var pickingProvision = false
    @State private var errorMessage: String?

    private var p12Types: [UTType] {
        var types: [UTType] = [.pkcs12, .data]
        if let p12 = UTType(filenameExtension: "p12") {
            types.insert(p12, at: 0)
        }
        return types
    }

    private var provisionTypes: [UTType] {
        var types: [UTType] = [.data]
        if let prov = UTType(filenameExtension: "mobileprovision") {
            types.insert(prov, at: 0)
        }
        return types
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("1. ไฟล์ใบรับรอง .p12 และรหัสผ่าน") {
                    Button {
                        pickingP12 = true
                    } label: {
                        HStack {
                            Label(
                                p12URL?.lastPathComponent ?? "เลือกไฟล์ .p12",
                                systemImage: p12URL == nil ? "doc.badge.plus" : "checkmark.circle.fill"
                            )
                            Spacer()
                        }
                    }

                    SecureField("รหัสผ่านไฟล์ .p12 (เว้นว่างได้หากไม่มี)", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("2. ไฟล์ Provisioning Profile (.mobileprovision)") {
                    Button {
                        pickingProvision = true
                    } label: {
                        HStack {
                            Label(
                                provisionURL?.lastPathComponent ?? "เลือกไฟล์ .mobileprovision",
                                systemImage: provisionURL == nil ? "doc.badge.plus" : "checkmark.circle.fill"
                            )
                            Spacer()
                        }
                    }

                    if let preview = previewSummary {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("ทีม: \(preview.teamName.isEmpty ? "-" : preview.teamName)")
                                .font(.caption)
                            Text("โปรไฟล์: \(preview.profileName)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text("ประเภท: \(preview.shortTypeBadge) • App ID: \(preview.allowedBundleId)")
                                .font(.caption.monospaced())
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section("3. ชื่อเรียก (ไม่บังคับ)") {
                    TextField("เช่น ใบรับรองส่วนตัว 2026", text: $nickname)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundColor(.red)
                            .font(.subheadline)
                    }
                }

                Section {
                    Button {
                        saveCertificate()
                    } label: {
                        HStack {
                            Spacer()
                            Text("บันทึกใบรับรอง")
                                .font(.headline)
                            Spacer()
                        }
                    }
                    .disabled(p12URL == nil || provisionURL == nil)
                }
            }
            .navigationTitle("เพิ่มใบรับรอง")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("ยกเลิก") {
                        dismiss()
                    }
                }
            }
            .fileImporter(
                isPresented: $pickingP12,
                allowedContentTypes: p12Types,
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    p12URL = url
                    errorMessage = nil
                }
            }
            .fileImporter(
                isPresented: $pickingProvision,
                allowedContentTypes: provisionTypes,
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    provisionURL = url
                    errorMessage = nil
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        previewSummary = ProvisionParser.parse(data: data)
                        if previewSummary == nil {
                            errorMessage = "ไฟล์นี้ไม่ใช่ .mobileprovision ที่ถูกต้อง"
                        }
                    }
                }
            }
        }
    }

    private func saveCertificate() {
        guard let p12URL, let provisionURL else { return }
        do {
            let saved = try store.addCertificate(
                nickname: nickname,
                p12SourceURL: p12URL,
                provisionSourceURL: provisionURL,
                password: password
            )
            Task {
                await store.checkOCSP(for: saved)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
