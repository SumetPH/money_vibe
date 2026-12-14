# ย้ายฐานข้อมูลการเงินของ Money Vibe ไป Neon

เลือกปลายทางตอน build ด้วย `DATABASE_BACKEND=neon` และ `NEON_DATA_API_URL` หากไม่ระบุทั้งสองค่า แอปใช้ Supabase ตามเดิม ถ้ากำหนดผิด แอปจะไปหน้าตั้งค่า เมื่อ Neon ใช้งานไม่ได้จะไม่มีการเขียนสำรองลงฐานเดิม

| ส่วน | ปลายทางของ Neon build |
|---|---|
| บัญชี ธุรกรรม หมวดหมู่ งบประมาณ รายการประจำ พอร์ต กระแสเงินสด และ sync_logs | Neon PostgreSQL ผ่าน Data API |
| RPC ซื้อหุ้น ขายหุ้น และอัปเดตราคาหลายรายการ | Neon |
| อีเมล รหัสผ่าน Google Login การต่อ session และ has_password | Supabase Auth และ RPC เดิม |
| รูปบัญชี โลโก้หุ้น mirror-stock-logo และ yahoo-quote | Supabase Storage และ Edge Functions |
| ลบบัญชีถาวร | Edge Function ลบข้อมูล Neon ก่อนลบไฟล์และบัญชี Supabase |

`DatabaseManager` ส่งค่าไปยัง `SupabaseRepository` ที่ใช้สัญญา DatabaseRepository เดิม ทุก adapter การเงินเรียก PostgrestClient ตัวเดียวตาม build ฝั่ง Neon แนบ access token ของผู้ใช้แต่ละครั้ง ไม่ส่ง apikey ไม่ตาม redirect และไม่ retry อัตโนมัติ จำกัดการรอ 20 วินาทีรวมอ่าน body หากเขียนแล้ว timeout ให้ตรวจข้อมูลอีกครั้งก่อนลองซ้ำ เพราะ server อาจบันทึกแล้ว แยกพื้นที่ snapshot ตาม endpoint และผู้ใช้ การเปลี่ยนฐานไม่แก้ latency ของ Auth หรือปัญหาเครือข่ายโดยอัตโนมัติ

## 1. เตรียมโปรเจกต์ทดสอบ

- ใช้ Neon ฐานว่างสำหรับแอป แยกจาก [benchmark](neon.md) และแยก dev กับ production ห้ามใช้ JWT production กับ sandbox
- เปิด [Neon Data API](https://neon.com/docs/data-api/get-started) และตั้งผู้ให้บริการ JWT ภายนอกให้เชื่อถือเฉพาะ Supabase ของ environment นั้น ปิดการ grant ทุกตารางอัตโนมัติ ใช้ role authenticated และตรวจว่า auth.uid() คืน UUID จาก sub ของผู้ใช้เดิมได้
- ตรวจ [Supabase Signing Keys](https://supabase.com/docs/guides/auth/signing-keys) ต้องมี public key สำหรับตรวจ access token ผ่าน JWKS เช่น ES256 หากมีเพียง HS256 ให้หยุดและวางแผนหมุนกุญแจแยกต่างหาก ห้ามวาง signing secret ในแอป
- ตรวจ issuer, audience และ JWKS ให้ตรงกับ JWT จริง ตัวอย่างทั่วไปใช้ issuer `https://<project>.supabase.co/auth/v1`, audience `authenticated` และ JWKS `https://<project>.supabase.co/auth/v1/.well-known/jwks.json` ทดสอบว่าผู้ใช้ต่างโปรเจกต์หรือ token หมดอายุถูกปฏิเสธ
- ใช้ psql, Python 3.10+, uv และ PostgreSQL รุ่นที่รองรับ binary COPY ตรงกัน ตั้ง libpq service ใน ~/.pg_service.conf ชื่อ mv_source และ mv_neon โดยใช้ host ตรง, dbname, user และ TLS แบบ verify-full พร้อม CA ของผู้ให้บริการ เก็บรหัสผ่านใน ~/.pgpass สิทธิ์ 0600 อย่าใส่รหัสผ่าน, URL สำหรับต่อ Postgres หรือ service role key ใน dart-define

## 2. สร้าง schema ปลายทางครั้งเดียว

รันจากราก repo ด้วยเจ้าของฐานปลายทาง ตรวจว่า service ชี้ไปที่ Neon ที่ต้องการก่อน

```sh
export MV_SOURCE=mv_source MV_TARGET=mv_neon
PGSERVICE="$MV_TARGET" psql -X -c '\conninfo'
set -o pipefail
python3 tool/neon/migration/bootstrap.py | PGSERVICE="$MV_TARGET" psql -X -v ON_ERROR_STOP=1
```

[bootstrap.py](../tool/neon/migration/bootstrap.py) ประกอบ SQL จาก migration เดิมจนถึง 20261208120000 ใน transaction เดียว ข้ามส่วน Storage และ has_password เปลี่ยน FK ของ auth.users ไปยัง mv_private.users ที่เก็บ UUID จาก token เท่านั้น คง RLS, trigger และ RPC การเงินไว้ เมื่อมี migration ใหม่ต้องตรวจและอัปเดตสคริปต์ก่อนใช้กับฐานใหม่ สคริปต์นี้ไม่ใช่ incremental upgrade และไม่ต้องรัน supabase db push กับ Neon

## 3. ทดลองนำเข้าและตรวจข้อมูล

คำสั่งต่อไปนี้อ่านข้อมูลจริงจาก service ที่เลือก ใช้ต้นทางและปลายทางสำหรับทดสอบก่อนเสมอ ฐานต้นทางต้องอ่านข้อมูลครบทุกผู้ใช้ได้ ปลายทางต้องว่างและไม่มีผู้ใช้งานระหว่างนำเข้า

```sh
uv run tool/neon/migration/transfer.py
```

[transfer.py](../tool/neon/migration/transfer.py) อ่าน snapshot เดียวแบบ read-only คัดลอก 16 ตารางด้วย binary COPY ผ่านหน่วยความจำ ตรวจชื่อและชนิดคอลัมน์ รวมทั้ง SHA-256 ของแถวที่เรียงตาม ID ทั้งสองฝั่ง ไม่ส่งออกไฟล์ข้อมูล ไม่ย้ายรหัสผ่านและรูปภาพ ปิด user triggers เฉพาะตอนนำเข้าเพื่อไม่ให้ยอดเงินเปลี่ยนซ้ำ ยังตรวจ foreign keys อยู่ โหมดปกติล็อกตารางปลายทางและเขียนชั่วคราวแล้ว rollback จึงใช้ทรัพยากรและโควตารับส่งข้อมูลด้วย

ก่อนบันทึกจริงให้สำรองฐานเดิม ทดสอบกู้คืน ปิดทางเขียนของ client เดิมทุกเวอร์ชันรวมถึงงานเบื้องหลัง และหยุดการลบบัญชีชั่วคราว ตรวจว่าไม่มีคำขอเขียนค้าง จากนั้นรันกับคู่ service ที่ยืนยันแล้ว

```sh
uv run tool/neon/migration/transfer.py --apply
```

ต้องเห็น 16 ตาราง verified และ Committed ถ้าพบ schema ต่างกัน, ข้อมูลปลายทางเดิม หรือ checksum ไม่ตรง ให้ตรวจสาเหตุ ห้ามล้างฐานเพื่อบังคับรันซ้ำ ตรวจยอดบัญชี เงินสดพอร์ต ต้นทุน จำนวนธุรกรรม และเวลาในรายการล่าสุดจากผู้ใช้ทดสอบอีกครั้ง

## 4. ตั้งค่าแอปและการลบบัญชี

คัดลอก [config/neon.example.json](../config/neon.example.json) เป็น config/neon.json ที่ Git ไม่ติดตาม ใส่ HTTPS Data API URL ที่คัดลอกจาก Neon รวมชื่อฐานและ /rest/v1 ตามที่ console ให้มา ปัจจุบันรองรับ host รูปแบบ ep-….apirest.….neon.tech เท่านั้น ใช้ config/dev.json เดิมของ environment เดียวกันสำหรับ Supabase Auth และ Google

```sh
flutter run --dart-define-from-file=config/dev.json --dart-define-from-file=config/neon.json
```

ก่อนเปิดให้ผู้ใช้ใช้งาน ต้องตั้งค่า NEON_DATA_API_URL ฝั่ง Supabase Edge Functions ให้ตรงกับแอป และ deploy ทั้งสอง entrypoints บนโปรเจกต์ที่ถูกต้อง ตัวอย่างเมื่อ export URL สาธารณะไว้ใน shell แล้ว

```sh
supabase secrets set NEON_DATA_API_URL="${NEON_DATA_API_URL:?missing endpoint}" --project-ref "${PROJECT_REF:?missing ref}"
supabase functions deploy delete-account --project-ref "$PROJECT_REF"
supabase functions deploy delete-account-neon --project-ref "$PROJECT_REF"
```

ตรวจการรองรับ JWT signing key ของ gateway ก่อน deploy ทั้งสองฟังก์ชันตรวจตัวตนกับ Supabase Auth เองด้วย เมื่อมีค่า Neon ฝั่ง server การลบบัญชีผ่าน client เก่าจะลบข้อมูล Neon ด้วย ฝั่ง Neon build ปฏิเสธการลบเมื่อ URL ไม่ตรงกัน RPC remove_neon_profile ลบเฉพาะ UUID ใน JWT และเก็บ UUID ที่ลบไว้ใน mv_private.deleted เพื่อป้องกัน token ที่ยังไม่หมดอายุสร้างข้อมูลใหม่ การลบข้ามสองระบบไม่เป็น transaction เดียว หากลบไฟล์หรือ Auth ล้มเหลวหลัง Neon สำเร็จ ให้ลองลบซ้ำและตรวจทั้งสองระบบ การลบผู้ใช้ตรงจาก Auth dashboard ข้ามขั้นตอนนี้

## 5. เปิดใช้และย้อนกลับ

1. ตรวจใน sandbox ด้วยสองบัญชี ทั้งการอ่านข้ามเจ้าของ การบันทึกรายรับรายจ่าย โอนเข้าพอร์ต ซื้อขายหุ้น อัปโหลดรูป ต่อ session และลบบัญชีทดสอบ ตรวจ Network ว่า REST การเงินไป Neon และ has_password ยังไป Supabase
2. ทดสอบเปิดหลัง idle ทั้งบนเว็บและแอป วัดแยกเวลา auth/user และ Data API แล้วเปรียบเทียบกับระบบเดิม
3. เมื่อสลับจริงให้บล็อกการเขียนลงตารางการเงินเดิมตลอดช่วงเปลี่ยนผ่าน บังคับอัปเดต client เก่า เก็บสำรองตามระยะเวลาที่กำหนด
4. หากยังไม่มีการเขียนใหม่บน Neon สามารถกลับไปใช้ build เดิมได้หลังตรวจว่าสองฐานยังตรงกัน ถ้ามีรายการใหม่ ให้หยุดเขียนทั้งสองฝั่งและกระทบยอดก่อนสลับกลับ เครื่องมือนี้รองรับการย้ายไปฐาน Neon ว่างทางเดียว ไม่มี reverse sync

## ตรวจในเครื่อง

```sh
bash tool/neon/test_local.sh
deno check supabase/functions/delete-account/index.ts supabase/functions/delete-account-neon/index.ts
deno test tool/neon/delete_test.ts
./tool/verify.sh
```

การทดสอบ PostgreSQL ใช้ฐานชั่วคราวและจำลอง auth.uid() การทดสอบ HTTP ใช้ mock จึงยังต้องตรวจ JWT และ API จริงก่อน release
