# Store Release Checklist

ขั้นตอนเตรียม Money Vibe ขึ้น App Store / Google Play งานในไฟล์นี้ต้องทำเองนอกโค้ด

ทดสอบกับฐานแยกตาม [STORE_TEST.md](STORE_TEST.md)

## 1. Neon (prod)
- [ ] ตั้ง [Neon Auth และ Data API](NEON_SETUP.md) แล้วตรวจ `config/neon.prod.json` ว่าใช้ APP_ENV=prod และชี้ฐานถูกต้อง
- [ ] ทดสอบการยืนยันอีเมล รีเซ็ตรหัสผ่านด้วย OTP และลบบัญชีด้วยบัญชีจำลอง
- [ ] หากเปิดใช้รูป ให้ตรวจ Neon Function, Object Storage และการลบไฟล์ของผู้ใช้

## 2. Privacy Policy
- [ ] เผยแพร่หน้า Privacy Policy (ระบุว่าเก็บอีเมลและข้อมูลการเงินไว้ใน Neon, ส่ง ticker ไป Finnhub เมื่อผู้ใช้ใส่ key เอง, ใช้ Frankfurter ดึงอัตราแลกเปลี่ยน และวิธีลบบัญชี)
- [ ] ใส่ `PRIVACY_POLICY_URL` ใน `config/neon.prod.json` (ดู `config/neon.prod.example.json`) แล้วลิงก์จะแสดงใน ตั้งค่า → เกี่ยวกับ
- [ ] ใส่ URL เดียวกันใน App Store Connect และ Play Console

## 3. Android (Google Play)
- [ ] สร้าง upload keystore (ครั้งเดียว และเก็บสำรองไว้ให้ดี)
  ```bash
  keytool -genkey -v -keystore ~/upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
  ```
- [ ] คัดลอก `android/key.properties.example` → `android/key.properties` แล้วกรอกค่า (ไฟล์นี้ถูก gitignore ไว้แล้ว)
- [ ] Build: `scripts/build_store.sh android`
- [ ] ตรวจ signature: `keytool -printcert -jarfile build/app/outputs/bundle/prodRelease/app-prod-release.aab`
- [ ] เปิด Play App Signing
- [ ] กรอก **Data safety**: Email, Financial info (บันทึกโดยผู้ใช้), Photos (เลือกเอง ไม่ upload ยกเว้นไอคอนบัญชี), เข้ารหัสระหว่างส่ง, ผู้ใช้ขอลบข้อมูลได้ในแอป

## 4. iOS (App Store)
- [ ] Build: `scripts/build_store.sh ios` (ใช้ `ios/ExportOptions-appstore.plist`)
- [ ] เปิด Xcode → Runner target → ตรวจว่า `PrivacyInfo.xcprivacy` อยู่ใน Copy Bundle Resources
- [ ] กรอก **App Privacy**: Email Address และ Other Financial Info (Linked to user, ไม่ใช้ tracking), Photos (App Functionality)
- [ ] ระบุใน Review Notes ว่าการลบบัญชีอยู่ที่ ตั้งค่า → บัญชีผู้ใช้ → ลบบัญชี

## 5. ทั้งสอง Store
- [ ] เพิ่มเลข `version` ใน `pubspec.yaml` (build number คำนวณจากจำนวน commit อัตโนมัติ)
- [ ] เตรียมบัญชีทดสอบที่มีข้อมูลตัวอย่างให้ reviewer
- [ ] เก็บ `build/symbols/` ของแต่ละ release ไว้ถอด stack trace (build ใช้ `--obfuscate`)

ทุก build ปิดส่วน "การติดตั้ง" และการแจ้งเตือนให้ติดตั้งใหม่ รวมถึง iOS ที่ sideload

## สิ่งที่ store build (`DISTRIBUTION=store`) ซ่อนไว้
- ตัวเลือกแหล่งราคาหุ้น Yahoo Finance; Settings และ service บังคับใช้ Finnhub แม้เคยเลือก Yahoo ไว้

## แหล่งราคาหุ้น
- Store build ใช้ Finnhub เท่านั้น (ผู้ใช้ต้องใส่ API key เอง)
- Build ส่วนตัว/sideload เลือก Yahoo ได้ที่ ตั้งค่า → API → ปิด "ใช้ Finnhub ดึงราคาหุ้น"; ค่าเริ่มต้นยังเป็น Finnhub
- Yahoo ใช้ `GET https://query1.finance.yahoo.com/v8/finance/chart/{symbol}?interval=1d&range=1d` โดยอ่าน `regularMarketPrice` และคำนวณเปอร์เซ็นต์เทียบ `chartPreviousClose` (สำรองด้วย `previousClose`)
- ไม่มีราคา Pre/Post; โลโก้/ชื่อบริษัทยังใช้ Finnhub และอัตราแลกเปลี่ยนยังใช้ Frankfurter
- Yahoo ล้มเหลวให้คงราคาเดิมตามกติกา snapshot ครบทั้งพอร์ต; ไม่มีการสลับผู้ให้บริการอัตโนมัติ
- พอร์ตหุ้นไทยไม่มีราคาอัตโนมัติ ต้องกรอกเองในช่อง "ราคาปัจจุบัน"
- Yahoo เป็น endpoint ไม่เป็นทางการ อาจถูกจำกัดหรือเปลี่ยนรูปแบบได้
  - ดูวิธีตั้งค่าใน [บริการเสริม](NEON_SETUP.md#บริการเสริม)

### สถานะการเชื่อม Yahoo สำหรับ build ส่วนตัว

ครบด้านโค้ด 3/3 · ยังไม่ยืนยัน live service และ Store binary

| ส่วนจาก UI/design | ทำถึงไหน | ขาด/ครบ | หมายเหตุ |
| --- | --- | --- | --- |
| เลือกแหล่งราคา | UI มีแล้ว; บันทึก preference ผ่าน Provider | ครบ | ซ่อนและบังคับ Finnhub ใน Store |
| ราคาหุ้น US และ % เปลี่ยนแปลง | UI เดิม; API เชื่อมแล้ว | ครบ | ตรวจ local ตามบันทึกด้านล่าง |
| ข้อมูลว่าง/โหลดไม่ครบ | UI เดิม; API คืนผลล้มเหลวและคงราคาเก่า | ครบ | ใช้กติกา snapshot เดิม |

ตรวจ UI เทียบ `docs/design.md` โดยใช้ `SettingsToggleTile` เดิม ไม่มี mock; ไม่รวมการคืนราคา Pre/Post หรือราคาหุ้นไทย

ผลตรวจ 2026-10-16: `dart format .` (เรียก Dart SDK โดยตรงเพราะ Flutter wrapper เขียน cache นอก sandbox), `tool/check_design.sh`, static analysis ของไฟล์ที่แก้ และ assert self-check ชั่วคราวของ quote mapping/flag ทั้งส่วนตัวและ Store ผ่านแล้ว ไม่ได้เพิ่ม unit test หรือทดสอบ browser ตามกติกาโปรเจกต์

Live probe ของ Yahoo สำหรับ AAPL ได้ HTTP 429 จากเครือข่ายที่ตรวจ จึงยังไม่ยืนยัน live success หรือความเร็วช่วงตลาดเปิด และยังไม่ได้ build IPA/AAB จริง
