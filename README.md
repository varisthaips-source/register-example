# THE / DROP — Registration Form

ฟอร์มลงทะเบียน Gen Z vibe พร้อมอัปโหลดรูป และ **ถ่ายรูปจาก webcam จริง** ผ่าน `getUserMedia()` API

ทำงานบน Windows ได้เลยโดย **ไม่ต้องลง Node.js / Python / dependency อะไร** — ใช้ PowerShell HttpListener ที่มีอยู่แล้วใน Windows เป็นหลังบ้าน

## รันยังไง

```powershell
powershell -ExecutionPolicy Bypass -File .\server.ps1
# พอร์ตอื่น
powershell -ExecutionPolicy Bypass -File .\server.ps1 -Port 8090
```

- หน้าฟอร์ม: <http://localhost:8080/>
- หน้า admin: <http://localhost:8080/admin>

> ⚠️ ต้องเปิดผ่าน `http://localhost:8080/` เท่านั้น — `getUserMedia()` ใช้กับ `file://` ไม่ได้

## โครงสร้าง

```
.
├── server.ps1            # HTTP server (PowerShell HttpListener)
├── public/
│   ├── index.html        # ฟอร์มลงทะเบียน + webcam capture modal
│   └── admin.html        # หลังบ้านดูรายชื่อ + thumbnail + lightbox + export CSV
└── data/                 # runtime — gitignored
    ├── registrations.json
    └── photos/
```

## API

| Method | Path                   | คำอธิบาย                                   |
|--------|------------------------|--------------------------------------------|
| GET    | `/`                    | หน้าฟอร์ม                                   |
| GET    | `/admin`               | หน้าหลังบ้าน                                |
| POST   | `/api/register`        | บันทึกลงทะเบียน (รับ JSON + photo data URL) |
| GET    | `/api/registrations`   | คืนรายการทั้งหมดเป็น JSON                    |
| GET    | `/photos/{id}.{jpg,png}` | เสิร์ฟรูปที่อัปโหลด                          |

### ตัวอย่าง POST

```jsonc
{
  "name":  "สมชาย ใจดี",
  "email": "somchai@example.com",
  "phone": "0812345678",
  "photo": "data:image/png;base64,iVBORw0KGgoA..."
}
```

## ฟีเจอร์

- **อัปโหลดรูป** — กดเลือกไฟล์ JPG/PNG (≤ 5 MB) หรือ drag & drop
- **ถ่ายรูปจากกล้อง** — `getUserMedia()` เปิด webcam → preview → capture → review → use
- **กัน email ซ้ำ** — เช็คผ่าน `Where-Object` ก่อนบันทึก
- **Path traversal protection** — `/photos/*` ผ่าน regex `^[a-f0-9]{6,32}\.(jpg|png)$`
- **Real-time admin** — หน้า admin auto-refresh ทุก 5 วินาที
- **Lightbox** — คลิก thumbnail บนหน้า admin เพื่อดูเต็มจอ
- **Export CSV** — ดาวน์โหลดข้อมูลทั้งหมดเป็น CSV

## License

MIT
