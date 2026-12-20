# ตั้งค่าบัญชีผู้ใช้และ Google Sign-In

## 1. เตรียม Neon Auth
ทำตาม [คู่มือ Neon](NEON_SETUP.md) เปิด Google provider เฉพาะเมื่อพร้อมใช้ ตั้ง trusted origins ให้ตรงกับเว็บ

## 2. เตรียม Google Cloud

1. เปิด Google Auth Platform ของ project สำหรับ env นั้น กรอก Branding และ Audience; ระหว่าง Testing เพิ่มอีเมลที่จะทดสอบเป็น Test users
2. ใช้ scopes `openid`, `email`, `profile` ไม่ต้องขอสิทธิ์ Gmail หรือ Drive
3. สร้าง OAuth client แบบ Web application แยกตาม environment
4. ใช้ callback URI จาก Google provider ใน Neon Auth เป็น Authorized redirect URI
5. ใส่ Client Secret เฉพาะใน Neon Auth

### เชื่อม Google จากหน้าตั้งค่าบนเว็บ

ใน Google Cloud เลือก Web client เดียวกับที่ตั้งใน Neon และ `GOOGLE_WEB_CLIENT_ID` เพิ่ม `http://localhost` และ `http://localhost:7358` ใน **Authorized JavaScript origins** หากใช้ Dev Web ให้เพิ่ม `http://localhost:8080` ด้วย สำหรับเว็บจริงให้เพิ่ม HTTPS origin ที่เปิดแอป เก็บ Authorized redirect URI ของ Neon ไว้สำหรับหน้า Login

เข้าสู่ระบบด้วยอีเมลเดิม เปิด ตั้งค่า → ช่องทางเข้าสู่ระบบ → เชื่อม Google แล้วใช้ปุ่ม Google ในแผ่นด้านล่าง เลือกอีเมลเดียวกัน แอปส่ง ID token ให้ Neon ตรวจและโหลดรายการช่องทางอีกครั้ง ถ้าปิดหน้าต่างเลือกบัญชี สามารถกดยกเลิกได้ ตรวจสอบว่า UUID และข้อมูลเดิมยังอยู่ก่อนออกจากระบบเพื่อทดลองเข้าสู่ระบบด้วย Google

## 3. Android

1. สร้าง OAuth client แบบ Android โดยใช้ package name ของ flavor:
   - dev: `app.sumetph.moneyvibe.dev`
   - prod: `app.sumetph.moneyvibe`
2. ใช้ `cd android` แล้ว `./gradlew signingReport` (Windows ใช้ `gradlew.bat signingReport`) เพื่อดู SHA-1 ของแต่ละ variant
3. ลงทะเบียนแต่ละคู่ package/SHA-1 ที่ใช้งานจริง รวม debug และ release ของทั้งสอง flavor หากส่งผ่าน Play Store ให้เพิ่ม SHA-1 ของ App signing certificate จาก Play Console ด้วย
4. แอปส่ง Web Client ID เป็น `serverClientId` ให้ `google_sign_in` จึงไม่ต้องเพิ่ม Android Client ID ลง Dart config และไม่ต้องแก้ Android manifest

## 4. iOS

การเข้าสู่ระบบบน iOS เปิดหน้าล็อกอินของระบบผ่าน Neon Auth แล้วรับผลที่ `http://127.0.0.1` บนพอร์ตชั่วคราวเฉพาะในเครื่อง ตรวจว่า Neon Auth ของ branch อนุญาต loopback หากพบ `INVALID_ORIGIN` หรือ `INVALID_CALLBACKURL` ใน Google Cloud ให้คง Authorized redirect URI ของ Neon ไว้ แอปใช้ iOS client สำหรับการเชื่อม Google จากหน้าตั้งค่า

1. สร้าง OAuth client แบบ iOS สองตัว โดยใช้ bundle ID `app.sumetph.moneyvibe.dev` และ `app.sumetph.moneyvibe`
2. ใส่ iOS Client ID ของ env นั้นใน `GOOGLE_IOS_CLIENT_ID`
3. คัดลอก `ios/Flutter/GoogleAuth.example.xcconfig` เป็น `ios/Flutter/GoogleAuth.xcconfig` แล้วกรอก:

   ```xcconfig
   GOOGLE_REVERSED_CLIENT_ID_DEV = com.googleusercontent.apps.<dev-ios-client-id-prefix>
   GOOGLE_REVERSED_CLIENT_ID_PROD = com.googleusercontent.apps.<prod-ios-client-id-prefix>
   ```

   ตัวอย่างเช่น Client ID `123-abc.apps.googleusercontent.com` จะกลับเป็น `com.googleusercontent.apps.123-abc` ใช้ค่าจริงจาก iOS client ของ Google
4. Debug/Release xcconfig รวมไฟล์นี้ไว้แล้ว และ Runner build settings เลือกค่าตาม flavor ผ่าน `GOOGLE_REVERSED_CLIENT_ID`; Info.plist นำไปใช้เป็น URL scheme ไฟล์ค่าจริงถูก gitignore; ใน CI ให้สร้างไฟล์นี้ก่อน build
5. แอปส่ง `clientId` และ `serverClientId` ผ่าน Dart จึงไม่ต้องเพิ่ม GIDClientID/GIDServerClientID ใน plist อีก

เมื่อเปิด Google ขั้นตอน build ของ Runner จะตรวจว่า `GOOGLE_IOS_CLIENT_ID` ใน Dart ตรงกับ URL scheme ของ flavor ที่เลือก หาก build หยุด ให้ตรวจ `config/neon.json` คู่กับ `GOOGLE_REVERSED_CLIENT_ID_DEV` หรือ `config/neon.prod.json` คู่กับ `GOOGLE_REVERSED_CLIENT_ID_PROD` ให้ตรงกับ iOS client ของ bundle ID นั้น แล้วสร้าง IPA ใหม่

เมื่อยังไม่ตั้งค่า Google ไฟล์ build ใช้ URL scheme สำรอง `moneyvibe-google-disabled-dev` / `moneyvibe-google-disabled-prod` เพื่อไม่ให้ plist มี scheme ว่าง ค่านี้ใช้ login ไม่ได้ ให้แทนที่ด้วย reversed client ID จริงก่อนเปิด Google ใน config

## 5. เปิดใช้งาน
กำหนด `GOOGLE_WEB_CLIENT_ID` และค่า iOS ตามแพลตฟอร์มในไฟล์ config ของ environment จากนั้นตั้ง `NEON_GOOGLE_ENABLED` เป็น `true` แล้ว build ใหม่

## 6. ตรวจด้วยบัญชี dev
ตรวจการเข้าสู่ระบบ การยกเลิก การเชื่อมและยกเลิกการเชื่อมบัญชี ตรวจ UUID และรายการการเงินก่อนและหลังเชื่อม

## เอกสารอ้างอิง

- [Flutter: google_sign_in](https://pub.dev/packages/google_sign_in)
- [Flutter: iOS URL scheme](https://pub.dev/packages/google_sign_in_ios)
