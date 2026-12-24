import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStoreManager
    @State private var clearedNotice = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("วิธีติดตั้งแอป", selection: $store.installMethod) {
                        ForEach(InstallMethod.allCases) { method in
                            Text(method.thaiLabel).tag(method)
                        }
                    }
                    .pickerStyle(.inline)
                } header: {
                    Text("โหมดการติดตั้ง")
                } footer: {
                    Text("โหมด Semi-Local จะเปิดเซิร์ฟเวอร์ในตัวเครื่อง iPhone (127.0.0.1) ส่งไฟล์ .ipa ให้ iOS ติดตั้งทันทีเหมือน KSign โดยไม่ต้องอัปโหลดไฟล์ออกเน็ต")
                }

                if store.installMethod == .semiLocal {
                    Section {
                        TextField("https://api.palera.in/genPlist", text: $store.plistGeneratorURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Button("รีเซ็ตเป็นค่าเริ่มต้น (api.palera.in)") {
                            store.plistGeneratorURL = AppStoreManager.defaultPlistGeneratorURL
                        }
                        .font(.footnote)
                    } header: {
                        Text("ตัวสร้าง manifest.plist (HTTPS)")
                    } footer: {
                        Text("ใช้สร้างเฉพาะไฟล์ XML ขนาดไม่กี่ร้อยไบต์ (ไม่ได้ส่งไฟล์ .ipa ออกไป) เพื่อให้ iOS ยอมรับลิงก์ HTTPS")
                    }
                } else {
                    Section {
                        TextField("https://your-ota-server.trycloudflare.com", text: $store.otaServerURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } header: {
                        Text("เซิร์ฟเวอร์ติดตั้ง OTA ภายนอก (HTTPS)")
                    } footer: {
                        Text("ใส่ลิงก์ HTTPS ของเว็บ ipa-ota-installer (เปิดอนุญาตการอัปโหลดจากภายนอกในหน้าตั้งค่าเว็บ)")
                    }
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
                    LabeledContent("เวอร์ชัน", value: "1.1.0")
                    LabeledContent("Engine", value: "Zsign + OpenSSL + Local Server")
                    LabeledContent("โหมดใบรับรอง", value: "BYOC (ผู้ใช้ใส่ Cert เอง)")
                }
            }
            .navigationTitle("ตั้งค่า")
        }
    }
}
