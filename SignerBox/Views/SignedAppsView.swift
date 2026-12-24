import SwiftUI

struct SignedAppsView: View {
    @EnvironmentObject private var store: AppStoreManager
    @Environment(\.openURL) private var openURL

    @State private var localInstallTarget: IPAItem?
    @State private var uploadingId: UUID?

    var body: some View {
        NavigationStack {
            Group {
                if store.signedIPAs.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "checkmark.seal")
                            .font(.system(size: 50))
                            .foregroundColor(.secondary)
                        Text("ยังไม่มีแอปที่เซ็นแล้ว")
                            .font(.title3.weight(.semibold))
                        Text("ไปที่แท็บ \"คลัง .ipa\" แล้วกดปุ่ม \"เซ็น\" เพื่อสร้างไฟล์ .ipa ที่เซ็นด้วยใบรับรองของคุณ")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    .padding()
                } else {
                    List {
                        Section {
                            ForEach(store.signedIPAs) { item in
                                signedRow(item)
                            }
                            .onDelete { offsets in
                                for idx in offsets {
                                    store.deleteIPA(store.signedIPAs[idx])
                                }
                            }
                        } footer: {
                            Text(
                                store.installMethod == .semiLocal
                                    ? "โหมดปัจจุบัน: ติดตั้งในเครื่องทันที (Semi-Local แบบ KSign) — ไม่ต้องเปิดคอม ไม่ต้องอัปโหลด .ipa ออกเน็ต"
                                    : "โหมดปัจจุบัน: อัปโหลดผ่านเว็บ OTA ภายนอก (เปลี่ยนกลับเป็น Semi-Local ได้ในแท็บ 'ตั้งค่า')"
                            )
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("แอปที่เซ็นแล้ว")
            .sheet(item: $localInstallTarget) { item in
                LocalInstallSheetView(ipa: item)
            }
        }
    }

    private func signedRow(_ item: IPAItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                AppIconThumbnail(image: store.iconImage(for: item), fallbackName: item.name)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text(item.bundleId)
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Text("\(item.versionDisplay) • \(item.formattedSize)")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    HStack(spacing: 6) {
                        if let team = item.signedWithTeam {
                            StatusPill(text: "เซ็นด้วย \(team)", color: .green)
                        }
                        if !item.bundleIdMatchesProfile {
                            StatusPill(text: "Bundle ID ไม่ตรงโปรไฟล์", color: .red)
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    handleInstallTap(for: item)
                } label: {
                    if uploadingId == item.id {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Label("ติดตั้งลงเครื่อง", systemImage: "arrow.down.app.fill")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(uploadingId != nil)

                ShareLink(item: store.ipaURL(for: item)) {
                    Label("แชร์ / บันทึก", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 6)
    }

    private func handleInstallTap(for item: IPAItem) {
        switch store.installMethod {
        case .semiLocal:
            localInstallTarget = item

        case .externalOTA:
            triggerExternalOTAInstall(for: item)
        }
    }

    private func triggerExternalOTAInstall(for item: IPAItem) {
        let serverURL = store.otaServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !serverURL.isEmpty else {
            store.alertMessage = "ยังไม่ได้ตั้งค่าลิงก์เว็บ OTA ภายนอก — สามารถสลับไปใช้โหมด 'ติดตั้งในเครื่องทันที (Semi-Local)' ในแท็บตั้งค่าเพื่อติดตั้งโดยไม่ต้องใช้เว็บภายนอกครับ"
            return
        }

        uploadingId = item.id
        Task {
            defer { uploadingId = nil }
            do {
                let result = try await OTAUploadService.uploadAndGetInstallURL(
                    ipaURL: store.ipaURL(for: item),
                    displayName: item.name,
                    serverBaseURLString: serverURL
                )
                openURL(result.itmsURL)
            } catch {
                store.alertMessage = error.localizedDescription
            }
        }
    }
}
