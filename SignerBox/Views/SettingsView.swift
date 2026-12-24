import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStoreManager
    @State private var clearedNotice = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://your-ota-server.trycloudflare.com", text: $store.otaServerURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("เซิร์ฟเวอร์ติดตั้ง OTA (HTTPS)")
                } footer: {
                    Text("ใส่ลิงก์ HTTPS ของเว็บ ipa-ota-installer (เปิดอนุญาตการอัปโหลดจากภายนอกในหน้าตั้งค่าเว็บ) หรือเซิร์ฟเวอร์ OTA ของคุณเอง เพื่อกดปุ่ม 'ติดตั้ง (OTA)' จากแท็บแอปที่เซ็นแล้วได้ทันที")
                }

                Section("พื้นที่จัดเก็บชั่วคราว") {
                    Button(role: .destructive) {
                        store.clearTemporaryFiles()
                        clearedNotice = true
                    } label: {
                        Label("ล้างไฟล์แคชชั่วคราว", systemImage: "trash")
                    }
                    if clearedNotice {
                        Text("ล้างไฟล์ชั่วคราวเรียบร้อยแล้ว")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }

                Section("เกี่ยวกับ SignerBox") {
                    LabeledContent("เวอร์ชัน", value: "1.0.1")
                    LabeledContent("Engine", value: "Zsign + OpenSSL + ZIPFoundation")
                    LabeledContent("โหมดใบรับรอง", value: "BYOC (ผู้ใช้ใส่ Cert เอง)")
                }
            }
            .navigationTitle("ตั้งค่า")
        }
    }
}
