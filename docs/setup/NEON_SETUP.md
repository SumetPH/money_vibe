# ลอง Money Vibe บน Neon

บน branch `neon` ให้ใช้ **บัญชีทดสอบใหม่** แอปใช้ Neon Auth สำหรับล็อกอิน และ Neon Data API สำหรับข้อมูลการเงิน ไม่อ่านผู้ใช้ รหัสผ่าน หรือรายการเดิมจาก Supabase รุ่นเดิมสำหรับเปรียบเทียบอยู่บน `main`

## ถ้ามี config/neon.json ในเครื่องแล้ว

เปิด Terminal ที่โฟลเดอร์หลักของโปรเจกต์ เลือกคำสั่งตามอุปกรณ์ หรือเลือก **Neon Web** หรือ **Neon App** ใน VS Code

```sh
flutter pub get
```

**เว็บ**

```sh
flutter run -d chrome --web-port=7358 --dart-define-from-file=config/neon.json
```

**Android หรือ iOS**

```sh
flutter run --flavor dev --dart-define-from-file=config/neon.json
```

1. กดสมัครสมาชิก ใช้อีเมลทดสอบกับรหัสผ่านใหม่อย่างน้อย 8 ตัวอักษร ห้ามใช้รหัสผ่านบัญชีจริง
2. สร้างบัญชีเงินสดชื่อ “ทดสอบ Neon” และบันทึกค่าใช้จ่ายจำลอง 1 รายการ
3. ปิดแล้วเปิดใหม่ ตรวจว่ารายการยังอยู่ ลองอีกครั้งหลังทิ้งไว้ 20 นาที และข้ามคืน ถ้าเจอ Pending ให้จดว่าเกิดกับ `get-session`, `token` หรือคำขอใต้ `rest/v1`
4. หากจะเทียบกับรุ่นเดิม ให้ใช้เบราว์เซอร์และเครือข่ายเดียวกัน แยกพอร์ตของทั้งสองรุ่น เปิดด้วยปริมาณข้อมูลใกล้กัน และวัดจากเปิดหน้าจนเห็นยอดเงิน

**โปรเจกต์ชั่วคราวมีอายุจำกัด** ข้อมูลจะหายเมื่อโปรเจกต์หมดอายุ ใช้เฉพาะข้อมูลจำลอง อย่านำเข้าประวัติการเงินจริง ถ้าไม่มีปุ่ม Google หรืออัปโหลดรูปไม่ได้ ดูหัวข้อบริการเสริมด้านล่าง

## ถ้าอยากเก็บโปรเจกต์ทดลองไว้ใช้ต่อ

ถ้าสร้างด้วย `neonctl claim create` ให้เปิด Terminal ในโฟลเดอร์ที่สร้างโปรเจกต์ไว้ ซึ่งมีไฟล์ `.neon` แล้วรันก่อนหมดอายุ

```sh
npx --yes neonctl@9.15.5 claim accept
```

ลงชื่อเข้าใช้ Neon ในหน้าที่เปิดขึ้น ตรวจชื่อโปรเจกต์และเลือกบัญชีที่ใช้แผน Free แล้วตรวจว่าโปรเจกต์ปรากฏใน Console เก็บไฟล์ `.env.local` เป็นความลับ ห้ามคัดลอก connection string ลงในแอป

## ถ้าต้องเตรียมฐานใหม่

1. ใน Neon สร้างโปรเจกต์ Free แยกสำหรับทดสอบ เปิด [Managed Better Auth](https://neon.com/docs/auth/overview) แบบอีเมลและรหัสผ่าน และ [Data API](https://neon.com/docs/data-api/get-started) ให้ใช้ Auth ของ branch เดียวกัน อนุญาต origin ของเว็บที่จะใช้ เช่น `http://localhost:7358`
2. ใช้ฐานว่างที่มี `auth.uid()` และ `neon_auth."user"` แล้ว เตรียม Python 3.10+ กับ psql ตั้งค่า PostgreSQL service ใน `~/.pg_service.conf` ด้วยค่าจากหน้า Connect เลือก host แบบ direct ตั้ง TLS ให้ตรวจใบรับรองได้ เก็บรหัสผ่านใน `~/.pgpass` สิทธิ์ 0600 หรือให้ psql ถาม
3. ตรวจปลายทางก่อนสร้างตาราง ตัวอย่างนี้ใช้ชื่อ service ว่า `mv_neon_dev`

```ini
[mv_neon_dev]
host=<direct-host>
dbname=<database>
user=<owner>
sslmode=verify-full
sslrootcert=<absolute-path-to-trusted-ca-file>
```

```sh
export MV_TARGET=mv_neon_dev
PGSERVICE="$MV_TARGET" psql -X -c '\conninfo'
```

4. เมื่อยืนยันว่าเป็นฐานทดสอบว่างแล้ว ให้รันทั้งสองขั้นตามลำดับ **หยุดทันทีหากเกิดข้อผิดพลาด** คำสั่งแรกสร้างตาราง สิทธิ์แยกผู้ใช้และฟังก์ชันการเงิน คำสั่งที่สองผูกข้อมูลกับ UUID ใน Neon Auth เพื่อให้ข้อมูลถูกลบตามเจ้าของบัญชี

```sh
set -o pipefail
python3 tool/neon/migration/bootstrap.py | PGSERVICE="${MV_TARGET:?missing target}" psql -X -v ON_ERROR_STOP=1
PGSERVICE="${MV_TARGET:?missing target}" psql -X -v ON_ERROR_STOP=1 -f tool/neon/migration/standalone.sql
```

5. ตรวจว่าได้ `COMMIT` ทั้งสองครั้ง แล้ว refresh schema ใน Neon Data API สคริปต์อ่านไฟล์ SQL เดิมใน repo เท่านั้น ไม่เชื่อมต่อ Supabase ถ้ามีตารางแล้ว อย่าล้างฐานเพื่อรันซ้ำ
6. คัดลอก [ไฟล์ตัวอย่าง](../../config/neon.example.json) เพียงครั้งแรก แล้วแก้ URL ให้ตรงกับโปรเจกต์ของคุณ

```sh
cp -n config/neon.example.json config/neon.json
```

| ค่าใน config/neon.json | คัดลอกจากไหน |
|---|---|
| `NEON_AUTH_BASE_URL` | หน้า Auth ใช้ URL ที่มี `.neonauth.` ลงท้ายด้วย `/auth` |
| `NEON_DATA_API_URL` | หน้า Data API ใช้ URL ที่มี `.apirest.` ลงท้ายด้วย `/rest/v1` |
| `NEON_FUNCTION_URL` | เว้นว่างได้ ถ้าเปิดบริการเสริมให้ใส่ URL ของฟังก์ชันที่ deploy แล้ว |
| `NEON_GOOGLE_ENABLED` | ใช้ `false` จนกว่าจะตั้ง Google OAuth เสร็จ |

ไฟล์สำหรับ Flutter ใส่ได้เฉพาะข้อมูลสาธารณะ ห้ามใส่รหัสผ่าน, PostgreSQL connection string, private key, AWS credentials หรือ JWT เมื่อแก้ค่าแล้วให้หยุดและรันแอปใหม่

## บริการเสริม

โปรเจกต์ชั่วคราวที่ยังไม่ได้ผูกกับบัญชี Neon รองรับฐานข้อมูลและล็อกอิน แต่ยัง deploy Functions หรือเปิด Object Storage ไม่ได้

- **Google** ต้องตั้ง [OAuth ใน Neon Auth](https://neon.com/docs/auth/overview) รวมถึง trusted origins และ Google client IDs ในแอป ก่อนเปิด `NEON_GOOGLE_ENABLED` มือถือต้องตั้งค่า native Google Sign-In ด้วย
- **อีเมลยืนยันและรีเซ็ตรหัสผ่าน** ต้องมีผู้ให้บริการส่งอีเมลและเปิดใช้ flow แบบ OTP ในโปรเจกต์ ตรวจการรับรหัสจริงก่อนใช้นอกการทดลอง
- **รูปและราคาหุ้น Yahoo บนเว็บ** หลังผูกโปรเจกต์กับบัญชี Neon ให้เปิด Object Storage สร้าง bucket ส่วนตัว และ deploy [ฟังก์ชัน](../../neon/functions/index.mjs) ไปยัง branch เดียวกับฐานข้อมูล ให้ CLI เลือกโปรเจกต์และ branch ที่ถูกต้องก่อนรัน

```sh
cd neon/functions
npm ci
npm test
neon functions deploy money-vibe --src index.mjs --env MV_BUCKET=money-vibe
neon functions get money-vibe
```

ใส่ `invocation_url` ที่ได้ใน `NEON_FUNCTION_URL` แล้ว build ใหม่ ฟังก์ชันใช้กุญแจจาก Neon ฝั่งเซิร์ฟเวอร์ รูปที่อัปโหลดเปิดได้โดยผู้ที่มีลิงก์ ใช้เฉพาะรูปไอคอนและโลโก้ การลบบัญชีเมื่อตั้งฟังก์ชันแล้วจะลบรูปก่อนส่งคำขอลบตัวตน จึงควรทดสอบกับผู้ใช้จำลองเท่านั้น

## ถ้าเปิดแอปไม่ได้

| อาการ | ตรวจอะไร |
|---|---|
| เห็นหน้าตั้งค่า | ใช้ config/neon.json เพียงไฟล์เดียว ตรวจ URL ทั้งสองว่าชี้ branch และฐานเดียวกัน |
| ล็อกอินแล้วกลับมาหน้าเดิม | ตรวจว่าอนุญาตคุกกี้และ origin ของเว็บ และโปรเจกต์ยังไม่หมดอายุ |
| ล็อกอินได้แต่ไม่เห็นข้อมูลเดิม | บัญชี Neon แยกจาก Supabase แม้ใช้อีเมลเดียวกัน |
| ได้ 401 หรือ 403 | ตรวจ token, การเชื่อม Auth กับ Data API และสิทธิ์ของ role authenticated |
| บันทึกแล้ว timeout | ตรวจรายการก่อนกดซ้ำ เพราะเซิร์ฟเวอร์อาจบันทึกแล้ว |

แอปรอคำขอ Auth ครั้งละไม่เกิน 10 วินาที และจำกัดคำขอข้อมูลรวมเวลารอ token ไว้ 20 วินาที เมื่อ token ใกล้หมดอายุ คำขอพร้อมกันจะรอการต่ออายุครั้งเดียว ถ้าเซสชันหมดอายุ ต้องเข้าสู่ระบบใหม่

ดู [การวัด API ด้วยตารางจำลองแยก](../neon.md) หรือ [ข้อจำกัดการนำข้อมูลเก่ามาใช้](../neon-migration.md)
