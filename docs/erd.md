# Sơ Đồ ERD — Cấu Trúc Cơ Sở Dữ Liệu EConnect

> Phiên bản: v1 (MVP)
> Lớp học: chỉ offline
> Hội thoại/Tin nhắn: chưa bao gồm, dự kiến ở v2

---

## Sơ đồ

```mermaid
erDiagram
    users {
        UUID id PK
        VARCHAR email
        BYTEA password_hash
        VARCHAR full_name
        VARCHAR phone
        TEXT avatar_url
        ENUM role
        BOOLEAN is_active
        TIMESTAMP last_login_at
        TIMESTAMP created_at
        TIMESTAMP updated_at
    }

    teacher_profiles {
        UUID user_id PK
        TEXT bio
        VARCHAR nationality
        VARCHAR native_language
        TEXT[] certifications
        SMALLINT years_experience
        DECIMAL rating_avg
        INT total_sessions
        INT total_reviews
        BOOLEAN is_verified
        TEXT[] verification_docs
        TIMESTAMP created_at
        TIMESTAMP updated_at
    }

    student_profiles {
        UUID user_id PK
        ENUM english_level
        TEXT[] learning_goals
        TEXT bio
        INT total_classes_attended
        TIMESTAMP created_at
        TIMESTAMP updated_at
    }

    topics {
        UUID id PK
        VARCHAR name
        VARCHAR slug
        TEXT description
        VARCHAR icon
        BOOLEAN is_active
    }

    teacher_specialties {
        UUID teacher_id PK
        UUID topic_id PK
    }

    classes {
        UUID id PK
        UUID teacher_id FK
        UUID topic_id FK
        VARCHAR title
        TEXT description
        ENUM level
        VARCHAR location_name
        TEXT location_address
        DECIMAL latitude
        DECIMAL longitude
        TIMESTAMP start_time
        TIMESTAMP end_time
        SMALLINT min_participants
        SMALLINT max_participants
        SMALLINT current_participants
        DECIMAL price
        TEXT thumbnail_url
        ENUM status
        TIMESTAMP created_at
        TIMESTAMP updated_at
    }

    bookings {
        UUID id PK
        UUID class_id FK
        UUID student_id FK
        ENUM status
        TIMESTAMP booked_at
        TIMESTAMP updated_at
        TIMESTAMP cancelled_at
        TEXT cancel_reason
    }

    payments {
        UUID id PK
        UUID booking_id FK
        DECIMAL amount
        ENUM method
        ENUM status
        VARCHAR transaction_ref
        TIMESTAMP paid_at
        TIMESTAMP updated_at
        TIMESTAMP created_at
    }

    reviews {
        UUID id PK
        UUID booking_id FK
        SMALLINT rating
        TEXT comment
        TIMESTAMP created_at
    }

    notifications {
        UUID id PK
        UUID user_id FK
        ENUM type
        VARCHAR title
        TEXT body
        JSONB data
        BOOLEAN is_read
        TIMESTAMP created_at
    }

    users ||--o| teacher_profiles : "1-1"
    users ||--o| student_profiles : "1-1"
    users ||--o{ teacher_specialties : "teacher"
    teacher_specialties }o--|| topics : ""
    users ||--o{ classes : "teacher"
    classes }o--|| topics : ""
    classes ||--o{ bookings : ""
    users ||--o{ bookings : "student"
    bookings ||--o| payments : ""
    bookings ||--o| reviews : ""
    users ||--o{ notifications : ""
```

---

## Các bảng

### users
| Cột | Kiểu | Ghi chú |
|---|---|---|
| id | UUID | PK |
| email | VARCHAR(255) | UNIQUE |
| password_hash | BYTEA | bcrypt hash |
| full_name | VARCHAR(100) | |
| phone | VARCHAR(20) | |
| avatar_url | TEXT | |
| role | ENUM('student','teacher','admin') | |
| is_active | BOOLEAN | |
| last_login_at | TIMESTAMP | |
| created_at | TIMESTAMP | |
| updated_at | TIMESTAMP | |

---

### teacher_profiles
| Cột | Kiểu | Ghi chú |
|---|---|---|
| user_id | UUID | PK, FK → users.id |
| bio | TEXT | |
| nationality | VARCHAR(50) | |
| native_language | VARCHAR(50) | |
| certifications | TEXT[] | URL tài liệu chứng chỉ |
| years_experience | SMALLINT | |
| rating_avg | DECIMAL(2,1) | denormalized — đồng bộ với tutor_reviews, làm tròn 1 chữ số thập phân |
| total_sessions | INT | denormalized |
| total_reviews | INT | denormalized — COUNT(tutor_reviews) |
| is_verified | BOOLEAN | |
| verification_docs | TEXT[] | URL tài liệu đã upload |
| created_at | TIMESTAMP | |
| updated_at | TIMESTAMP | |

> `user_id` là PK, tương ứng quan hệ 1-1 với `users`, nên không cần surrogate id riêng.

---

### student_profiles
| Cột | Kiểu | Ghi chú |
|---|---|---|
| user_id | UUID | PK, FK → users.id |
| english_level | ENUM('beginner','intermediate','advanced') | |
| learning_goals | TEXT[] | |
| bio | TEXT | |
| total_classes_attended | INT | denormalized |
| created_at | TIMESTAMP | |
| updated_at | TIMESTAMP | |

> `user_id` là PK, tương ứng quan hệ 1-1 với `users`, nên không cần surrogate id riêng.

---

### topics
| Cột | Kiểu | Ghi chú |
|---|---|---|
| id | UUID | PK |
| name | VARCHAR(100) | |
| slug | VARCHAR(100) | UNIQUE |
| description | TEXT | |
| icon | VARCHAR(10) | emoji hoặc tên icon |
| is_active | BOOLEAN | |

---

### teacher_specialties
| Cột | Kiểu | Ghi chú |
|---|---|---|
| teacher_id | UUID | PK, FK → users.id |
| topic_id | UUID | PK, FK → topics.id |

> Composite PK (`teacher_id`, `topic_id`). Đây là junction table, không cần surrogate key.

---

### classes
| Cột | Kiểu | Ghi chú |
|---|---|---|
| id | UUID | PK |
| teacher_id | UUID | FK → users.id |
| topic_id | UUID | FK → topics.id |
| title | VARCHAR(200) | |
| description | TEXT | |
| level | ENUM('beginner','intermediate','advanced') | |
| location_name | VARCHAR(200) | tên địa điểm |
| location_address | TEXT | địa chỉ đầy đủ |
| latitude | DECIMAL(10,8) | |
| longitude | DECIMAL(10,7) | |
| start_time | TIMESTAMP | |
| end_time | TIMESTAMP | |
| min_participants | SMALLINT | số học viên tối thiểu để lớp diễn ra |
| max_participants | SMALLINT | |
| current_participants | SMALLINT | denormalized — đồng bộ với bookings |
| price | DECIMAL(10,0) | VND |
| thumbnail_url | TEXT | có thể để trống — MinIO URL |
| status | ENUM('scheduled','ongoing','completed','cancelled') | |
| created_at | TIMESTAMP | |
| updated_at | TIMESTAMP | |

> `current_participants` là trường denormalized. Cần cập nhật transactional cùng với insert/cancel booking.

---

### bookings
| Cột | Kiểu | Ghi chú |
|---|---|---|
| id | UUID | PK |
| class_id | UUID | FK → classes.id |
| student_id | UUID | FK → users.id |
| status | ENUM('pending','confirmed','completed','cancelled','no_show') | |
| booked_at | TIMESTAMP | |
| updated_at | TIMESTAMP | |
| cancelled_at | TIMESTAMP | có thể để trống |
| cancel_reason | TEXT | có thể để trống |
| payment_status, escrow_status | TEXT | xem `dld.md` §3.2 |
| complaint_status | TEXT | `none` / `open` / `resolved_valid` / `resolved_rejected` |
| complaint_reason | TEXT | lý do của học viên (≤ 1000 ký tự), giữ nguyên sau khi xử lý |
| complaint_opened_at | TIMESTAMPTZ | |
| complaint_opened_by | TEXT | `student` (trong app) / `admin` (qua hotline) |
| complaint_resolution_note | TEXT | ghi chú của admin khi xử lý |
| complaint_resolved_at | TIMESTAMPTZ | |

**Luồng booking:**
```
pending → (payment success) → confirmed → (class ends) → completed
        → (student cancel)  → cancelled
        → (student no-show) → no_show
```

**Ràng buộc:**
- UNIQUE (`class_id`, `student_id`) để tránh đặt trùng

---

### payments
| Cột | Kiểu | Ghi chú |
|---|---|---|
| id | UUID | PK |
| booking_id | UUID | FK → bookings.id |
| amount | DECIMAL(10,0) | VND |
| method | ENUM('zalopay','bank_transfer','cash') | |
| status | ENUM('pending','completed','refunded','failed') | |
| transaction_ref | VARCHAR(100) | có thể để trống — ref từ payment gateway |
| paid_at | TIMESTAMP | có thể để trống |
| updated_at | TIMESTAMP | |
| created_at | TIMESTAMP | |

---

### tutor_reviews
| Cột | Kiểu | Ghi chú |
|---|---|---|
| id | UUID | PK |
| class_id | UUID | FK → classes.id |
| booking_id | UUID | FK → bookings.id |
| teacher_id | UUID | FK → users.id |
| student_id | UUID | FK → users.id |
| rating | SMALLINT | 0–5 |
| comment | TEXT | tối đa 100 từ ở application layer |
| created_at | TIMESTAMP | |
| updated_at | TIMESTAMP | |

> Implementation hiện tại giữ thêm `class_id`, `teacher_id`, `student_id` để query nhanh hơn khi lấy rating/review theo tutor hoặc theo buổi học.

**Ràng buộc:**
- UNIQUE (`booking_id`) để mỗi booking chỉ có một review
- UNIQUE (`class_id`, `student_id`) để mỗi học viên chỉ đánh giá một lần cho mỗi buổi học

---

### notifications
| Cột | Kiểu | Ghi chú |
|---|---|---|
| id | TEXT (UUID) | PK |
| user_id | TEXT | FK → users.id |
| type | TEXT | `minimum_participants_reached`, `tutor_confirmed_teaching`, `class_starting_soon`, `class_cancelled`, `refund_issued`, `payout_updated`, `dispute_resolved` |
| title | TEXT | |
| body | TEXT | |
| data | TEXT (JSON) | payload theo từng type (class_id, class_code, số tiền…) |
| is_read | BOOLEAN | |
| read_at | TIMESTAMPTZ | |
| created_at | TIMESTAMPTZ | |

### learning_locations
Địa điểm học do admin quản lý; gia sư chọn khi tạo lớp, thông tin được sao chép vào `classes.location_*`.

| Cột | Kiểu | Ghi chú |
|---|---|---|
| id | TEXT | PK, dạng slug (vd. `hn-cafe-highlands-cau-giay`) |
| name | VARCHAR(150) | |
| address | TEXT | |
| latitude, longitude | NUMERIC | tùy chọn |
| notes | TEXT | |
| is_active | BOOLEAN | tắt thì không còn chọn được |
| created_at, updated_at | TIMESTAMPTZ | |

### class_waitlist
Học viên đăng ký "Báo tôi khi có chỗ" cho lớp đã đủ.

| Cột | Kiểu | Ghi chú |
|---|---|---|
| id | TEXT | PK |
| class_id | TEXT | FK → classes.id, có index |
| student_id | TEXT | FK → users.id, có index |
| created_at | TIMESTAMPTZ | thứ tự chờ |
| notified_at | TIMESTAMPTZ | đã được báo có chỗ; null = đang chờ |

Ràng buộc: UNIQUE(class_id, student_id).

### push_device_tokens
Token FCM của từng thiết bị, đăng ký khi đăng nhập và hủy khi đăng xuất.

| Cột | Kiểu | Ghi chú |
|---|---|---|
| id | TEXT | PK |
| user_id | TEXT | FK → users.id, có index |
| token | TEXT | UNIQUE |
| platform | VARCHAR(20) | `android`, `ios`, `web`, `unknown` |
| device_label | VARCHAR(120) | |
| is_active | BOOLEAN | |
| last_seen_at, created_at, updated_at | TIMESTAMPTZ | |

---

## Quan hệ

```
users 1──1 teacher_profiles
users 1──1 student_profiles

users (teacher) ──< teacher_specialties >── topics
users (teacher) 1──< classes >── topics

classes 1──< bookings
users (student) 1──< bookings

bookings 1──1 payments
bookings 1──1 tutor_reviews

users 1──< notifications
```

---

## Tạm hoãn cho v2+

| Tính năng | Bảng |
|---|---|
| Chat | conversations, messages |

---

## Các trường denormalized

Cần đồng bộ bằng application logic hoặc DB trigger:

| Bảng | Trường | Nguồn dữ liệu gốc |
|---|---|---|
| teacher_profiles | rating_avg | ROUND(AVG(tutor_reviews.rating), 1) |
| teacher_profiles | total_sessions | COUNT(classes) của gia sư với status = completed và current_participants > 0, tính lại khi job chi trả đánh dấu lớp hoàn thành |
| teacher_profiles | total_reviews | COUNT(tutor_reviews) |
| student_profiles | total_classes_attended | COUNT(bookings) với status = completed |
| classes | current_participants | COUNT(bookings) với status != cancelled |

### Quy tắc tính rating tutor

- Mỗi học viên chỉ có tối đa `1` review cho mỗi buổi học đã đăng ký và thanh toán.
- Review chỉ được gửi sau khi buổi học kết thúc.
- Điểm rating của tutor dùng thang `0` đến `5` sao.
- `teacher_profiles.rating_avg = ROUND(AVG(tutor_reviews.rating), 1)`.
- `teacher_profiles.total_reviews = COUNT(tutor_reviews)` của tutor.
- Khi học viên cập nhật review cũ, hệ thống tính lại toàn bộ `rating_avg` và `total_reviews` từ dữ liệu review hiện có.
