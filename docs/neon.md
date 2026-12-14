# ทดลอง Neon สำหรับ Money Vibe

Branch `neon` ใช้ประเมินว่า API ช้าหลังปล่อยระบบว่างหรือไม่ แอป Flutter และข้อมูลจริงยังอยู่บน Supabase ทั้งหมด การรันเครื่องมือไม่เปลี่ยน backend ในแอป

## สิ่งที่วัด

เหตุการณ์วันที่ 14 ธ.ค. 2026 เวลา 21:45:55 น. ตามเวลาไทย มี GET 12 รายการพร้อมกัน ฝั่ง Supabase บันทึกเวลาประมาณ 40–43 วินาที ต่อมาเวลา 21:47:09 น. เหลือ 36–101 ms ตัวเลขนี้มาจาก gateway ส่วนเครื่องมือนี้จับเวลาบนเครื่องผู้ใช้รวมเครือข่ายและการอ่านผล จึงเทียบตรง ๆ เพื่อสรุปว่าผู้ให้บริการใดเร็วกว่าไม่ได้

[probe.dart](../tool/neon/probe.dart) อ่าน 11 ชุดข้อมูลตามชื่อ REST เดิม และใช้ accounts แทน auth/user เพื่อแยกการวัด Data API ออกจากการล็อกอิน ใช้ตารางจำลองขนาดเท่ากัน ไม่มีการคัดลอกยอดเงินจริง รูปภาพ หรือบัญชีผู้ใช้จริง ไม่ได้จำลอง RPC, โครงสร้างทุกตาราง, CORS หรือพฤติกรรม Flutter Web

## ตรวจในเครื่อง

ใช้ PostgreSQL 16 ที่มี initdb, pg_ctl และ psql ใน PATH พร้อม Flutter SDK รันจากรากโปรเจกต์

```sh
bash tool/neon/test_local.sh
flutter test test/neon_probe_test.dart
```

สคริปต์สร้าง PostgreSQL ชั่วคราวผ่าน Unix socket ในโฟลเดอร์ส่วนตัว ปิด TCP และลบ cluster เมื่อจบ ใช้ auth.user_id() จำลองเพื่อตรวจการแยกข้อมูลและสิทธิ์อ่านอย่างเดียว ห้ามนำ test_fixture.sql ไปใช้บนคลาวด์

## ตั้งค่า Neon Free

1. สร้างโปรเจกต์ทดสอบแยกใน Singapore และใช้ฐานข้อมูลว่าง เปิด [Data API](https://neon.com/docs/data-api/get-started) และตั้ง JWT provider สำหรับผู้ใช้ทดสอบ ปิดการ grant สิทธิ์ทุกตารางอัตโนมัติ ตรวจ [โควตา Free](https://neon.com/pricing) ก่อนเริ่ม
2. ใช้ค่า sub ของ JWT ผู้ใช้ทดสอบเป็น subject โดย token ต้องออกโดย issuer ที่ตั้งไว้และยังไม่หมดอายุ ใช้ JWT ฝั่งผู้ใช้เท่านั้น อย่าใช้ Neon API key หรือ token บัญชีจริง
3. ตั้งค่า libpq ผ่าน PGSERVICE สำหรับฐานข้อมูลทดสอบใน ~/.pg_service.conf โดยระบุ host, dbname, user และ sslmode=require ใช้ .pgpass ที่จำกัดสิทธิ์ 0600 หรือให้ psql ถามรหัสผ่าน เก็บข้อมูลลับนอก repo
4. รันครั้งเดียวด้วยเจ้าของฐานข้อมูล โดยแทนค่า subject ให้ตรงกับผู้ทดสอบ สคริปต์จะหยุดถ้า public มีตารางแล้ว

```sh
PGSERVICE=neon_sandbox psql -X -v subject='REPLACE_WITH_TEST_SUB' -f tool/neon/fixture.sql
```

[fixture.sql](../tool/neon/fixture.sql) สร้างตาราง mv_probe_ จำนวน 12 ตาราง แต่ละตารางมี 100 แถวสำหรับผู้ทดสอบและอีก 1 แถวสำหรับผู้ใช้อื่น เปิด RLS ให้ authenticated อ่านได้เฉพาะแถวของตน ห้ามรันกับ production หรือผ่าน supabase db push

## วัดเวลาหลัง idle

ใช้ zsh บน macOS คัดลอก URL จากหน้า Data API ให้ครบส่วนชื่อฐานข้อมูลและ /rest/v1 แก้ host ตัวอย่างให้ตรงกับโปรเจกต์ คำสั่ง read รับ JWT แบบไม่แสดงบนจอ

```zsh
export NEON_DATA_API_URL='https://ep-example.apirest.ap-southeast-1.aws.neon.tech/neondb/rest/v1'
read -rs 'NEON_TEST_JWT?Test user JWT > '
export NEON_TEST_JWT
dart tool/neon/probe.dart
dart tool/neon/probe.dart
unset NEON_TEST_JWT
```

- ทดสอบรอบแรกให้ผ่านก่อน จากนั้นปิด SQL editor และหยุด query ทั้งหมด ทิ้งไว้เกิน 5 นาที เช่น 10 นาที แล้วรันสองครั้งติดกันเพื่อเทียบรอบแรกกับรอบอุ่น ทำซ้ำหลัง 1 ชั่วโมงและข้ามคืน ตรวจ JWT ก่อนวัด หากการล็อกอินปลุก compute ให้บันทึกว่ารอบนั้นไม่ใช่ cold start
- วัดอย่างน้อย 3 คู่ต่อช่วงจากเครือข่ายเดียวกัน จดเวลาว่าง, wall_ms, รายการที่ช้าที่สุดและจำนวน timeout ดูว่ารอบแรกกลับมาช้าหลายสิบวินาทีอีกหรือไม่ อย่าตัดรอบที่ล้มเหลวทิ้ง
- wall_ms เป็นเวลารวมที่รอทั้งชุด อ่านแต่ละรายการพร้อมกันครั้งเดียว จำกัด 60 วินาทีรวมเวลารับ body และยกเลิกเมื่อหมดเวลา ไม่มี retry ผลลัพธ์ JSON ไม่แสดง JWT หรือข้อมูลรายแถว
- Exit 0 หมายถึงครบทุกชุดและข้อมูลตรง Exit 64 ให้ตรวจ URL และ token ส่วน Exit 1 ให้ดู result และ status เช่น 401 ตรวจ issuer และอายุ JWT, 403 ตรวจ GRANT, 404 ตรวจชื่อฐานข้อมูลและ schema, invalid_data ตรวจ sub และ RLS รวมถึงจำนวนแถว
- เมื่อเสร็จให้ลบเฉพาะโปรเจกต์ทดสอบที่สร้างขึ้นเมื่อไม่ต้องการเก็บผลแล้ว ไม่มีการแก้ค่าในแอปที่ต้องย้อนกลับ

## ก่อนพิจารณาย้ายจริง

เก็บผลเทียบกับ Supabase sandbox ที่มีรูปแบบข้อมูลและวิธีจับเวลาเดียวกัน แยกวัด refresh token และ auth/user อีกชุด แล้วจึงตัดสินใจ หากไปต่อให้ทำตามลำดับนี้

1. ทดสอบ schema และ RPC ของพอร์ต รวมถึง transaction ที่ต้องสำเร็จทั้งชุด ตรวจการแมป user ID และ RLS ด้วยผู้ใช้สองคน
2. สร้าง adapter ผ่าน DatabaseRepository และแยก Auth, Google login, Storage สำหรับรูปบัญชีและหุ้น รวมถึง delete-account, mirror-stock-logo และ yahoo-quote
3. ทดลองนำเข้าข้อมูลใน sandbox ตรวจจำนวนแถว ยอดบัญชีและต้นทุนตรงกัน เตรียมแผนหยุดเขียนและย้อนกลับก่อนเปลี่ยน production ห้ามเปิดสองระบบให้เขียนแยกกันโดยไม่มีแผนกระทบยอด
