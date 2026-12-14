# Supabase Setup Guide

คู่มือการตั้งค่า Supabase สำหรับ Money Flutter App (พร้อม Authentication)

---

## ขั้นตอนที่ 1: สร้างโปรเจค Supabase

1. ไปที่ [https://supabase.com](https://supabase.com) และสร้างบัญชี (ถ้ายังไม่มี)
2. คลิก "New Project"
3. ตั้งชื่อโปรเจค (เช่น `money-flutter`)
4. ตั้งรหัสผ่านสำหรับ database (จดไว้ให้ดี)
5. เลือก Region ที่ใกล้ที่สุด (เช่น Singapore สำหรับประเทศไทย)
6. รอสักครู่ให้โปรเจคสร้างเสร็จ

---

## ขั้นตอนที่ 2: ตั้งค่า Authentication

1. ไปที่ **Authentication** ใน Supabase Dashboard
2. คลิก **Providers** จาก sidebar
3. เปิดใช้งาน **Email** provider:
   - ✅ Enable Sign up
   - ✅ Confirm email (ต้องเปิด ก่อนใช้ automatic identity linking กับ Google)
   - ✅ Secure email change
   - ✅ Secure password change
   - ตั้ง Email templates **Confirm signup**, **Reset Password** และ **Reauthentication** ให้แสดง `{{ .Token }}` เช่น `<p>รหัสยืนยันของคุณ: {{ .Token }}</p>` แอปให้กรอกรหัสในฟอร์ม ไม่ใช้ลิงก์อีเมลสำหรับขั้นตอนเหล่านี้
   - Secure password change อาจขอยืนยันตัวตนซ้ำเมื่อ session ไม่ใหม่ แอปส่งรหัสด้วย `reauthenticate()` และรับ nonce ในฟอร์มตั้งรหัสผ่าน
4. ตั้งค่า **Site URL**:
   - ไปที่ **URL Configuration**
   - Site URL: origin ของเว็บที่ใช้จริง เช่น `http://localhost:3000` สำหรับ dev หรือโดเมน production
   - เพิ่ม origins เหล่านี้ใน Redirect URLs ด้วย Google บนเว็บ redirect กลับ origin ปัจจุบัน ส่วน Android/iOS ใช้ native ID token
5. หากเปิด Google ให้ทำตาม [GOOGLE_AUTH_SETUP.md](GOOGLE_AUTH_SETUP.md) รวม Allow manual linking, Client IDs ของแต่ละ env และ iOS URL scheme

---

## ขั้นตอนที่ 3: สร้าง Tables

1. ติดตั้ง [Supabase CLI](https://supabase.com/docs/guides/cli) แล้ว login: `supabase login`
2. ผูกโปรเจค: `supabase link --project-ref <project-ref>`
3. รัน migration ทั้งหมดใน `supabase/migrations/`: `supabase db push`

### Tables ที่สร้าง:
- `accounts` - บัญชีเงิน (มี user_id)
- `categories` - หมวดหมู่รายรับ/รายจ่าย (มี user_id)
- `transactions` - ธุรกรรมการเงิน (มี user_id)
- `portfolio_holdings` - ข้อมูลการถือหุ้น (มี user_id)
- `budgets` - งบประมาณ (มี user_id)
- `recurring_transactions` - ธุรกรรมที่เกิดซ้ำ (มี user_id)
- `recurring_occurrences` - การเกิดของธุรกรรมที่ซ้ำ (มี user_id)

### Storage สำหรับโลโก้หุ้น
ถ้าต้องการ cache โลโก้หุ้นไว้ใน Supabase Storage:

1. bucket `stock-logos` และ policy ถูกสร้างจาก migration แล้วตอน `supabase db push`
2. Deploy Edge Function: `supabase functions deploy mirror-stock-logo`
3. Deploy function พร้อม environment variables มาตรฐานของ Supabase Functions (`SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`)

หลังจาก deploy แล้ว แอปจะ mirror โลโก้จาก Finnhub มาเก็บใน `stock-logos/{user_id}/` อัตโนมัติ และใช้ public URL ของ Supabase แทน (function รับเฉพาะผู้ใช้ที่ login แล้ว และดึงได้เฉพาะ host ของ Finnhub)

### Edge Function สำหรับลบบัญชี
> ถ้าใช้ Neon ต้อง [ตั้งค่าฟังก์ชันลบบัญชีทั้งสองตัว](../neon-migration.md#delete-account) เพื่อให้ลบข้อมูลการเงินใน Neon ด้วย

สร้าง Edge Function ชื่อ `delete-account` จากไฟล์ `supabase/functions/delete-account/index.ts` (ใช้ env ชุดเดียวกัน) แอปเรียกใช้จากเมนู ตั้งค่า → ลบบัญชี

### ความปลอดภัย:
- **RLS (Row Level Security)** เปิดใช้งานทุก table
- Policy: `Users can only access their own data`
- แต่ละ user จะเห็นเฉพาะข้อมูลของตัวเองเท่านั้น

---

## ขั้นตอนที่ 4: หา API Credentials

1. ไปที่ **Project Settings** (เฟืองมุมขวาบน)
2. เลือก **API** จาก sidebar
3. คัดลอกค่าต่อไปนี้:

### ข้อมูลที่ต้องใช้:
- **URL**: `https://your-project-id.supabase.co`
- **anon public**: `eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...`

---

## ขั้นตอนที่ 5: ตั้งค่า Build Config

แอปไม่ให้ผู้ใช้กรอก Supabase URL/Key ในหน้า UI แล้ว ค่า Supabase ต้องมากับ build เท่านั้น

1. สร้างไฟล์ config จากตัวอย่าง:
   ```bash
   cp config/dev.example.json config/dev.json
   cp config/prod.example.json config/prod.json
   ```
2. ใส่ค่าต่อไปนี้ในแต่ละไฟล์:
   - `APP_ENV`: `dev` หรือ `prod`
   - `SUPABASE_URL`: URL ของ project นั้น
   - `SUPABASE_ANON_KEY`: anon/public key เท่านั้น
3. ห้ามใส่ `service_role` หรือ `SUPABASE_SERVICE_ROLE_KEY` ใน config ของแอป เพราะ key นั้นมีสิทธิ์สูงและต้องอยู่ฝั่ง server เท่านั้น
4. รันหรือ build ด้วย config:
   ```bash
   flutter run --flavor dev --dart-define-from-file=config/dev.json
   ./scripts/build_android.sh prod
   ./scripts/build_web.sh prod
   ```
5. เปิดแอปแล้วเข้าสู่ระบบหรือสมัครสมาชิกได้ทันที

---

## ขั้นตอนที่ 6: สมัครสมาชิก / เข้าสู่ระบบ

1. ที่หน้า **Login**:
   - ถ้ามีบัญชีแล้ว: กรอก Email และ Password แล้วกด **"เข้าสู่ระบบ"**
   - ถ้ายังไม่มีบัญชี: กด **"ยังไม่มีบัญชี? สมัครสมาชิก"** แล้วกรอกข้อมูล

2. หลังจาก login สำเร็จ:
   - จะเข้าสู่หน้าหลักของแอพ
   - ข้อมูลทั้งหมดจะถูกแยกตาม user

---

## การทำงานของระบบ Authentication

### Flow การใช้งาน:
```
1. เปิดแอพ
   ↓
2. ตรวจสอบ Build Configuration
   ├─ Config ไม่ถูกต้อง → แสดงหน้าแจ้งปัญหา build config
   └─ Config ถูกต้อง → ตรวจสอบ Login
                    ├─ Logged in → เข้าหน้าหลัก
                    └─ Not logged in → แสดงหน้า Login
```

---

## หมายเหตุด้านความปลอดภัย

- ✅ ใช้ **Email/Password Authentication**
- ✅ **RLS Policies** แยกข้อมูลต่อ user
- ✅ ข้อมูลถูกเข้ารหัสใน transit (HTTPS)
- ✅ รหัสผ่านถูก hash ก่อนเก็บ (Supabase จัดการให้)
- ✅ Production config ต้องใช้ HTTPS
- ✅ แอปและ build scripts ปฏิเสธ key ที่ดูเป็น service role key
- ✅ ไฟล์ `config/*.json` ถูก ignore จาก git และ commit ได้เฉพาะ `*.example.json`

---

## DateTime Handling

- **Supabase**: เก็บเป็น `timestamp without time zone` (เวลา local โดยตรง)
- ไม่มีการแปลง timezone เก็บเวลาตามเครื่องผู้ใช้เลย
- Logic การคำนวณและแสดงผลใช้ DateTime ท้องถิ่น

---

*Last updated: 2026-06-20*
