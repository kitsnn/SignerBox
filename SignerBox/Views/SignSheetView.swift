import SwiftUI

struct SignSheetView: View {
    @EnvironmentObject private var store: AppStoreManager
    @Environment(\.dismiss) private var dismiss

    let ipa: IPAItem
    let onCompleted: () -> Void

    @State private var chosenCertId: UUID?
    @State private var options = SigningOptions()
    @State private var isSigning = false
    @State private var statusText = ""
    @State private var errorMessage: String?

    private var selectedCert: CertificateItem? {
        if let chosenCertId, let match = store.certificates.first(where: { $0.id == chosenCertId }) {
            return match
        }
        return store.activeCertificate
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("แอปที่จะเซ็น") {
                    HStack(spacing: 12) {
                        AppIconThumbnail(image: store.iconImage(for: ipa), fallbackName: ipa.name, size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ipa.name).font(.headline)
                            Text(ipa.bundleId).font(.caption.monospaced()).foregroundColor(.secondary)
                            Text("\(ipa.versionDisplay) • \(ipa.formattedSize)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section("เลือกใบรับรอง (.p12 + .mobileprovision)") {
                    if store.certificates.isEmpty {
                        Label("ยังไม่มีใบรับรอง กรุณาเพิ่มในแท็บ 'ใบรับรอง' ก่อน", systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                            .font(.subheadline)
                    } else {
                        Picker("ใบรับรอง", selection: Binding(
                            get: { selectedCert?.id ?? store.certificates[0].id },
                            set: { chosenCertId = $0 }
                        )) {
                            ForEach(store.certificates) { cert in
                                Text("\(cert.displayTitle) (\(cert.provision.shortTypeBadge))")
                                    .tag(cert.id)
                            }
                        }

                        if let cert = selectedCert {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Bundle ID ที่โปรไฟล์อนุญาต: \(cert.provision.allowedBundleId)")
                                    .font(.caption.monospaced())
                                    .foregroundColor(.secondary)
                                if cert.provision.isExpired {
                                    Text("⚠️ โปรไฟล์นี้หมดอายุแล้ว อาจติดตั้งบน iPhone ไม่ผ่าน")
                                        .font(.caption)
                                        .foregroundColor(.red)
                                }
                                if cert.ocspStatus == .revoked {
                                    Text("⚠️ ใบรับรองนี้ถูก Apple เพิกถอน (Revoked) แล้ว")
                                        .font(.caption)
                                        .foregroundColor(.red)
                                }
                            }
                        }
                    }
                }

                Section("ปรับแต่งข้อมูลแอป (ไม่บังคับ)") {
                    TextField("ชื่อแอปใหม่ (เว้นว่าง = ใช้ชื่อเดิม)", text: $options.customName)
                    TextField("Bundle ID ใหม่ (เว้นว่าง = ใช้ตามอัตโนมัติ)", text: $options.customBundleId)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("เวอร์ชันใหม่ (เช่น 1.0.0)", text: $options.customVersion)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Toggle("ปรับ Bundle ID ให้ตรงโปรไฟล์อัตโนมัติ", isOn: $options.autoMatchProfileBundleId)
                }

                Section("ตัวเลือกขั้นสูง") {
                    Toggle("เซ็นแบบ Ad-Hoc (ไม่ต้องใช้สิทธิ์ใบรับรอง)", isOn: $options.adhoc)
                    Toggle("ตัดไฟล์ embedded.mobileprovision ออก", isOn: $options.removeProvision)
                }

                if isSigning {
                    Section("สถานะการทำงาน") {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(statusText.isEmpty ? "กำลังเริ่มเซ็นไฟล์..." : statusText)
                                .font(.subheadline)
                        }
                    }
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
                        startSigning()
                    } label: {
                        HStack {
                            Spacer()
                            Label("เริ่มเซ็นไฟล์ .ipa", systemImage: "signature")
                                .font(.headline)
                            Spacer()
                        }
                    }
                    .disabled(isSigning || selectedCert == nil)
                }
            }
            .navigationTitle("เซ็นแอป")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("ปิด") {
                        dismiss()
                    }
                    .disabled(isSigning)
                }
            }
            .onAppear {
                chosenCertId = store.activeCertificate?.id
            }
        }
    }

    private func startSigning() {
        guard let cert = selectedCert else { return }
        isSigning = true
        errorMessage = nil
        statusText = "กำลังเตรียมไฟล์..."

        Task {
            do {
                _ = try await store.signIPA(
                    item: ipa,
                    certificate: cert,
                    options: options,
                    onStatus: { msg in
                        Task { @MainActor in
                            statusText = msg
                        }
                    }
                )
                isSigning = false
                onCompleted()
            } catch {
                isSigning = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
