# SignerBox — แอปเซ็น `.ipa` บน iPhone (BYOC: ผู้ใช้ใส่ Cert เอง)

แอป iOS เขียนด้วย **SwiftUI + Zsign + OpenSSL + ZIPFoundation** สำหรับนำเข้าใบรับรองของผู้ใช้เอง (`.p12` + รหัสผ่าน + `.mobileprovision`) เพื่อเซ็นไฟล์ `.ipa` บนตัว iPhone โดยตรง และติดตั้งผ่านเซิร์ฟเวอร์ OTA หรือแชร์ไฟล์ `.ipa` ที่เซ็นแล้วออกไปได้ทันที

> ออกแบบให้ Build เป็นไฟล์ **`SignerBox-unsigned.ipa`** ได้ฟรีผ่าน **GitHub Actions (macOS)** โดยไม่ต้องมีเครื่อง Mac และไม่ต้องใช้บัญชี Apple Developer ตอนคอมไพล์

---

## ฟีเจอร์หลัก
- **BYOC (Bring Your Own Certificate)**: แอปไม่มีใบรับรองผูกติดมา — ผู้ใช้แต่ละคนนำเข้า `.p12` + รหัสผ่าน (เก็บใน iOS Keychain) และ `.mobileprovision` ของตัวเอง
- **ตรวจสอบ OCSP ออนไลน์กับ Apple**: เช็กได้ทันทีว่าใบรับรองที่ใส่เข้ามายังใช้งานได้ (Active) หรือถูกเพิกถอน (Revoked)
- **เซ็น `.ipa` บนตัว iPhone ด้วย Zsign**:
  - เปลี่ยนชื่อแอป, เปลี่ยน Bundle ID, เปลี่ยนเวอร์ชันได้
  - มีโหมด **ปรับ Bundle ID ให้ตรงกับโปรไฟล์อัตโนมัติ** (แก้ปัญหา Bundle ID ไม่ตรงกับ Provisioning Profile)
- **ส่งออกและติดตั้งได้ 2 แบบ**:
  1. **ติดตั้ง (OTA)**: เชื่อมกับเว็บ `ipa-ota-installer` (หรือเซิร์ฟเวอร์ OTA HTTPS ของคุณ) กดปุ่มเดียวอัปโหลดแล้วเด้งหน้าต่างติดตั้งบน iPhone ทันที
  2. **แชร์ / บันทึก `.ipa`**: ส่งออกไฟล์ `.ipa` ที่เซ็นแล้วไปยัง Files / AirDrop / Telegram

---

## วิธี Build เป็นไฟล์ `.ipa` ฟรีผ่าน GitHub Actions (ไม่ต้องมีเครื่อง Mac)

1. สร้าง Repository ใหม่บน **GitHub** (ตั้งเป็น Public หรือ Private ก็ได้ — GitHub Free มีโควต้า Actions ฟรี)
2. อัปโหลดโค้ดทั้งหมดในโฟลเดอร์ `ios-ipa-signer` ขึ้น GitHub (Push ไปที่ branch `main`):
   ```powershell
   cd C:\Users\wanpr\.gemini\antigravity\scratch\ios-ipa-signer
   git init
   git add .
   git commit -m "Initial SignerBox iOS IPA Signer"
   git branch -M main
   git remote add origin https://github.com/<USERNAME>/<REPO>.git
   git push -u origin main
   ```
3. เปิดแท็บ **Actions** บนหน้า GitHub Repository ของคุณ → จะเห็น Workflow ชื่อ **`Build SignerBox IPA (Unsigned)`** กำลังทำงาน (ใช้เวลาประมาณ 3–5 นาที)
4. เมื่อ Build ขึ้นสีเขียว ✅ ให้เลื่อนลงไปที่ส่วน **Artifacts** แล้วกดดาวน์โหลด **`SignerBox-unsigned-ipa`** (แตกไฟล์ ZIP จะได้ **`SignerBox-unsigned.ipa`**)
   - *เคล็ดลับ*: ถ้าสร้าง Tag เช่น `git tag v1.0.0 && git push origin v1.0.0` ระบบจะสร้างหน้า **GitHub Release** พร้อมไฟล์ `.ipa` ให้ดาวน์โหลดโดยตรงอัตโนมัติ

---

## วิธีติดตั้ง SignerBox ลง iPhone ครั้งแรก
ไฟล์ที่ได้จากการ Build จะเป็นแบบ **Unsigned** (ยังไม่เซ็น):
- ผู้ใช้สามารถนำ `SignerBox-unsigned.ipa` ไปติดตั้งลง iPhone ด้วย **Sideloadly / AltStore / SideStore** (Apple ID ฟรี 7 วัน) หรือเซ็นด้วยใบรับรอง `.p12` ของตัวเองแล้วติดตั้งผ่านเว็บ OTA ได้เลยครับ
- เมื่อเปิดแอป `SignerBox` บน iPhone แล้ว:
  1. ไปที่แท็บ **ใบรับรอง** → กด `+` → ใส่ `.p12` + รหัสผ่าน + `.mobileprovision` ของคุณเอง
  2. ไปที่แท็บ **คลัง .ipa** → กด `+` เลือกไฟล์ `.ipa` → กด **เซ็น**
  3. ไปที่แท็บ **เซ็นแล้ว** → กด **แชร์ / บันทึก .ipa** หรือตั้งค่าลิงก์ HTTPS ของเว็บ `ipa-ota-installer` ในแท็บ **ตั้งค่า** แล้วกด **ติดตั้ง (OTA)** ได้เลย!
