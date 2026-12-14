# Money Vibe

[![CI](https://github.com/SumetPH/money_vibe/actions/workflows/ci.yml/badge.svg)](https://github.com/SumetPH/money_vibe/actions/workflows/ci.yml)

**ภาษาไทย** | [English](README.en.md)

Money Vibe คือแอป Flutter สำหรับจัดการการเงินส่วนบุคคลที่เน้นความเรียบง่าย แต่ทรงพลัง รองรับการใช้งานแบบ **Online-First (PostgreSQL)** เพื่อให้ข้อมูลซิงค์ตรงกันทุกอุปกรณ์แบบ Real-time พร้อมการจัดการพอร์ตการลงทุนที่ครบวงจร โดยพัฒนาด้วยกระบวนการ **AI + Spec-Driven Development** ที่มีกติกา การตรวจดีไซน์ และชุดทดสอบอัตโนมัติกำกับทุกการเปลี่ยนแปลง

**ใช้งาน Neon** · [เปิดแอปครั้งแรก](docs/setup/NEON_SETUP.md) · [ย้ายข้อมูลเดิม](docs/neon-migration.md) · [วัดความเร็ว API](docs/neon.md)

## ฟีเจอร์หลัก

- **Cloud-First Architecture**: ข้อมูลซิงค์อัตโนมัติข้ามทุกอุปกรณ์ผ่าน Supabase หรือ Neon
- **Financial Tracking**: จัดการบัญชีเงินสด, ธนาคาร, และบัตรเครดิต
- **Smart Transactions**: บันทึกรายรับ-รายจ่าย พร้อมระบบโอนเงินและชำระหนี้สิน
- **Portfolio & Stocks**: ติดตามราคาหุ้นสหรัฐฯ อัตโนมัติ (Finnhub, ใช้ API key ของผู้ใช้) และจัดการพอร์ตการลงทุน (พอร์ตหุ้นไทยกรอกราคาเอง)
- **Recurring Transactions**: ระบบรายการอัตโนมัติที่เกิดซ้ำ (รายวัน, รายสัปดาห์, รายเดือน)
- **Budgeting**: วางแผนงบประมาณตามหมวดหมู่ พร้อมระบบแจ้งเตือนเมื่อใกล้เต็ม
- **Visual Statistics**: กราฟและสรุปภาพรวมการเงินที่สวยงามและเข้าใจง่าย
- **Data Portability**: นำเข้าและส่งออกข้อมูลผ่านไฟล์ CSV
- **Dark Mode Native**: รองรับทั้ง Light และ Dark Mode อย่างสมบูรณ์แบบ
- **Multi-Platform**: รองรับ Android, iOS, Web, macOS, Linux และ Windows

## Tech Stack

- **Framework**: Flutter / Dart (`sdk: ^3.10.0`)
- **State Management**: Provider
- **Architecture**: Repository Pattern (Cloud-First)
- **Database & Auth**: Supabase เป็นค่าเริ่มต้น เลือก Neon Data API สำหรับข้อมูลการเงินได้ โดยยังใช้ Supabase Auth
- **Navigation**: GoRouter
- **Storage**: Shared Preferences (User Preferences), Secure Storage (API keys) & Supabase Storage (Icons/Logos)
- **Charts**: fl_chart
- **Exchange Rate**: Frankfurter (ECB)

## AI + Spec-Driven Development Workflow

โปรเจกต์นี้ใช้ AI Agent ร่วมกับ **OpenSpec** เพื่อให้ฟีเจอร์และการเปลี่ยนแปลงสำคัญมีขอบเขตชัดเจน ตรวจสอบย้อนหลังได้ และมี verification gate คุมคุณภาพเดียวกันทั้งในเครื่องและบน GitHub Actions CI

```text
OpenSpec (Proposal / Specs / Design / Tasks)
   -> AI Implementation & Risk-Based Tests
   -> Automated Verification Gate (./tool/verify.sh)
   -> Human Review & Merge
```

1. **OpenSpec (`Proposal / Specs / Design / Tasks`)**: กำหนดวัตถุประสงค์ ขอบเขต (รวม Out of Scope) พฤติกรรมที่คาดหวังพร้อม edge-case scenarios การตัดสินใจเชิงสถาปัตยกรรม และรายการงานย่อยก่อนเริ่มแก้โค้ด
2. **AI Implementation & Risk-Based Tests**: AI Agent ทำงานตามกติกาใน [`AGENTS.md`](AGENTS.md) และ [`docs/design.md`](docs/design.md) พร้อมเพิ่มหรืออัปเดต unit test ภายใต้ [`test/`](test/) สำหรับ business logic, service, `Provider`, การคำนวณ และ edge cases
3. **Automated Verification Gate**: รัน [`tool/verify.sh`](tool/verify.sh) เพื่อตรวจ 4 ขั้นตอนแบบ fail-fast ทั้งบนเครื่องและใน [`.github/workflows/ci.yml`](.github/workflows/ci.yml)
4. **Human Review & Merge**: ผู้ดูแลโปรเจกต์ตรวจสอบ spec, diff, ผลเทส และอนุมัติการ merge / archive

### เกณฑ์เลือก Workflow (Spec-Driven vs Fast Path)

| เส้นทาง | ใช้เมื่อไหร่ | สิ่งที่ต้องผ่านเสมอ |
| --- | --- | --- |
| **Spec-Driven (`OpenSpec`)** | ฟีเจอร์ใหม่, เปลี่ยน behavior/contract เดิม, refactor หลาย layer หรือมี edge cases/trade-offs ซับซ้อน | Proposal/Specs/Design/Tasks + Risk-Based Tests + `./tool/verify.sh` |
| **Fast Path (ไม่ต้องเปิด OpenSpec)** | Bug/hotfix เล็กที่พฤติกรรมที่ถูกชัดเจน, typo, ปรับ UI/spacing หรือ docs เล็กๆ | Regression test (เมื่อแก้ logic), ไม่ขัด `openspec/specs/` เดิม + `./tool/verify.sh` |

### ตารางแบ่งความรับผิดชอบ (Human vs AI Ownership)

| ด้านงาน | Human (ผู้พัฒนา) | AI Agent |
| --- | --- | --- |
| ทิศทางผลิตภัณฑ์ & การตัดสินใจสถาปัตยกรรม | กำหนดเป้าหมาย อนุมัติ scope และ trade-offs หลัก | เสนอทางเลือก ระบุผลกระทบ และความเสี่ยงใน design |
| Proposal, Specs, Design และ Tasks | ทบทวนขอบเขตและอนุมัติแผนก่อน/หลัง implement | ร่างเอกสาร OpenSpec พร้อม edge-case scenarios |
| การเขียนโค้ด & Risk-Based Unit Tests | ตรวจสอบความถูกต้องของ logic และ UX | เขียนโค้ดตาม `AGENTS.md` และเขียน unit test สำหรับ logic/edge cases |
| การคุมคุณภาพและ Design Governance | กำหนดมาตรฐานใน `AGENTS.md` และ `docs/design.md` | รัน `dart format .` และผ่าน `./tool/verify.sh` ก่อนส่งงาน |
| การตรวจ PR, Merge, Secrets และ Release | ตรวจ PR สุดท้าย merge จัดการ config/credentials และปล่อยเวอร์ชัน | ไม่แก้ไข git visibility/secrets หรือข้าม gate เอง |

### หลักฐานที่ตรวจสอบได้จริงใน Repository

- [`openspec/changes/archive/`](openspec/changes/archive/) — บันทึกประวัติ OpenSpec changes ที่พัฒนาและ archive แล้ว (proposal, specs, design, tasks)
- [`AGENTS.md`](AGENTS.md) — กติกากลางสำหรับ AI Agent และ Developer รวมถึงนโยบาย Risk-Based Testing
- [`openspec/config.yaml`](openspec/config.yaml) — ค่าตั้ง OpenSpec project context, artifact rules และ apply/archive guidance
- [`docs/design.md`](docs/design.md) — Source of truth ของระบบดีไซน์ shared widgets และ color tokens
- [`tool/check_design.sh`](tool/check_design.sh) — สคริปต์ตรวจ design-system governance และเพดานขนาดไฟล์ screen (ไม่เกิน 800 บรรทัด)
- [`tool/verify.sh`](tool/verify.sh) — Verification gate กลางรวม format check, static analysis, design check และ tests
- [`.github/workflows/ci.yml`](.github/workflows/ci.yml) — GitHub Actions workflow ที่เรียก `./tool/verify.sh` บน push และ pull request
- [`test/`](test/) — ชุด unit tests (69 test cases) ครอบคลุม `SyncProvider`, startup cache, cash-flow forecast, credit card billing, exchange rates และ notifications

## เริ่มต้นใช้งาน

### Prerequisites

- Flutter SDK `^3.10.0`
- Supabase Project (URL & Anon Key) สำหรับ `config/dev.json` และ `config/prod.json`
- Finnhub API Key (สำหรับการดึงราคาหุ้น)

### การตั้งค่า

1. **Install Dependencies**:
   ```bash
   flutter pub get
   ```

2. **Supabase Setup**:
   - สร้างโปรเจกต์ใน Supabase Dashboard
   - สร้าง schema ด้วย Supabase CLI: `supabase link --project-ref <project-ref>` แล้ว `supabase db push`
   - สร้างไฟล์ config จากตัวอย่าง:
     ```bash
     cp config/dev.example.json config/dev.json
     cp config/prod.example.json config/prod.json
     ```
   - ใส่ `SUPABASE_URL` และ `SUPABASE_ANON_KEY` แบบ anon/public เท่านั้น ห้ามใส่ service role key
   - ดูขั้นตอนละเอียดได้ที่ [SUPABASE_SETUP.md](docs/setup/SUPABASE_SETUP.md)

3. **Run App**:
   - ถ้าใช้ Neon ให้ทำตาม [วิธีเปิดแอปด้วย Neon](docs/setup/NEON_SETUP.md#flutter) เพื่อส่งไฟล์ config ให้ครบทั้งสองไฟล์
   - รันพร้อมไฟล์ config เช่น `flutter run --flavor dev --dart-define-from-file=config/dev.json` (Android/iOS ต้องระบุ `--flavor dev|prod` ให้ตรงกับ config เสมอ, web ไม่ต้อง)
   - สมัครสมาชิก/เข้าสู่ระบบเพื่อเริ่มใช้งาน

## คำสั่งที่ใช้บ่อย

### Quality Control

จัดรูปแบบโค้ดและรัน verification gate กลางตัวเดียวกับ CI:

```bash
dart format .     # จัดรูปแบบโค้ด Dart ก่อนตรวจสอบ
./tool/verify.sh  # รัน verification gate ครบทั้ง 4 ขั้นตอนแบบ fail-fast
```

ทั้ง 4 ขั้นตอนที่ [`tool/verify.sh`](tool/verify.sh) รันตามลำดับ:

```bash
dart format --output=none --set-exit-if-changed .  # ตรวจรูปแบบโค้ดแบบไม่แก้ไฟล์
flutter analyze                                    # ตรวจสอบ static analysis
./tool/check_design.sh                             # ตรวจ design-system governance และขนาด screen
flutter test                                       # รัน unit และ widget tests
```

### Build Scripts

สคริปต์สำหรับ build ในแต่ละแพลตฟอร์มอยู่ที่โฟลเดอร์ `scripts/`:

```bash
./scripts/build_android.sh           # Build Android APK
./scripts/build_ipa.sh               # Build iOS IPA
./scripts/build_store.sh android prod # Build Store release (Android/iOS)
./scripts/install_web.sh             # Build Web App
```

## มาตรฐานการพัฒนา (Development Standards)

เพื่อให้โค้ดมีคุณภาพและเป็นไปในทิศทางเดียวกัน:

- **Dark Mode**: ทุก UI Component ต้องรองรับทั้ง Light และ Dark Mode ตาม [`docs/design.md`](docs/design.md)
- **Coloring**: ใช้สีจาก `AppColors` เท่านั้น ห้าม Hard-code
- **DateTime**: ใช้เวลา Local ตามเครื่องผู้ใช้เสมอ (ISO8601)
- **No SQLite**: แอปใช้ PostgreSQL บน Supabase หรือ Neon ไม่ต้อง implement logic สำหรับ local database
- **Risk-Based Testing & Verification**: เพิ่ม/อัปเดต unit test ใน [`test/`](test/) เมื่อแก้ business logic, service, `Provider`, การคำนวณ, serialization หรือ edge cases และต้องผ่าน `./tool/verify.sh` (exit `0`) ก่อนส่งงาน

รายละเอียดเพิ่มเติมดูได้ที่ [`AGENTS.md`](AGENTS.md)

## เอกสารที่เกี่ยวข้อง

- [README.en.md](README.en.md) - English Project Overview & AI Workflow Showcase
- [AGENTS.md](AGENTS.md) - มาตรฐานการพัฒนาสำหรับ Developer/Agent
- [design.md](docs/design.md) - Design System และ Shared Widgets
- [SUPABASE_SETUP.md](docs/setup/SUPABASE_SETUP.md) - คู่มือตั้งค่าระบบ Cloud
- [GOOGLE_AUTH_SETUP.md](docs/setup/GOOGLE_AUTH_SETUP.md) - ตั้งค่า Google Sign-In, OTP และช่องทางเข้าสู่ระบบแยก dev/prod
- [IOS_IPA_ALTSTORE.md](docs/setup/IOS_IPA_ALTSTORE.md) - คู่มือ Build สำหรับ iOS (AltStore)

---
*Money Vibe - Your personal finance, perfectly in sync.*
