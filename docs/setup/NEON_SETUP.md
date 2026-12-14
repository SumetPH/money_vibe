# เปิด Money Vibe ด้วย Neon

**ใช้บัญชี Supabase เดิมล็อกอินได้** เมื่อเปิดแอปด้วย Neon รายการเงินจะมาจากฐาน Neon ที่เลือก ถ้าฐานยังว่าง คุณจะเห็นบัญชีและธุรกรรมว่าง แม้ใน Supabase จะมีข้อมูลอยู่ก็ตาม

| ต้องการทำอะไร | เริ่มตรงไหน |
|---|---|
| ลองแอปกับฐาน Neon ว่าง | ทำตามหน้านี้ ใช้โปรเจกต์ dev ตลอดทั้งคู่มือ |
| มีฐานที่ทีมเตรียมไว้แล้ว | ข้ามไป [ตั้งค่า Flutter](#flutter) |
| คัดลอกข้อมูลเดิมจาก Supabase | อ่าน [คู่มือย้ายข้อมูล](../neon-migration.md) ก่อนสร้างรายการใด ๆ ใน Neon |
| วัดว่า API ช้าหลังไม่ได้ใช้งานหรือไม่ | ใช้ [ชุดทดสอบความเร็ว](../neon.md) ในฐานแยก |

Neon เก็บข้อมูลการเงินทั้งหมด รวมถึงประวัติซื้อขายหุ้นและเวลาซิงค์ ส่วน Supabase ยังดูแลการล็อกอิน รูปภาพ และฟังก์ชันฝั่งเซิร์ฟเวอร์ จึงต้องมีทั้งสองโปรเจกต์

## 1. เตรียม Supabase และ Neon ให้รู้จักผู้ใช้คนเดียวกัน

ถ้าเปิด Money Vibe ด้วย `config/dev.json` ได้อยู่แล้ว ให้ใช้ Supabase โปรเจกต์นั้นต่อ ถ้ายังไม่มี ให้ทำตาม [คู่มือตั้งค่า Supabase](SUPABASE_SETUP.md) ก่อน

1. สร้างฐานว่างใน Neon สำหรับ dev แล้วเปิด [Data API](https://neon.com/docs/data-api/get-started) ปิดตัวเลือกที่ให้สิทธิ์ทุกตารางใน `public` อัตโนมัติ
2. ดู [Signing Keys ของ Supabase](https://supabase.com/docs/guides/auth/signing-keys) ตรวจว่า token ที่ใช้อยู่ลงนามด้วยกุญแจที่มี public key เช่น ES256 ถ้ายังใช้ HS256 อย่างเดียว ให้หยุดก่อนและวางแผนเปลี่ยนกุญแจแยกต่างหาก
3. ตั้งให้ Neon ตรวจ token จาก Supabase dev เท่านั้น ใช้ค่าด้านล่างเทียบกับ token ของโปรเจกต์ โดยแทน `<ref>` ด้วย Project Reference ของ Supabase

| ค่า | ตัวอย่าง | ใช้ทำอะไร |
|---|---|---|
| Issuer | `https://<ref>.supabase.co/auth/v1` | ระบุว่าใครออก token |
| JWKS URL | `https://<ref>.supabase.co/auth/v1/.well-known/jwks.json` | ให้ Neon อ่านกุญแจสาธารณะสำหรับตรวจลายเซ็น |
| Audience | `authenticated` | ตรวจว่า token ออกให้ผู้ใช้ที่ล็อกอิน |
| User ID | ค่า `sub` ใน token | ต้องตรงกับ UUID เดิมที่แอปใช้แยกข้อมูลของแต่ละคน |

<a id="database"></a>
## 2. สร้างตารางใน Neon ครั้งเดียว

ใช้ Terminal จากโฟลเดอร์หลักของโปรเจกต์ ต้องมี Python 3.10 ขึ้นไปและ `psql` ในเครื่อง

**Neon ให้ข้อมูลเชื่อมต่อสองแบบ** ใช้รายละเอียด PostgreSQL ในขั้นนี้ เก็บ URL ที่มี `.apirest.` ไว้ใช้กับ Flutter ในขั้นถัดไป

เปิด `~/.pg_service.conf` แล้วเพิ่มชื่อเชื่อมต่อ เช่น `mv_neon_dev` แทนค่าที่อยู่ในวงเล็บด้วยข้อมูลจากหน้า Connect ของ Neon เลือกการเชื่อมต่อโดยตรงและใช้เจ้าของฐานข้อมูล

```ini
[mv_neon_dev]
host=<direct-host>
dbname=<database>
user=<owner>
sslmode=verify-full
sslrootcert=<absolute-path-to-trusted-ca-file>
```

เก็บรหัสผ่านใน `~/.pgpass` ที่ตั้งสิทธิ์ `0600` หรือให้ `psql` ถามตอนเชื่อมต่อ ตรวจชื่อ host และฐานที่แสดงก่อนทำขั้นต่อไป

```sh
export MV_TARGET=mv_neon_dev
PGSERVICE="$MV_TARGET" psql -X -c '\conninfo'
```

เมื่อยืนยันว่าเป็น **ฐาน Neon ว่าง** ให้สร้างตารางด้วยคำสั่งนี้

```sh
set -o pipefail
python3 tool/neon/migration/bootstrap.py | PGSERVICE="${MV_TARGET:?missing target}" psql -X -v ON_ERROR_STOP=1
```

เมื่อสำเร็จจะเห็น `COMMIT` สคริปต์สร้างตาราง สิทธิ์แยกผู้ใช้ และฟังก์ชันคำนวณยอดเงิน ถ้าพบ `Use an empty Neon Data API database` ให้ตรวจว่าฐานถูกตัว เปิด Data API แล้ว มี `auth.uid()` และยังไม่มีตารางใน `public` อย่าลบตารางเดิมเพื่อให้ผ่าน

> **จะย้ายข้อมูลเดิมหรือเปล่า** ถ้าจะย้าย ให้ไป [ทดลองคัดลอกข้อมูล](../neon-migration.md) ตอนนี้ เครื่องมือรับเฉพาะปลายทางที่ยังไม่มีข้อมูล ถ้าแค่ลองแอป ให้ทำขั้นต่อไปได้เลย

<a id="flutter"></a>
## 3. ตั้งค่า Flutter

คัดลอกไฟล์ตัวอย่างครั้งแรก คำสั่งนี้จะไม่เขียนทับไฟล์ที่มีอยู่

```sh
cp -n config/neon.example.json config/neon.json
```

แก้ `config/neon.json` โดยคัดลอก URL เต็มจากหน้า Data API ของฐานที่สร้างไว้ รวมชื่อฐานถ้ามี และส่วนท้าย `/rest/v1`

```json
{
  "DATABASE_BACKEND": "neon",
  "NEON_DATA_API_URL": "https://ep-example.apirest.ap-southeast-1.aws.neon.tech/neondb/rest/v1"
}
```

ไฟล์นี้ใช้คู่กับ `config/dev.json` ซึ่งเก็บค่า Supabase และ Google เดิม **ห้ามใส่รหัสผ่านฐานข้อมูล, URL แบบ `postgres://`, signing secret หรือ service role key ในไฟล์ที่ส่งให้ Flutter**

### เปิดบนเว็บ

```sh
flutter run -d chrome --dart-define-from-file=config/dev.json --dart-define-from-file=config/neon.json
```

### เปิดบน Android หรือ iOS

```sh
flutter run --flavor dev --dart-define-from-file=config/dev.json --dart-define-from-file=config/neon.json
```

เมื่อแก้ config ต้องหยุดแล้วรันแอปใหม่ หากรันด้วย `config/dev.json` อย่างเดียวและไม่มีค่า Neon ในไฟล์นั้น แอปจะใช้ Supabase

## 4. ตรวจว่าแอปเขียนถูกฐาน

ใช้บัญชีทดสอบบน dev สร้างบัญชีเงินสดชื่อ `ทดสอบ Neon` ปิดแล้วเปิดแอปใหม่ จากนั้นรัน SQL ต่อไปนี้ใน **Neon SQL Editor** เพื่อตรวจว่าบันทึกเข้า Neon จริง

```sql
SELECT name, currency FROM public.accounts WHERE name = 'ทดสอบ Neon';
```

ถ้าพบชื่อบัญชีและสกุลเงินที่บันทึกไว้ ให้ลองล็อกอินด้วยผู้ใช้อีกคนในแอป ผู้ใช้คนที่สองต้องไม่เห็นบัญชีนี้ ตรวจด้วยว่า token หมดอายุหรือมาจาก Supabase คนละโปรเจกต์เข้าถึงข้อมูลไม่ได้

| อาการ | ตรวจอะไรก่อน |
|---|---|
| แอปเปิดหน้าตั้งค่า | ตรวจไฟล์ทั้งสองและชื่อ `DATABASE_BACKEND` กับ `NEON_DATA_API_URL` |
| ล็อกอินได้แต่ไม่มีรายการเดิม | ตรวจว่าคัดลอกข้อมูลแล้วหรือยัง และใช้ Supabase โปรเจกต์เดียวกับต้นทางหรือไม่ |
| ได้ 401 หรือ 403 | ตรวจ token, JWKS, สิทธิ์ role `authenticated` และกฎแยกข้อมูลรายคน (RLS) |
| บันทึกแล้วรอเกิน 20 วินาที | เปิดรายการตรวจอีกครั้งก่อนกดซ้ำ เซิร์ฟเวอร์อาจบันทึกสำเร็จแล้ว |

แอปแยกข้อมูลที่เก็บในเครื่องตามปลายทางและผู้ใช้ หาก Neon ล่ม แอปจะไม่เปลี่ยนไปเขียน Supabase เอง

**ก่อนทดสอบลบบัญชีหรือเปิดใช้จริง** ให้ [ตั้งค่าฟังก์ชันลบบัญชี](../neon-migration.md#delete-account) ก่อน การลบบัญชีจะกระทบทั้งสองบริการ
