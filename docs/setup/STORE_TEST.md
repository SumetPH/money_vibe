# Store Test บน Neon

## 1. เตรียมฐานทดสอบ
ใช้ [Neon dev](NEON_SETUP.md) แยกจากข้อมูลจริงและตั้งค่า OTP ก่อนทดสอบการกู้รหัสผ่าน

```sh
flutter run --flavor dev --dart-define-from-file=config/neon.json --dart-define=DISTRIBUTION=store
```

## 2. ตรวจฐาน
ใช้บัญชีจำลองสองบัญชี ตรวจว่ามองไม่เห็นข้อมูลข้ามบัญชี ทดสอบลบบัญชีจำลองหนึ่งบัญชีและตรวจว่าอีกบัญชียังใช้งานได้


## 3. Checklist การทดสอบในแอป

### Auth
- [ ] สมัครด้วยรหัสผ่านสั้นกว่า 8 ตัว → ถูกปฏิเสธ
- [ ] สมัครด้วยรหัสผ่าน 8 ตัวขึ้นไป → สำเร็จ
- [ ] Login ผิดรหัส → ข้อความภาษาไทยที่ไม่มี exception ดิบ
- [ ] ลืมรหัสผ่าน: กรอกอีเมล → ได้อีเมลที่มีรหัสยืนยัน → เปิดหน้า "ตั้งรหัสผ่านใหม่"
- [ ] กรอกรหัสผิด → "รหัสยืนยันไม่ถูกต้องหรือหมดอายุ" และยังอยู่หน้าเดิม
- [ ] รหัสผ่านใหม่สั้นกว่า 8 ตัว หรือช่องยืนยันไม่ตรง → ถูกปฏิเสธ
- [ ] กรอกรหัสถูก → กลับหน้า login พร้อมข้อความให้เข้าสู่ระบบ (ไม่ถูก login อัตโนมัติ) แล้ว login ด้วยรหัสใหม่ได้
- [ ] กด "ส่งอีกครั้ง" ถี่ ๆ → ข้อความให้รอสักครู่

### Store build ซ่อนฟีเจอร์ถูกต้อง
- [ ] Settings ไม่มี toggle Yahoo, LLM API Key และหมวด "การติดตั้ง"
- [ ] Settings → เกี่ยวกับ มี "นโยบายความเป็นส่วนตัว" และกดแล้วเปิด browser
- [ ] เมนูพอร์ตไม่มี "วิเคราะห์พอร์ต"

### ราคาและอัตราแลกเปลี่ยน (ทดสอบหุ้นใน build ส่วนตัว)
- [ ] พอร์ตสหรัฐฯ ที่ยังไม่ใส่ Finnhub key → กดรีเฟรชแล้วมีข้อความให้ใส่ key และไม่ crash
- [ ] ใส่ Finnhub key → รีเฟรชแล้วได้ราคาและโลโก้
- [ ] ตรวจใน Storage ว่าโลโก้อยู่ที่ `stock-logos/{user_id}/{uuid}`
- [ ] พอร์ตหุ้นไทย → รีเฟรชแล้วไม่ดึงราคา และแก้ "ราคาปัจจุบัน" เองได้
- [ ] บัญชี USD ที่เปิด auto update rate → ได้อัตรา USD/THB (จาก Frankfurter)
- [ ] ปิดแอปแล้วเปิดใหม่ → Finnhub key ยังอยู่ (เก็บใน secure storage)

### ลบบัญชี
1. เตรียมข้อมูลให้ครบทุกโมดูล: บัญชี (อัปโหลดรูปไอคอน), ธุรกรรม, หมวดหมู่, งบประมาณ, รายการประจำ, พอร์ตพร้อมหุ้น, Cash-flow และ planned purchase
2. ทดสอบ:
   - [ ] พิมพ์อีเมลผิดใน dialog → ไม่ลบ และมีข้อความ "อีเมลไม่ตรงกัน"
   - [ ] พิมพ์อีเมลถูก → ลบสำเร็จแล้วกลับไปหน้า login
   - [ ] Login ด้วยบัญชีเดิม → ไม่ได้ (user ถูกลบแล้ว)
3. ตรวจใน Dashboard:
   - [ ] Authentication → Users ไม่มี user นี้
   - [ ] Storage → ไม่มีโฟลเดอร์ `{user_id}` ใน `account-icons` และ `stock-logos`
   - [ ] ทุกตารางไม่มีแถวของ user นี้
     ```sql
     select 'accounts', count(*) from accounts where user_id = '<uid>'
     union all select 'transactions', count(*) from transactions where user_id = '<uid>'
     union all select 'sync_logs', count(*) from sync_logs where user_id = '<uid>'
     union all select 'planned_purchases', count(*) from planned_purchases where user_id = '<uid>';
     ```

### Neon Function เมื่อเปิดใช้งาน
- [ ] POST ไปยัง `/mirror` และ `/purge` โดยไม่มี token ต้องได้ 401
- [ ] ตรวจว่า `/mirror` ปฏิเสธ URL นอกโดเมนที่อนุญาต

### Android build
- [ ] `scripts/build_store.sh android dev` ได้ `.aab` ที่ sign ด้วย upload key
- [ ] ติดตั้งผ่าน Play Console → Internal testing แล้วลองใช้งานตาม checklist ข้างบน

### iOS build
- [ ] `scripts/build_store.sh ios dev` ได้ `.ipa`
- [ ] อัปโหลดขึ้น TestFlight แล้วลองเลือกรูปไอคอนบัญชี ต้องมีข้อความขอสิทธิ์ภาษาไทยและไม่ crash

ทำตาม [STORE_RELEASE.md](STORE_RELEASE.md) เมื่อพร้อม
