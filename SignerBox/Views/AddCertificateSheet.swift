import SwiftUI
import UniformTypeIdentifiers

struct AddCertificateSheet: View {
    private enum PickerTarget: String, Identifiable {
        case p12
        case provision
        var id: String { rawValue }
    }

    @EnvironmentObject private var store: AppStoreManager
    @Environment(\.dismiss) private var dismiss

    @State private var nickname = ""
    @State private var password = ""
    @State private var p12Doc: PickedDocument?
    @State private var provisionDoc: PickedDocument?
    @State private var previewSummary: ProvisioningSummary?
    @State private var activePicker: PickerTarget?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        activePicker = .p12
                    } label: {
                        HStack {
                            Label(
                                p12Doc?.originalFileName ?? "เลือกไฟล์ .p12 / .pfx",
                                systemImage: p12Doc == nil ? "doc.badge.plus" : "checkmark.circle.fill"
                            )
                            .foregroundColor(p12Doc == nil ? .accentColor : .green)
                            Spacer()
                            if p12Doc != nil {
                                Text("เปลี่ยน")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    SecureField("รหัสผ่านไฟล์ .p12 (เว้นว่างได้หากไม่มี)", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("1. ไฟล์ใบรับรอง .p12 และรหัสผ่าน")
                }

                Section {
                    Button {
                        activePicker = .provision
                    } label: {
                        HStack {
                            Label(
                                provisionDoc?.originalFileName ?? "เลือกไฟล์ .mobileprovision",
                                systemImage: provisionDoc == nil ? "doc.badge.plus" : "checkmark.circle.fill"
                            )
                            .foregroundColor(provisionDoc == nil ? .accentColor : .green)
                            Spacer()
                            if provisionDoc != nil {
                                Text("เปลี่ยน")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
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
                } header: {
                    Text("2. ไฟล์ Provisioning Profile (.mobileprovision)")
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
                    .disabled(p12Doc == nil || provisionDoc == nil)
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
            .sheet(item: $activePicker) { target in
                DocumentPicker(
                    contentTypes: [.item],
                    onPick: { picked in
                        activePicker = nil
                        handlePicked(picked, for: target)
                    },
                    onCancel: {
                        activePicker = nil
                    }
                )
            }
        }
    }

    private func handlePicked(_ picked: PickedDocument, for target: PickerTarget) {
        errorMessage = nil
        let ext = picked.localURL.pathExtension.lowercased()

        switch target {
        case .p12:
            if ext != "p12" && ext != "pfx" {
                errorMessage = "ไฟล์ที่เลือก (\(picked.originalFileName)) ไม่ใช่นามสกุล .p12 หรือ .pfx กรุณาเลือกไฟล์ใบรับรอง .p12"
                return
            }
            p12Doc = picked

        case .provision:
            guard let data = try? Data(contentsOf: picked.localURL),
                  let parsed = ProvisionParser.parse(data: data) else {
                errorMessage = "ไม่สามารถอ่านข้อมูลจาก \(picked.originalFileName) ได้ กรุณาเลือกไฟล์ .mobileprovision ที่ถูกต้อง"
                return
            }
            provisionDoc = picked
            previewSummary = parsed
        }
    }

    private func saveCertificate() {
        guard let p12Doc, let provisionDoc else { return }
        do {
            let saved = try store.addCertificate(
                nickname: nickname,
                p12SourceURL: p12Doc.localURL,
                provisionSourceURL: provisionDoc.localURL,
                password: password
            )
            try? FileManager.default.removeItem(at: p12Doc.localURL)
            try? FileManager.default.removeItem(at: provisionDoc.localURL)
            Task {
                await store.checkOCSP(for: saved)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
